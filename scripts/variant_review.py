#!/usr/bin/env python3
"""Validate and organize VCF headers, filter records with bcftools, and return a small preview."""

import argparse
from datetime import datetime
import gzip
import json
import os
import re
import subprocess
import sys
import tempfile


REQUIRED_COLUMNS = ["#CHROM", "POS", "ID", "REF", "ALT", "QUAL", "FILTER", "INFO"]
HEADER_GROUPS = ("contig", "FILTER", "ALT", "INFO", "FORMAT")


def run_bcftools(args):
    result = subprocess.run(["bcftools", *args], text=True, capture_output=True)
    if result.returncode:
        detail = (result.stderr or result.stdout or "bcftools command failed").strip()
        raise RuntimeError(detail[-6000:])
    return result.stdout


def reheader_to_bgzip(header_path, input_path, output_path):
    reheader_process = None
    bgzip_process = None
    with tempfile.TemporaryFile() as reheader_stderr, tempfile.TemporaryFile() as bgzip_stderr:
        try:
            reheader_process = subprocess.Popen(
                ["bcftools", "reheader", "--header", header_path, input_path],
                stdout=subprocess.PIPE,
                stderr=reheader_stderr,
            )
            bgzip_process = subprocess.Popen(
                ["bcftools", "view", "--output-type", "z", "--output", output_path, "-"],
                stdin=reheader_process.stdout,
                stdout=subprocess.DEVNULL,
                stderr=bgzip_stderr,
            )
            reheader_process.stdout.close()
            bgzip_code = bgzip_process.wait()
            reheader_code = reheader_process.wait()
            reheader_stderr.seek(0)
            bgzip_stderr.seek(0)
            error_text = (reheader_stderr.read() + bgzip_stderr.read()).decode("utf-8", errors="replace").strip()
            if reheader_code or bgzip_code:
                raise RuntimeError(error_text[-6000:] or "Could not write the organized BGZF VCF.")
        except Exception:
            for process in (bgzip_process, reheader_process):
                if process and process.poll() is None:
                    process.kill()
                    process.wait()
            for partial_path in (output_path, output_path + ".tbi", output_path + ".csi"):
                try:
                    os.unlink(partial_path)
                except OSError:
                    pass
            raise


def read_and_organize_header(input_path):
    text = run_bcftools(["view", "--header-only", input_path])
    lines = [line.rstrip("\r\n") for line in text.splitlines() if line.strip()]
    format_lines = [line for line in lines if line.startswith("##fileformat=")]
    chrom_lines = [line for line in lines if line.startswith("#CHROM")]
    if len(format_lines) != 1 or not lines or lines[0] != format_lines[0]:
        raise RuntimeError("The VCF must contain one ##fileformat line as its first header line.")
    if len(chrom_lines) != 1:
        raise RuntimeError("The VCF must contain exactly one #CHROM column header.")
    column_fields = chrom_lines[0].split("\t")
    if column_fields[:8] != REQUIRED_COLUMNS:
        raise RuntimeError("The #CHROM header does not have the required VCF columns in the expected order.")
    if len(column_fields) > 8 and column_fields[8] != "FORMAT":
        raise RuntimeError("Sample columns must follow a FORMAT column in the #CHROM header.")
    if len(column_fields) > 9 and len(set(column_fields[9:])) != len(column_fields[9:]):
        raise RuntimeError("The VCF contains duplicate sample names in its header.")

    groups = {name: [] for name in HEADER_GROUPS}
    other_lines = []
    seen_definitions = set()
    for line in lines[1:]:
        if line.startswith("#CHROM"):
            continue
        if not line.startswith("##"):
            raise RuntimeError("Unexpected text was found between VCF metadata and the #CHROM header.")
        match = re.match(r"^##(contig|FILTER|ALT|INFO|FORMAT)=<ID=([^,>]+)", line)
        if match:
            kind, identifier = match.groups()
            key = (kind, identifier)
            if key in seen_definitions:
                raise RuntimeError(f"Duplicate {kind} definition in VCF header: {identifier}")
            seen_definitions.add(key)
            groups[kind].append(line)
        else:
            if re.match(r"^##(?:contig|FILTER|ALT|INFO|FORMAT)=", line):
                raise RuntimeError(f"Malformed structured header definition: {line[:180]}")
            other_lines.append(line)

    organized = [format_lines[0], *other_lines]
    for name in HEADER_GROUPS:
        organized.extend(groups[name])
    organized.append(chrom_lines[0])
    return organized


def validate_body_fields(input_path, header_lines):
    definitions = {"INFO": set(), "FORMAT": set(), "FILTER": set()}
    for line in header_lines:
        match = re.match(r"^##(INFO|FORMAT|FILTER)=<ID=([^,>]+)", line)
        if match:
            definitions[match.group(1)].add(match.group(2))
    opener = gzip.open if input_path.lower().endswith(".gz") else open
    missing = {kind: set() for kind in definitions}
    with opener(input_path, "rt", encoding="utf-8", errors="replace") as handle:
        for line_number, line in enumerate(handle, 1):
            if not line or line.startswith("#"):
                continue
            columns = line.rstrip("\r\n").split("\t")
            if len(columns) < 8:
                raise RuntimeError(f"Malformed VCF record at line {line_number}: expected at least 8 columns.")
            for value in columns[6].split(";"):
                if value not in ("", ".", "PASS") and value not in definitions["FILTER"]:
                    missing["FILTER"].add(value)
            for value in columns[7].split(";"):
                key = value.split("=", 1)[0]
                if key not in ("", ".") and key not in definitions["INFO"]:
                    missing["INFO"].add(key)
            if len(columns) > 8:
                for value in columns[8].split(":"):
                    if value not in ("", ".") and value not in definitions["FORMAT"]:
                        missing["FORMAT"].add(value)
    problems = [f"{kind}: {', '.join(sorted(values)[:10])}" for kind, values in missing.items() if values]
    if problems:
        raise RuntimeError("The VCF body uses fields missing from the header. Add their real definitions before organizing: " + "; ".join(problems))


def read_preview(vcf_path, limit=200):
    opener = gzip.open if vcf_path.lower().endswith(".gz") else open
    preview = []
    total = 0
    chromosomes = set()
    annotation_fields = {}
    sample_name = ""
    with opener(vcf_path, "rt", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            if not line:
                continue
            if line.startswith("##INFO=<ID=CSQ,"):
                match = re.search(r"Format: ([^\"]+)", line)
                if match:
                    annotation_fields["CSQ"] = [field.strip() for field in match.group(1).rstrip(">'").split("|")]
                continue
            if line.startswith("##INFO=<ID=ANN,"):
                match = re.search(r"Functional annotations:\s*'([^']+)'", line)
                if match:
                    annotation_fields["ANN"] = [field.strip() for field in match.group(1).split("|")]
                continue
            if line.startswith("#"):
                if line.startswith("#CHROM"):
                    header_columns = line.rstrip("\r\n").split("\t")
                    sample_name = header_columns[9] if len(header_columns) > 9 else ""
                continue
            columns = line.rstrip("\r\n").split("\t")
            if len(columns) < 8:
                continue
            total += 1
            chromosomes.add(columns[0])
            if len(preview) >= limit:
                continue
            info = {}
            for entry in columns[7].split(";"):
                if "=" in entry:
                    key, value = entry.split("=", 1)
                    info[key] = value
            genotype = ""
            if len(columns) > 9 and "GT" in columns[8].split(":"):
                format_keys = columns[8].split(":")
                sample_values = columns[9].split(":")
                genotype_index = format_keys.index("GT")
                genotype = sample_values[genotype_index] if genotype_index < len(sample_values) else ""
            gene = ""
            consequence = ""
            annotation_key = "CSQ" if "CSQ" in info else "ANN" if "ANN" in info else ""
            if annotation_key and annotation_key in annotation_fields:
                annotation_columns = annotation_fields[annotation_key]
                annotation_values = info[annotation_key].split(",", 1)[0].split("|")
                annotation_by_name = {
                    key.upper(): annotation_values[index]
                    for index, key in enumerate(annotation_columns)
                    if index < len(annotation_values)
                }
                gene = annotation_by_name.get("SYMBOL") or annotation_by_name.get("GENE_NAME") or ""
                consequence = annotation_by_name.get("CONSEQUENCE") or annotation_by_name.get("ANNOTATION") or ""
            ref, alt = columns[3], columns[4]
            alternates = alt.split(",")
            if any(value.startswith("<") or "[" in value or "]" in value for value in alternates):
                change_type = "Symbolic / SV"
            elif len(ref) == 1 and all(len(value) == 1 for value in alternates):
                change_type = "SNP"
            elif len(ref) == len(alt) and len(ref) > 1:
                change_type = "MNP"
            elif len(ref) < max((len(value) for value in alternates), default=0):
                change_type = "Insertion"
            elif len(ref) > min((len(value) for value in alternates), default=0):
                change_type = "Deletion"
            else:
                change_type = "Complex"
            preview.append({
                "chrom": columns[0],
                "pos": columns[1],
                "ref": ref,
                "alt": alt,
                "type": change_type,
                "qual": columns[5],
                "filter": columns[6],
                "depth": info.get("DP", ""),
                "alleleFrequency": info.get("AF", ""),
                "genotype": genotype,
                "gene": gene,
                "consequence": consequence,
            })
    def chromosome_sort_key(value):
        normalized = value.lower()[3:] if value.lower().startswith("chr") else value.lower()
        return (0, int(normalized)) if normalized.isdigit() else (1, normalized)
    return total, preview, sample_name, sorted(chromosomes, key=chromosome_sort_key)


def filter_vcf(input_path, output_path, filters):
    """Apply UI filters while preserving the original VCF header and records."""
    opener = gzip.open if input_path.lower().endswith(".gz") else open
    annotation_fields = {}
    locus_pattern = re.compile(r"^([^:]+):(\d+)(?:-(\d+))?$")
    locus = filters.get("locus", "").strip()
    locus_match = locus_pattern.fullmatch(locus) if locus else None
    if locus and not locus_match:
        raise RuntimeError("Enter a locus as chromosome:position or chromosome:start-end.")
    gene_query = filters.get("gene", "").strip().casefold()
    chromosomes = {value.strip() for value in filters.get("chromosome", "").split(",") if value.strip()}
    wanted_type = filters.get("type", "").strip()
    numeric = {key: value for key, value in filters.items() if key in ("minQual", "minDepth", "minAf") and value is not None}
    for key, value in numeric.items():
        if not isinstance(value, (int, float)) or value < 0:
            raise RuntimeError("Filter thresholds must be non-negative numbers.")
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", suffix=".vcf", delete=False) as temp_handle:
        temp_path = temp_handle.name
    try:
        with opener(input_path, "rt", encoding="utf-8", errors="replace") as source, open(temp_path, "w", encoding="utf-8", newline="\n") as dest:
            for line in source:
                if line.startswith("##INFO=<ID=CSQ,"):
                    match = re.search(r"Format: ([^\"]+)", line)
                    if match:
                        annotation_fields["CSQ"] = [field.strip() for field in match.group(1).rstrip(">'").split("|")]
                elif line.startswith("##INFO=<ID=ANN,"):
                    match = re.search(r"Functional annotations:\s*'([^']+)'", line)
                    if match:
                        annotation_fields["ANN"] = [field.strip() for field in match.group(1).split("|")]
                if line.startswith("#"):
                    dest.write(line)
                    continue
                columns = line.rstrip("\r\n").split("\t")
                if len(columns) < 8:
                    continue
                position = int(columns[1])
                if chromosomes and columns[0] not in chromosomes:
                    continue
                if locus_match:
                    chrom, start, end = locus_match.groups()
                    if columns[0] != chrom or position < int(start) or position > int(end or start):
                        continue
                info = {}
                for entry in columns[7].split(";"):
                    key, separator, value = entry.partition("=")
                    if separator:
                        info[key] = value
                try:
                    quality = float(columns[5]) if columns[5] != "." else None
                    depth = float(info["DP"].split(",")[0]) if info.get("DP") else None
                    allele_frequency = float(info["AF"].split(",")[0]) if info.get("AF") else None
                except ValueError:
                    continue
                if "minQual" in numeric and (quality is None or quality < numeric["minQual"]):
                    continue
                if "minDepth" in numeric and (depth is None or depth < numeric["minDepth"]):
                    continue
                if "minAf" in numeric and (allele_frequency is None or allele_frequency < numeric["minAf"]):
                    continue
                ref, alt = columns[3], columns[4]
                alternates = alt.split(",")
                if any(value.startswith("<") or "[" in value or "]" in value for value in alternates):
                    change_type = "Symbolic / SV"
                elif len(ref) == 1 and all(len(value) == 1 for value in alternates):
                    change_type = "SNP"
                elif all(len(ref) == len(value) for value in alternates) and len(ref) > 1:
                    change_type = "MNP"
                elif len(ref) < max(map(len, alternates)):
                    change_type = "Insertion"
                elif len(ref) > min(map(len, alternates)):
                    change_type = "Deletion"
                else:
                    change_type = "Complex"
                if wanted_type and change_type != wanted_type:
                    continue
                if gene_query:
                    annotation_key = "CSQ" if "CSQ" in info else "ANN" if "ANN" in info else ""
                    annotation = info.get(annotation_key, "")
                    names = annotation_fields.get(annotation_key, [])
                    gene_indexes = [index for index, name in enumerate(names) if name.upper() in ("SYMBOL", "GENE_NAME", "GENE")]
                    annotations = [entry.split("|") for entry in annotation.split(",")]
                    if not gene_indexes or not any(
                        gene_query in fields[index].casefold()
                        for fields in annotations
                        for index in gene_indexes
                        if index < len(fields)
                    ):
                        continue
                dest.write(line)
        run_bcftools(["view", "--output-type", "z", "--output", output_path, temp_path])
    finally:
        try:
            os.unlink(temp_path)
        except OSError:
            pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("operation", choices=("organize", "filter"))
    parser.add_argument("input")
    parser.add_argument("output_dir")
    parser.add_argument("--min-qual", type=float)
    parser.add_argument("--min-depth", type=float)
    parser.add_argument("--min-af", type=float)
    parser.add_argument("--filters-json")
    args = parser.parse_args()

    if not os.path.isfile(args.input) or not re.search(r"\.vcf(?:\.gz)?$", args.input, re.I):
        raise RuntimeError("Select an existing .vcf or .vcf.gz file. BCF is not supported by this workflow yet.")
    os.makedirs(args.output_dir, exist_ok=True)
    stem = re.sub(r"\.vcf(?:\.gz)?$", "", os.path.basename(args.input), flags=re.I)
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")

    if args.operation == "organize":
        header = read_and_organize_header(args.input)
        validate_body_fields(args.input, header)
        header_path = os.path.join(args.output_dir, f".{stem}.{timestamp}.organized.header.tmp")
        output_path = os.path.join(args.output_dir, f"{stem}_organized_{timestamp}.vcf.gz")
        try:
            with open(header_path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write("\n".join(header) + "\n")
            reheader_to_bgzip(header_path, args.input, output_path)
            try:
                run_bcftools(["index", "--tbi", "--force", output_path])
            except Exception:
                for partial_path in (output_path, output_path + ".tbi", output_path + ".csi"):
                    try:
                        os.unlink(partial_path)
                    except OSError:
                        pass
                raise
        finally:
            try:
                os.unlink(header_path)
            except OSError:
                pass
    else:
        filters = json.loads(args.filters_json or "{}")
        if not filters:
            raise RuntimeError("Set at least one filter threshold before filtering variants.")
        output_path = os.path.join(args.output_dir, f"{stem}_filtered_{timestamp}.vcf.gz")
        filter_vcf(args.input, output_path, filters)
        run_bcftools(["index", "--tbi", "--force", output_path])

    count, preview, sample_name, chromosomes = read_preview(output_path)
    header_text = run_bcftools(["view", "--header-only", output_path]).rstrip()
    print(json.dumps({"success": True, "outputPath": output_path, "variantCount": count, "preview": preview, "sampleName": sample_name, "headerText": header_text, "chromosomes": chromosomes}))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
