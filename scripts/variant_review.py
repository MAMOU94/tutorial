#!/usr/bin/env python3
"""Validate and organize VCF headers, filter records with bcftools, and return a small preview."""

import argparse
from datetime import datetime
import gzip
import hashlib
import json
import os
import re
import sqlite3
import subprocess
import sys
import tempfile


REQUIRED_COLUMNS = ["#CHROM", "POS", "ID", "REF", "ALT", "QUAL", "FILTER", "INFO"]
HEADER_GROUPS = ("contig", "FILTER", "ALT", "INFO", "FORMAT")


def output_stem(input_path, max_length=88):
    stem = re.sub(r"\.vcf(?:\.gz)?$", "", os.path.basename(input_path), flags=re.I)
    generated_suffix = re.compile(r"_(?:organized|filtered)_\d{8}_\d{6}_\d{6}$", re.I)
    while True:
        shortened = generated_suffix.sub("", stem)
        if shortened == stem:
            break
        stem = shortened
    stem = re.sub(r"[^A-Za-z0-9._-]+", "_", stem).strip("._-") or "variants"
    if len(stem) > max_length:
        digest = hashlib.sha256(stem.encode("utf-8")).hexdigest()[:10]
        stem = f"{stem[:max_length - 11].rstrip('._-')}_{digest}"
    return stem


def run_bcftools(args):
    result = subprocess.run(["bcftools", *args], text=True, capture_output=True)
    if result.returncode:
        detail = (result.stderr or result.stdout or "bcftools command failed").strip()
        raise RuntimeError(detail[-6000:])
    return result.stdout


def prepare_isec_input(input_path, work_dir, file_id):
    """Return an indexed BGZF VCF path for bcftools isec."""
    if input_path.lower().endswith(".vcf.gz") and (
        os.path.exists(input_path + ".tbi")
        or os.path.exists(input_path + ".csi")
        or os.path.exists(input_path[:-3] + ".tbi")
        or os.path.exists(input_path[:-3] + ".csi")
    ):
        return input_path
    staged_path = os.path.join(work_dir, f"input_{file_id}.vcf.gz")
    run_bcftools(["sort", "--output-type", "z", "--output-file", staged_path, input_path])
    run_bcftools(["index", "--force", staged_path])
    return staged_path


def write_isec_subset(first_path, second_path, output_path, presence_count, write_file):
    """Use bcftools isec to write one exact-allele subset as plain VCF."""
    run_bcftools([
        "isec", "--collapse", "none", f"--nfiles={presence_count}",
        f"--write={write_file}", "--output-type", "v", "--output", output_path,
        first_path, second_path,
    ])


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
    vcf_columns = []
    sample_names = []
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
                    vcf_columns = line.rstrip("\r\n").split("\t")
                    sample_names = vcf_columns[9:] if len(vcf_columns) > 9 else []
                    sample_name = sample_names[0] if sample_names else ""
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
            sample_genotypes = []
            if len(columns) > 9 and "GT" in columns[8].split(":"):
                format_keys = columns[8].split(":")
                genotype_index = format_keys.index("GT")
                for sample_column in columns[9:]:
                    sample_values = sample_column.split(":")
                    sample_genotypes.append(sample_values[genotype_index] if genotype_index < len(sample_values) else ".")
                genotype = sample_genotypes[0] if sample_genotypes else ""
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
                "sampleGenotypes": sample_genotypes,
                "gene": gene,
                "consequence": consequence,
                "record": columns,
            })
    def chromosome_sort_key(value):
        normalized = value.lower()[3:] if value.lower().startswith("chr") else value.lower()
        return (0, int(normalized)) if normalized.isdigit() else (1, normalized)
    return total, preview, sample_name, sorted(chromosomes, key=chromosome_sort_key), vcf_columns, sample_names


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


def iter_vcf_records(vcf_path):
    opener = gzip.open if vcf_path.lower().endswith(".gz") else open
    with opener(vcf_path, "rt", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            if line and not line.startswith("#"):
                columns = line.rstrip("\r\n").split("\t")
                if len(columns) >= 8:
                    yield columns


def read_vcf_sample_names(vcf_path):
    opener = gzip.open if vcf_path.lower().endswith(".gz") else open
    with opener(vcf_path, "rt", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            if line.startswith("#CHROM"):
                return line.rstrip("\r\n").split("\t")[9:]
    return []


def variant_type(ref, alt):
    alternates = alt.split(",")
    if any(value.startswith("<") or "[" in value or "]" in value for value in alternates):
        return "Symbolic / SV"
    if len(ref) == 1 and all(len(value) == 1 for value in alternates):
        return "SNP"
    if all(len(ref) == len(value) for value in alternates) and len(ref) > 1:
        return "MNP"
    if len(ref) < max(map(len, alternates), default=0):
        return "Insertion"
    if len(ref) > min(map(len, alternates), default=0):
        return "Deletion"
    return "Complex"


def carrier_samples(columns, sample_names):
    if len(columns) < 10 or not sample_names:
        return []
    format_keys = columns[8].split(":")
    if "GT" not in format_keys:
        return []
    genotype_index = format_keys.index("GT")
    carriers = []
    for sample_name, sample_value in zip(sample_names, columns[9:]):
        fields = sample_value.split(":")
        if genotype_index >= len(fields):
            continue
        alleles = re.split(r"[/|]", fields[genotype_index])
        if any(allele not in ("", ".", "0") for allele in alleles):
            carriers.append(sample_name)
    return carriers


def compare_vcfs(first_path, second_path, output_dir, timestamp):
    """Compare allele identities and matching-sample alternate-genotype carriers."""
    first_name = output_stem(first_path, max_length=64)
    second_name = output_stem(second_path, max_length=64)
    report_path = os.path.join(output_dir, f"{first_name}_vs_{second_name}_{timestamp}_comparison.txt")
    database_path = os.path.join(output_dir, f".{timestamp}.vcf_compare.tmp.sqlite")
    isec_dir = tempfile.mkdtemp(prefix="vcf_isec_")
    first_samples = read_vcf_sample_names(first_path)
    second_samples = read_vcf_sample_names(second_path)
    common_samples = sorted(set(first_samples).intersection(second_samples))
    first_counts = {"common": 0, "onlyFirst": 0}
    second_only_count = 0
    first_preview = {"common": [], "onlyFirst": []}
    second_preview = []
    type_names = ("SNP", "MNP", "Insertion", "Deletion", "Complex", "Symbolic / SV")
    first_type_counts = {name: 0 for name in type_names}
    common_type_counts = {name: 0 for name in type_names}
    only_first_type_counts = {name: 0 for name in type_names}
    first_sample_stats = {name: {"first": 0, "common": 0} for name in common_samples}
    try:
        first_isec_path = prepare_isec_input(first_path, isec_dir, 1)
        second_isec_path = prepare_isec_input(second_path, isec_dir, 2)
        common_path = os.path.join(isec_dir, "shared.vcf")
        write_isec_subset(first_isec_path, second_isec_path, common_path, 2, 1)
        connection = sqlite3.connect(database_path)
        connection.execute("PRAGMA journal_mode=OFF")
        connection.execute("PRAGMA synchronous=OFF")
        connection.execute("CREATE TABLE second_variants (chrom TEXT, pos TEXT, ref TEXT, alt TEXT, type TEXT, matched INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (chrom, pos, ref, alt)) WITHOUT ROWID")
        connection.execute("CREATE TABLE second_carriers (sample TEXT, chrom TEXT, pos TEXT, ref TEXT, alt TEXT, PRIMARY KEY (sample, chrom, pos, ref, alt)) WITHOUT ROWID")
        connection.execute("CREATE TABLE common_variants (chrom TEXT, pos TEXT, ref TEXT, alt TEXT, PRIMARY KEY (chrom, pos, ref, alt)) WITHOUT ROWID")
        with connection:
            connection.executemany(
                "INSERT OR IGNORE INTO common_variants (chrom, pos, ref, alt) VALUES (?, ?, ?, ?)",
                ((columns[0], columns[1], columns[3], columns[4]) for columns in iter_vcf_records(common_path)),
            )
        with connection:
            variant_batch = []
            carrier_batch = []
            for columns in iter_vcf_records(second_path):
                variant_batch.append((columns[0], columns[1], columns[3], columns[4], variant_type(columns[3], columns[4])))
                carrier_batch.extend((sample, columns[0], columns[1], columns[3], columns[4]) for sample in carrier_samples(columns, common_samples))
                if len(variant_batch) >= 5000:
                    connection.executemany("INSERT OR IGNORE INTO second_variants (chrom, pos, ref, alt, type) VALUES (?, ?, ?, ?, ?)", variant_batch)
                    if carrier_batch:
                        connection.executemany("INSERT OR IGNORE INTO second_carriers (sample, chrom, pos, ref, alt) VALUES (?, ?, ?, ?, ?)", carrier_batch)
                    variant_batch.clear()
                    carrier_batch.clear()
            if variant_batch:
                connection.executemany("INSERT OR IGNORE INTO second_variants (chrom, pos, ref, alt, type) VALUES (?, ?, ?, ?, ?)", variant_batch)
            if carrier_batch:
                connection.executemany("INSERT OR IGNORE INTO second_carriers (sample, chrom, pos, ref, alt) VALUES (?, ?, ?, ?, ?)", carrier_batch)
        for columns in iter_vcf_records(first_path):
            key = (columns[0], columns[1], columns[3], columns[4])
            change_type = variant_type(columns[3], columns[4])
            first_type_counts[change_type] += 1
            match = connection.execute(
                "SELECT 1 FROM common_variants WHERE chrom=? AND pos=? AND ref=? AND alt=?", key
            ).fetchone()
            category = "common" if match else "onlyFirst"
            first_counts[category] += 1
            if match:
                common_type_counts[change_type] += 1
                connection.execute(
                    "UPDATE second_variants SET matched=1 WHERE chrom=? AND pos=? AND ref=? AND alt=?", key
                )
            else:
                only_first_type_counts[change_type] += 1
            for sample in carrier_samples(columns, common_samples):
                first_sample_stats[sample]["first"] += 1
                if match and connection.execute(
                    "SELECT 1 FROM second_carriers WHERE sample=? AND chrom=? AND pos=? AND ref=? AND alt=?",
                    (sample, *key),
                ).fetchone():
                    first_sample_stats[sample]["common"] += 1
            if len(first_preview[category]) < 200:
                first_preview[category].append(columns[:8])
        connection.commit()
        second_type_counts = {name: 0 for name in type_names}
        common_type_from_second = {name: 0 for name in type_names}
        only_second_type_counts = {name: 0 for name in type_names}
        for name, count in connection.execute("SELECT type, COUNT(*) FROM second_variants GROUP BY type"):
            second_type_counts[name] = count
        for name, count in connection.execute("SELECT type, COUNT(*) FROM second_variants WHERE matched=0 GROUP BY type"):
            only_second_type_counts[name] = count
        for name, count in connection.execute("SELECT type, COUNT(*) FROM second_variants WHERE matched=1 GROUP BY type"):
            common_type_from_second[name] = count
        second_sample_totals = {name: 0 for name in common_samples}
        for sample, count in connection.execute("SELECT sample, COUNT(*) FROM second_carriers GROUP BY sample"):
            second_sample_totals[sample] = count
        second_sample_common = {name: 0 for name in common_samples}
        for sample, count in connection.execute(
            "SELECT c.sample, COUNT(*) FROM second_carriers c JOIN second_variants v USING (chrom, pos, ref, alt) WHERE v.matched=1 GROUP BY c.sample"
        ):
            second_sample_common[sample] = count
        for columns in connection.execute("SELECT chrom, pos, ref, alt FROM second_variants WHERE matched=0"):
            second_only_count += 1
            if len(second_preview) < 200:
                second_preview.append([columns[0], columns[1], ".", columns[2], columns[3], ".", ".", "."])
        connection.close()
    finally:
        try:
            os.unlink(database_path)
        except OSError:
            pass
        try:
            import shutil
            shutil.rmtree(isec_dir)
        except OSError:
            pass

    first_total = first_counts["common"] + first_counts["onlyFirst"]
    second_total = sum(second_type_counts.values())
    union_total = first_counts["common"] + first_counts["onlyFirst"] + second_only_count
    different_total = first_counts["onlyFirst"] + second_only_count
    pct = lambda numerator, denominator: round((numerator * 100.0 / denominator), 2) if denominator else 0.0
    type_summary = []
    for name in type_names:
        common = common_type_from_second[name]
        only_a = only_first_type_counts[name]
        only_b = only_second_type_counts[name]
        type_summary.append({
            "type": name,
            "common": common,
            "onlyFirst": only_a,
            "onlySecond": only_b,
            "union": common + only_a + only_b,
            "percentOfUnion": pct(common + only_a + only_b, union_total),
        })
    sample_summary = []
    for sample in common_samples:
        a_count = first_sample_stats[sample]["first"]
        b_count = second_sample_totals[sample]
        common_a = first_sample_stats[sample]["common"]
        common_b = second_sample_common[sample]
        sample_summary.append({
            "sample": sample,
            "firstTotal": a_count,
            "secondTotal": b_count,
            "common": common_a,
            "onlyFirst": max(0, a_count - common_a),
            "onlySecond": max(0, b_count - common_b),
            "commonPercentFirst": pct(common_a, a_count),
            "commonPercentSecond": pct(common_b, b_count),
        })
    summary = {
        "firstFile": os.path.basename(first_path),
        "secondFile": os.path.basename(second_path),
        "identity": "Exact CHROM + POS + REF + ALT match",
        "commonCount": first_counts["common"],
        "onlyFirstCount": first_counts["onlyFirst"],
        "onlySecondCount": second_only_count,
        "firstTotal": first_total,
        "secondTotal": second_total,
        "unionTotal": union_total,
        "differentTotal": different_total,
        "commonPercentFirst": pct(first_counts["common"], first_total),
        "commonPercentSecond": pct(first_counts["common"], second_total),
        "commonPercentUnion": pct(first_counts["common"], union_total),
        "differentPercentUnion": pct(different_total, union_total),
        "typeSummary": type_summary,
        "sampleSummary": sample_summary,
        "commonPreview": first_preview["common"],
        "onlyFirstPreview": first_preview["onlyFirst"],
        "onlySecondPreview": second_preview,
        "reportPath": report_path,
    }
    lines = [
        "VCF comparison report",
        "=====================",
        f"File A: {summary['firstFile']}",
        f"File B: {summary['secondFile']}",
        f"Match rule: {summary['identity']}",
        "Note: use files on the same reference assembly. File-level matching uses exact CHROM, POS, REF, and ALT; sample overlap counts non-reference GT carriers for matching sample names.",
        "",
        f"Variants in A: {summary['firstTotal']}",
        f"Variants in B: {summary['secondTotal']}",
        f"Shared variants: {summary['commonCount']} ({summary['commonPercentFirst']}% of A; {summary['commonPercentSecond']}% of B; {summary['commonPercentUnion']}% of union)",
        f"Only in A: {summary['onlyFirstCount']} ({pct(summary['onlyFirstCount'], first_total)}% of A)",
        f"Only in B: {summary['onlySecondCount']} ({pct(summary['onlySecondCount'], second_total)}% of B)",
        f"Distinct variants in union: {union_total}",
        f"Different variants across both files: {different_total} ({summary['differentPercentUnion']}% of union)",
        "",
        "Variant-type breakdown (percent is of the distinct union)",
        "TYPE\tCOMMON\tONLY_A\tONLY_B\tUNION\tPERCENT_UNION",
    ]
    lines.extend(f"{item['type']}\t{item['common']}\t{item['onlyFirst']}\t{item['onlySecond']}\t{item['union']}\t{item['percentOfUnion']}%" for item in type_summary)
    lines.extend(["", "Per-sample non-reference genotype overlap (sample names present in both files)"])
    if sample_summary:
        lines.append("SAMPLE\tA_CARRIERS\tB_CARRIERS\tCOMMON\tONLY_A\tONLY_B\tCOMMON_PCT_A\tCOMMON_PCT_B")
        lines.extend(
            f"{item['sample']}\t{item['firstTotal']}\t{item['secondTotal']}\t{item['common']}\t{item['onlyFirst']}\t{item['onlySecond']}\t{item['commonPercentFirst']}%\t{item['commonPercentSecond']}%"
            for item in sample_summary
        )
    else:
        lines.append("No sample names are shared between the files, or sample GT fields are unavailable. Sample-level overlap was not calculated.")
    for label, key in (("Shared variants", "commonPreview"), ("Only in A", "onlyFirstPreview"), ("Only in B", "onlySecondPreview")):
        lines.extend(["", f"{label} (first {len(summary[key])} shown)", "CHROM\tPOS\tID\tREF\tALT\tQUAL\tFILTER\tINFO"])
        lines.extend("\t".join(record) for record in summary[key])
    with open(report_path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")
    summary["reportText"] = "\n".join(lines)
    return summary


def compare_many_vcfs(file_paths, output_dir, timestamp):
    """Build a directional percentage overlap matrix for every opened VCF pair."""
    file_names = [os.path.basename(path) for path in file_paths]
    safe_names = [output_stem(path, max_length=50) for path in file_paths]
    report_path = os.path.join(output_dir, f"vcf_all_comparisons_{timestamp}.txt")
    database_path = os.path.join(output_dir, f".{timestamp}.vcf_matrix.tmp.sqlite")
    isec_dir = tempfile.mkdtemp(prefix="vcf_matrix_isec_")
    type_names = ("SNP", "MNP", "Insertion", "Deletion", "Complex", "Symbolic / SV")
    try:
        isec_inputs = [prepare_isec_input(file_path, isec_dir, index) for index, file_path in enumerate(file_paths)]
        connection = sqlite3.connect(database_path)
        connection.execute("PRAGMA journal_mode=OFF")
        connection.execute("PRAGMA synchronous=OFF")
        connection.execute("CREATE TABLE variants (file_id INTEGER, chrom TEXT, pos TEXT, ref TEXT, alt TEXT, type TEXT, PRIMARY KEY (file_id, chrom, pos, ref, alt)) WITHOUT ROWID")
        connection.execute("CREATE INDEX variant_lookup ON variants (chrom, pos, ref, alt, file_id)")
        for file_id, file_path in enumerate(file_paths):
            batch = []
            with connection:
                for columns in iter_vcf_records(file_path):
                    batch.append((file_id, columns[0], columns[1], columns[3], columns[4], variant_type(columns[3], columns[4])))
                    if len(batch) >= 10000:
                        connection.executemany("INSERT OR IGNORE INTO variants (file_id, chrom, pos, ref, alt, type) VALUES (?, ?, ?, ?, ?, ?)", batch)
                        batch.clear()
                if batch:
                    connection.executemany("INSERT OR IGNORE INTO variants (file_id, chrom, pos, ref, alt, type) VALUES (?, ?, ?, ?, ?, ?)", batch)
        totals = {file_id: 0 for file_id in range(len(file_paths))}
        type_totals = {file_id: {name: 0 for name in type_names} for file_id in range(len(file_paths))}
        for file_id, count in connection.execute("SELECT file_id, COUNT(*) FROM variants GROUP BY file_id"):
            totals[file_id] = count
        for file_id, change_type, count in connection.execute("SELECT file_id, type, COUNT(*) FROM variants GROUP BY file_id, type"):
            type_totals[file_id][change_type] = count

        matrix = []
        pairs = []
        isec_pair_stats = {}
        for first_id in range(len(file_paths)):
            matrix_row = []
            for second_id in range(len(file_paths)):
                if first_id == second_id:
                    common = totals[first_id]
                else:
                    pair_key = (min(first_id, second_id), max(first_id, second_id))
                    if pair_key not in isec_pair_stats:
                        shared_path = os.path.join(isec_dir, f"shared_{pair_key[0]}_{pair_key[1]}.vcf")
                        write_isec_subset(isec_inputs[pair_key[0]], isec_inputs[pair_key[1]], shared_path, 2, 1)
                        shared_count = 0
                        shared_types = {name: 0 for name in type_names}
                        for columns in iter_vcf_records(shared_path):
                            shared_count += 1
                            shared_types[variant_type(columns[3], columns[4])] += 1
                        isec_pair_stats[pair_key] = (shared_count, shared_types)
                    common = isec_pair_stats[pair_key][0]
                percent = 100.0 if first_id == second_id else (round(common * 100.0 / totals[first_id], 2) if totals[first_id] else 0.0)
                matrix_row.append({"percent": percent, "commonCount": common, "rowTotal": totals[first_id], "columnTotal": totals[second_id]})
                if first_id < second_id:
                    only_first = totals[first_id] - common
                    only_second = totals[second_id] - common
                    type_common = isec_pair_stats[(first_id, second_id)][1]
                    type_rows = []
                    union = totals[first_id] + only_second
                    for change_type in type_names:
                        common_type = type_common[change_type]
                        only_a_type = type_totals[first_id][change_type] - common_type
                        only_b_type = type_totals[second_id][change_type] - common_type
                        type_union = common_type + only_a_type + only_b_type
                        type_rows.append({
                            "type": change_type,
                            "common": common_type,
                            "onlyFirst": only_a_type,
                            "onlySecond": only_b_type,
                            "union": type_union,
                            "percentOfUnion": round(type_union * 100.0 / union, 2) if union else 0.0,
                        })
                    pairs.append({
                        "firstFile": file_names[first_id],
                        "secondFile": file_names[second_id],
                        "commonCount": common,
                        "onlyFirstCount": only_first,
                        "onlySecondCount": only_second,
                        "firstTotal": totals[first_id],
                        "secondTotal": totals[second_id],
                        "commonPercentFirst": percent,
                        "commonPercentSecond": round(common * 100.0 / totals[second_id], 2) if totals[second_id] else 0.0,
                        "typeSummary": type_rows,
                    })
            matrix.append(matrix_row)
        connection.close()
    finally:
        try:
            os.unlink(database_path)
        except OSError:
            pass
        try:
            import shutil
            shutil.rmtree(isec_dir)
        except OSError:
            pass

    lines = [
        "All VCF pairwise comparison report",
        "===================================",
        "Cell value = percentage of variants in that row file also present in the column file.",
        "Diagonal = 100%. Match rule: exact CHROM + POS + REF + ALT; use the same reference assembly.",
        "",
        "Directional overlap percentage matrix",
        "FILE\t" + "\t".join(safe_names),
    ]
    for index, name in enumerate(safe_names):
        lines.append(name + "\t" + "\t".join(f"{cell['percent']:.2f}%" for cell in matrix[index]))
    lines.extend(["", "Per-file variant totals"])
    lines.append("FILE\tDISTINCT_VARIANTS\t" + "\t".join(type_names))
    for index, name in enumerate(safe_names):
        lines.append(name + "\t" + str(totals[index]) + "\t" + "\t".join(str(type_totals[index][kind]) for kind in type_names))
    for pair in pairs:
        lines.extend([
            "",
            f"{pair['firstFile']} vs {pair['secondFile']}",
            f"Shared: {pair['commonCount']} ({pair['commonPercentFirst']}% of A; {pair['commonPercentSecond']}% of B)",
            f"Only in A: {pair['onlyFirstCount']} ({round(pair['onlyFirstCount'] * 100.0 / pair['firstTotal'], 2) if pair['firstTotal'] else 0.0}% of A)",
            f"Only in B: {pair['onlySecondCount']} ({round(pair['onlySecondCount'] * 100.0 / pair['secondTotal'], 2) if pair['secondTotal'] else 0.0}% of B)",
            "TYPE\tCOMMON\tONLY_A\tONLY_B\tUNION\tPERCENT_UNION",
        ])
        lines.extend(f"{item['type']}\t{item['common']}\t{item['onlyFirst']}\t{item['onlySecond']}\t{item['union']}\t{item['percentOfUnion']}%" for item in pair["typeSummary"])
    with open(report_path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")
    return {
        "mode": "matrix",
        "files": file_names,
        "matrix": matrix,
        "pairs": pairs,
        "totals": [totals[index] for index in range(len(file_paths))],
        "typeTotals": [type_totals[index] for index in range(len(file_paths))],
        "reportPath": report_path,
        "reportText": "\n".join(lines),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("operation", choices=("organize", "filter", "compare", "compare-all"))
    parser.add_argument("input")
    parser.add_argument("output_dir")
    parser.add_argument("--min-qual", type=float)
    parser.add_argument("--min-depth", type=float)
    parser.add_argument("--min-af", type=float)
    parser.add_argument("--filters-json")
    parser.add_argument("--compare-with")
    parser.add_argument("--compare-files-json")
    args = parser.parse_args()

    if not os.path.isfile(args.input) or not re.search(r"\.vcf(?:\.gz)?$", args.input, re.I):
        raise RuntimeError("Select an existing .vcf or .vcf.gz file. BCF is not supported by this workflow yet.")
    os.makedirs(args.output_dir, exist_ok=True)
    stem = output_stem(args.input)
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")

    if args.operation == "compare":
        second_path = os.path.abspath(args.compare_with or "")
        if not os.path.isfile(second_path) or not re.search(r"\.vcf(?:\.gz)?$", second_path, re.I):
            raise RuntimeError("Select a second existing .vcf or .vcf.gz file to compare.")
        if os.path.samefile(args.input, second_path):
            raise RuntimeError("Choose two different VCF files to compare.")
        print(json.dumps({"success": True, **compare_vcfs(args.input, second_path, args.output_dir, timestamp)}))
        return
    if args.operation == "compare-all":
        try:
            requested_paths = json.loads(args.compare_files_json or "[]")
        except json.JSONDecodeError as error:
            raise RuntimeError("The opened VCF list could not be read for comparison.") from error
        file_paths = [os.path.abspath(str(value)) for value in requested_paths if value]
        if len(file_paths) < 2:
            raise RuntimeError("Open at least two VCF files before running all comparisons.")
        if len(file_paths) != len(set(os.path.normcase(value) for value in file_paths)):
            raise RuntimeError("The opened VCF list contains the same file more than once.")
        for file_path in file_paths:
            if not os.path.isfile(file_path) or not re.search(r"\.vcf(?:\.gz)?$", file_path, re.I):
                raise RuntimeError(f"Not an existing VCF file: {os.path.basename(file_path)}")
        print(json.dumps({"success": True, **compare_many_vcfs(file_paths, args.output_dir, timestamp)}))
        return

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

    count, preview, sample_name, chromosomes, vcf_columns, sample_names = read_preview(output_path)
    header_text = run_bcftools(["view", "--header-only", output_path]).rstrip()
    print(json.dumps({"success": True, "outputPath": output_path, "variantCount": count, "preview": preview, "sampleName": sample_name, "sampleNames": sample_names, "vcfColumns": vcf_columns, "headerText": header_text, "chromosomes": chromosomes}))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
