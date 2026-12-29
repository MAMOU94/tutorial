<p align="center">
  <img src="loading-screen.svg" alt="NGR startup screen with the octagonal R logo and tagline" width="900" />
</p>

<p align="center">
  <strong>Prepare data, run statistical workflows, and explore results in one desktop workspace.</strong>
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#what-the-application-is-for">How it works</a> ·
  <a href="#application-sections">Features</a> ·
  <a href="#installation">Install and develop</a>
</p>

NGR brings together an editable data workspace, R-powered analysis, R and Python tools, visualization, and optional AI assistance in an Electron and React desktop app.

## Screenshots

Each screenshot is stored separately. Click an image to view it at full size.

| Home | File Explorer |
| --- | --- |
| <a href="screenshots/ngr/01-home.png"><img src="screenshots/ngr/01-home.png" alt="NGR home screen" width="100%"></a> | <a href="screenshots/ngr/02-file-explorer.png"><img src="screenshots/ngr/02-file-explorer.png" alt="File Explorer" width="100%"></a> |

| Biostat setup | Omics setup |
| --- | --- |
| <a href="screenshots/ngr/03-biostat-setup.png"><img src="screenshots/ngr/03-biostat-setup.png" alt="Biostat analysis setup" width="100%"></a> | <a href="screenshots/ngr/04-omics-setup.png"><img src="screenshots/ngr/04-omics-setup.png" alt="Omics analysis setup" width="100%"></a> |

| Data Explorer | Data quality panels |
| --- | --- |
| <a href="screenshots/ngr/05-data-explorer.png"><img src="screenshots/ngr/05-data-explorer.png" alt="Data Explorer dataset view" width="100%"></a> | <a href="screenshots/ngr/06-data-quality-panels.png"><img src="screenshots/ngr/06-data-quality-panels.png" alt="Data quality and selection panels" width="100%"></a> |

| Data Agent | Text formatting |
| --- | --- |
| <a href="screenshots/ngr/07-data-agent.png"><img src="screenshots/ngr/07-data-agent.png" alt="Data Explorer AI assistant" width="100%"></a> | <a href="screenshots/ngr/08-text-formatting.png"><img src="screenshots/ngr/08-text-formatting.png" alt="Text formatting controls" width="100%"></a> |

| Advanced Mode chat | Advanced Mode editor |
| --- | --- |
| <a href="screenshots/ngr/09-advanced-mode-chat.png"><img src="screenshots/ngr/09-advanced-mode-chat.png" alt="Advanced Mode with AI chat" width="100%"></a> | <a href="screenshots/ngr/10-advanced-mode-editor.png"><img src="screenshots/ngr/10-advanced-mode-editor.png" alt="Advanced Mode code editor" width="100%"></a> |

| Code review | DESeq2 run |
| --- | --- |
| <a href="screenshots/ngr/11-code-review.png"><img src="screenshots/ngr/11-code-review.png" alt="Generated code review in Advanced Mode" width="100%"></a> | <a href="screenshots/ngr/12-deseq2-run.png"><img src="screenshots/ngr/12-deseq2-run.png" alt="DESeq2 workflow progress" width="100%"></a> |

| DESeq2 results | Plots gallery |
| --- | --- |
| <a href="screenshots/ngr/13-deseq2-results.png"><img src="screenshots/ngr/13-deseq2-results.png" alt="DESeq2 results tables" width="100%"></a> | <a href="screenshots/ngr/14-plots-gallery.png"><img src="screenshots/ngr/14-plots-gallery.png" alt="Plots gallery" width="100%"></a> |

| Plot palette | Combine plots |
| --- | --- |
| <a href="screenshots/ngr/15-plot-palette.png"><img src="screenshots/ngr/15-plot-palette.png" alt="Plot palette editor" width="100%"></a> | <a href="screenshots/ngr/16-combine-plots.png"><img src="screenshots/ngr/16-combine-plots.png" alt="Combine plots editor" width="100%"></a> |

| Genome Browser | Variant Review |
| --- | --- |
| <a href="screenshots/ngr/17-genome-browser.png"><img src="screenshots/ngr/17-genome-browser.png" alt="Integrated genome browser" width="100%"></a> | <a href="screenshots/ngr/18-variant-review.png"><img src="screenshots/ngr/18-variant-review.png" alt="Variant Review panel" width="100%"></a> |

| R Wrapper |
| --- |
| <a href="screenshots/ngr/19-r-wrapper.png"><img src="screenshots/ngr/19-r-wrapper.png" alt="DESeq2 R Wrapper" width="100%"></a> |

## What the application is for

The typical workflow is:

1. Open a workspace and load or create a dataset.
2. Inspect, filter, clean, and reshape the data in **Data Explorer**.
3. Choose an analysis section and configure variables and options.
4. Generate statistical results and plots.
5. Review, edit, and export the results, plots, or transformed dataset.

## Application sections

### File Explorer

The File Explorer provides access to files in the current project folder. It can:

- Browse folders and workspace files.
- Open supported files in the application.
- Open R and Python source files in the integrated editor.
- Keep the active file and console working directory aligned.
- Provide files to AI assistants as analysis context.

The workspace is intentionally restricted to the selected workspace root when files are accessed through the Electron bridge.

### Dataset loading and creation

Datasets can be loaded into the analysis workflow or created directly in Data Explorer. Spreadsheet workbooks can expose multiple sheets, and the active sheet can be renamed, added, deleted, or switched.

The Data Explorer can also create an empty dataset/data frame by specifying the number of rows, columns, and an optional column-name prefix.

### Analysis Configuration

This section is the main statistical workflow. It allows the user to select an analysis family, choose variables, configure assumptions and model options, and generate results.

#### Descriptive Explorer

Used to understand individual variables and relationships before formal testing.

- **Univariate Explorer**: distributions, histograms, summaries, and variable profiles.
- **Bivariate Explorer**: relationships between variable pairs using charts such as scatter, bar, grouped, or mosaic-style views.
- Automatic or manual chart selection.
- Single-variable or multi-variable analysis scopes.
- Correlation matrix support through the descriptive workflow.

#### Inferential Analysis

Used for hypothesis testing and group comparisons.

- **Group Comparison**: t-tests, ANOVA, Kruskal–Wallis, and categorical group comparisons such as chi-square when appropriate.
- **Factorial ANOVA**: between-subject, repeated-measures, and mixed designs.
- **One Value Test**: compare a variable with a known reference value.
- **Correlation Matrix**: pairwise Pearson and Spearman correlations with normality-aware handling.
- Paired and independent sample choices.
- Optional second grouping factor and subject identifier for factorial or repeated-measures designs.
- Automatic test-path selection in supported workflows. The analysis checks the design and assumptions such as normality, and variance homogeneity where applicable, to choose a parametric or non-parametric path. The selected test and diagnostics are shown with the results; users should review them for their study design.

#### Machine Learning and Regression

The currently functional regression workflow supports:

- **Auto** model selection.
- **Linear Regression** for numeric outcomes.
- **Logistic Regression** for binary outcomes.
- **Ordinal Logistic Regression** for ordered categorical outcomes.
- Automatic or manual predictor selection.
- Train/test split selection.
- Classification threshold configuration for logistic regression.
- Standardization of numeric predictors.
- Saved-model prediction support where available in the workflow.

The interface also exposes KNN, Decision Tree, Random Forest, and SVM entries. These are displayed as initializing/coming-soon modules rather than completed analysis workflows.

#### Multivariate Analysis

Used to explore structure across several variables or data blocks.

- **PCA** and **PCA Biplot** for variance reduction and joint score/loading views.
- **Hierarchical Clustering** with dendrogram and cluster-cut options.
- **CA** for categorical row-by-column structure.
- **MCA** for multiple categorical variables.
- **Co-Inertia** for joint structure across two data blocks.
- **BCA** for between-class separation across groups.
- Optional grouping, clustering, contribution, and representation controls depending on the selected technique.

### Bioinformatics

The Bioinformatics section groups sequence-analysis workflows and their input configuration.

- **FastQ Quality**: FastQC, fastp, and MultiQC workflows for sequence quality control and preprocessing.
- **Alignment**: Bowtie2, BWA, and HISAT2 options for read alignment.
- **Metagenomics**: Kraken 2 and MetaPhlAn options for taxonomic classification and microbial profiling.
- **eccDNA Finder**: mapping or assembly workflows for Nanopore/ONT or Illumina reads, with reference/index, query, paired-read, thread, and output settings.
- **DNA-seq**: options for variant calling, ChIP-seq, ATAC-seq, and methyl-seq.
- **RNA-seq**: bulk RNA-seq and single-cell RNA-seq options.

The FastQ, alignment, metagenomics, and eccDNA panels expose their workflow configuration. DNA-seq and RNA-seq entries are currently represented as preparation panels in the interface, so their complete execution support may depend on the installed runtime/tooling.

Bioinformatics tools use Conda-compatible environments. Micromamba is the default environment manager; supported setup paths can also use Mamba or Conda. FastQC uses a `fastq_quality` environment, while eccDNA Finder can use an environment bundled with the app and copied to `~/.ngr/micromamba-root` on first launch. Running a workflow still requires its environment, packages, compatible tools, and valid input files.

#### Genome Browser (IGV)

The **IGV** sidebar panel embeds the IGV genome browser for viewing genomic loci and tracks in the desktop app. It includes built-in reference presets for human (`hg38`, `hg19`), mouse (`mm39`, `mm10`), rat (`rn6`), zebrafish (`danRer11`), fruit fly (`dm6`), *C. elegans* (`ce11`), and yeast (`sacCer3`). Reference and track data must be available locally for offline use.

- Add local BAM, CRAM, VCF, BED, GTF/GFF, BigWig, BigBed, WIG, SEG, MAF, and Hi-C tracks, or choose VCF tracks from App Results.
- Select the required index files together with indexed data when needed (`.bai`, `.crai`, `.tbi`, or `.csi`).
- Load a local FASTA or UCSC `.2bit` reference. FASTA references work best with their `.fai` index; compressed FASTA can also use `.gzi`. GTF/GFF/BED files selected with the reference are added as annotation tracks.
- Search a locus, navigate chromosomes, inspect genes and tracks, and open a variant from Variant Review in IGV.

#### Variant Review

The **Variant Review** sidebar panel validates and organizes VCF headers, previews variants, and applies optional filters. Select a `.vcf` or `.vcf.gz` file, or choose one from App Results.

1. **Validate & Organize** checks the required VCF columns and header definitions, arranges metadata definitions, writes an organized BGZF VCF under `Variant_Review/`, and creates a tabix index.
2. **Apply Filter** runs on the organized result without selecting the original file again. Filters can be combined: mutation type, chromosome, locus (`chr:start` or `chr:start-end`), gene, minimum QUAL, minimum INFO/DP, and minimum INFO/AF. Gene filtering uses existing `ANN` or `CSQ` annotations; it does not add annotations.

The panel displays the organized header and variant preview, can open either in File Reader, and can export the **displayed preview rows** as CSV, XLSX, or PDF. The preview currently shows up to 200 rows. Variant processing uses `bcftools` from a Conda-compatible `variant_review` environment; use **Set up tools** in the panel once if it is not ready. Filtering and indexing run locally on the selected files.

### Data Explorer

Data Explorer is the app's working dataset and spreadsheet-style preparation area. The uploaded or created data shown in the grid is the active dataset used by Analysis Configuration, not a separate display copy. Common data preparation can be done directly in the DEM without writing R or Python code; users then choose analysis variables and options in Analysis Configuration.

It works on the current working dataset and provides:

- Live table editing, row selection, column selection, search, and filtering.
- Row insertion/deletion and column insertion/deletion.
- Inline cell editing and column renaming.
- Column reordering and column styling/color controls.
- Missing-value inspection and cleanup actions.
- Group and level selection, including multi-column group focus.
- Group summaries and calculated totals.
- Sorting and distinct-row operations.
- Rename selected group levels.
- Merge columns vertically.
- Reshape wide data to long format.
- Separate one column into multiple columns.
- dplyr/tidyr-style transformation pipelines.
- Dataset undo and workspace restoration points.
- Workbook sheet management.

#### Confidentiality mode

The objective of **Confidentiality mode** is to keep original values from the active Data Explorer dataset out of AI requests that use the DEM as context. This helps preserve the originality of your data and reduces the chance of sharing copyright-sensitive values with an AI provider. Turn on the **Confidentiality** switch to replace those values locally with synthetic values before the dataset is provided as AI context. Numeric values are randomized, dates are replaced with synthetic dates, and categorical values are replaced with aliases. Repeated categories and row order are retained, so the resulting table is useful for demonstrations and workflow setup but should not be treated as anonymized research data.

While the mode is on, Data Explorer edits are temporary: dataset exports and database write-back are disabled, and the synthetic values are not written to the source file or dataset cache. Turn the mode off to restore the original in-memory dataset. Switching to a different file or sheet turns the mode off automatically. If Data Explorer is connected to the R editor, the synthetic dataset can be synced there as well.

After the AI finishes generating R code, turn Confidentiality mode off before running it on the original dataset. The app restores the original DEM values and automatically changes matching quoted synthetic category aliases in open R editor tabs back to their original level names. Review the generated code before running it: this translation does not validate the code or replace randomized numeric and date values that may have been written as literals.

#### Data Explorer tools

- **Data View**: edit and inspect the current table.
- **Data Quality**: view row completeness, missing values, and dataset dimensions.
- **Selection**: select rows, columns, groups, or levels for focused operations.
- **Clean**: apply missing-value and replacement operations to the selected scope.
- **Columns**: manage column structure, names, ordering, and styling.
- **Calculations**: calculate totals and summary statistics for selected data.
- **AI Data Agent**: ask an AI provider to inspect or transform the current dataset.

#### Database connections

The Database panel connects through ODBC using an installed driver or configured DSN. It can browse database tables and views, load a selected table into Data Explorer, and save a dataset as a new database table. Saved login details use the operating system credential store.

Loaded database tables are read-only from the DEM by default. The user can enable read/write and choose automatic or manual write-back for supported table edits, visible-column changes, and checked-row selection. Unchecking a row removes it from the database while retaining it locally in the DEM; checking it again restores it. Search remains local and does not change database rows. Write-back to an existing table requires a primary key and is unavailable for truncated previews or unsupported table types. Database previews have row and memory limits.

### Results and Analysis Reports

After an analysis runs, the results area presents statistical summaries, assumption checks, test paths, model diagnostics, pairwise comparisons, and interpretation details when returned by the analysis engine.

Results can include:

- Descriptive summaries and variable-level statistics.
- Test statistics, p-values, confidence intervals, and effect-size information when available.
- Normality, homogeneity, and sphericity checks where relevant.
- Regression coefficients, model metrics, predictions, and classification information.
- Multivariate coordinates, contributions, clustering details, and biplot data.
- Bioinformatics workflow status and eccDNA evidence summaries.

### Plots Gallery and Plot Editor

Generated plots are collected in the Plots Gallery. Users can:

- View generated plots and expand them for detailed inspection.
- Copy or download plot images.
- Delete individual plots or clear the gallery.
- Edit plot titles, axis labels, units, colors, legends, text, scales, and custom reference elements.
- Toggle chart-specific elements such as points, labels, biplot layers, cluster displays, and annotations when supported by the chart type.

### Advanced Mode: R, Python, and SQL Editor / Console

Advanced Mode provides R and Python editors and interactive consoles, plus a SQL editor/console when a database is connected.

- Edit R and Python files with syntax-aware editors.
- Open and save R, Python, and SQL scripts.
- Open files from the workspace browser.
- Run interactive R or Python console sessions.
- Run SQL against the active ODBC database connection and view query result sets in the console.
- Save editor files and console sessions.
- Change the console working directory.
- Use package installation support for Python.
- Use AI to generate, explain, lint, or repair code.
- Give the coding assistant active dataset or connected database schema context when available.
- Compare R wrapper code with the project’s reference/golden wrapper where enabled.

#### R editor agents and generated code

The R editor assistant defaults to the **General R** agent for everyday R coding, data manipulation, and plots. The **Subagent** selector can route a request to the DESeq2 specialist when differential-expression analysis is needed. Agent instructions can be opened from the selector in File Reader.

The DESeq2 specialist uses the workbook and dataset context already available to the editor, asks for missing design details, and generates its script in confirmed steps. It does not execute the analysis. In the proposed-code diff, a **Run** button executes only the added code block it belongs to; R Markdown chunk buttons run that individual chunk.

The DEM can be connected to the R console and synchronized into R as a data frame, automatically or manually. R and Python data frames can be synchronized back into Data Explorer. The SQL console uses the active database connection directly; SQL changes to the database trigger a refresh of the loaded DEM table and, when connected, its R data frame. The DEM read/write toggle applies to grid write-back only. SQL operations follow the connected database account's permissions and can change the database even when DEM grid write-back is off.

The statistical analysis engine is primarily R-based, while Python is used for supporting workers and selected bioinformatics/data-processing utilities.

### Integrated Terminal

Advanced Mode also provides a terminal for running commands in the selected working directory. It runs the user's system shell and is separate from the interactive R and Python consoles. Commands use the permissions and tools available on the local machine.

### AI Assistant tools

AI features are available in several parts of the application:

- General AI assistant for research questions and result interpretation.
- AI Data Agent inside Data Explorer for dataset inspection and transformation.
- R/Python editor assistant for code generation and editing.
- Local model support through Ollama when configured.
- Cloud/provider connections such as OpenAI-compatible endpoints and other configured providers.
- Codex, Claude, OpenCode, Antigravity, Gemini, ChatGPT, and other provider integrations where authenticated and enabled.
- AI-generated reports from completed analysis results.

Provider keys and local AI settings should be stored in the application configuration or environment, never committed to the repository.

### Research panel

The Research panel provides shortcuts to the AI Assistant and external research resources, including Google Scholar, arXiv, PubMed, GenBank, and NCBI SRA. These links open external services; the panel does not itself search or download their content.

### File Reader

File Reader displays supported documents from the workspace, including PDF, text, Markdown, DOC, DOCX, JSON, and JSONC files. Document reading is subject to file-type and size limits.

### Quality Control panel

The Quality Control panel scans the workspace for FastQC HTML reports and displays a selected report inside the app. It also provides access to the FastQC analysis assistant. Running quality-control tools and generating reports depends on the configured workflow and installed software.

### Model Memory

Model Memory lists saved regression models. Users can load a saved model setup back into Machine Learning analysis, remove saved models, and use supported linear or logistic models to make predictions from an uploaded CSV or Excel dataset.

### Themes and interface settings

The Theme Library controls the application appearance. The built-in interface currently provides the dark theme, with support for importing VS Code theme files in supported formats.

## Export options

Depending on the active section, NGR can export:

- Working datasets as CSV or XLSX.
- Data Explorer content as PDF.
- Generated plots as image files.
- Detailed statistical reports.
- Model summaries as CSV, XLSX, or PDF.
- R editor files and console sessions.

## Technology stack

- **Desktop shell**: Electron
- **Frontend**: React, Vite, Tailwind CSS, Recharts, CodeMirror, Lucide
- **Statistical engine**: R scripts and wrappers
- **Data/utility workers**: Python
- **IPC bridge**: Electron `preload.js` and `main.js`
- **AI integrations**: local and cloud provider adapters

## Requirements

- Node.js 16 or newer
- Python 3
- R and the R packages required by the analysis wrappers
- Optional: Ollama or configured cloud AI credentials
- Optional: bioinformatics tools and runtimes required by the selected workflow

## Installation

Install the root dependencies:

```bash
npm install
```

Install the React application dependencies:

```bash
cd react-app
npm install
cd ..
```

Install Python dependencies:

```bash
python3 -m pip install -r requirements.txt
```

The required R packages depend on the workflows you use. Install the packages required by the analysis scripts and any selected bioinformatics tools before running those workflows.

## Running the application

Build the React renderer and launch Electron:

```bash
npm run electron-dev
```

Launch Electron using the current renderer build:

```bash
npm run start
```

Run the React development server only:

```bash
cd react-app
npm run dev
```

Build the React renderer:

```bash
npm run react-build
```

### Linux Electron layout troubleshooting

The application works correctly on Linux with the setup described above. Linux is the primary tested desktop platform.

The browser development server and Electron load different outputs:

- `cd react-app && npm run dev` serves the current React source locally.
- `npm start` loads the compiled renderer from `react-app/dist/`.

After changing JSX or CSS, rebuild before launching Electron:

```bash
npm run react-build
npm start
```

The desktop window starts at `1280 × 800`. Use the **Window scale** menu in the top bar to fit it to the monitor or choose a saved scale from 75% to 150%. The scale choice is remembered between launches.

After changing `main.js`, JSX, or CSS, rebuild the React renderer and restart Electron:

```bash
npm run react-build
npm start
```

Do not edit `react-app/dist/` manually because it is generated by the build command.

`npm run electron-dev` rebuilds the React renderer and launches Electron in one command.

### Linux AppImage

Build the standard Linux AppImage:

```bash
npm run dist:appimage
```

The output is created at `dist_electron/NGR-1.3.0.AppImage`. This standard AppImage bundles Electron and the application source, but uses the host machine's R, Python, Ollama, and other system runtimes. Install those host dependencies before using the related features.

### Linux Debian package

Build a `.deb` package without bundled R, Python, Ollama, or portable system runtimes:

```bash
npm run dist:deb
```

The output is created at `dist_electron/ngr_1.3.0_amd64.deb`. Electron and the application JavaScript dependencies are included so the desktop application can launch; R, Python, Ollama, and their libraries must be installed on the host Linux system.

## Validation commands

Run the frontend lint check:

```bash
cd react-app
npm run lint
```

Check the Python worker syntax:

```bash
python3 -m py_compile missing_value_predictor.py
```

Check the configured local Ollama integration:

```bash
npm run test:ollama-local
```

## Project structure

```text
main.js                  Electron main process and IPC handlers
preload.js               Renderer-to-main IPC bridge
analysis_wrapper.R       Statistical analysis wrapper
analysis_worker.R        R editor/analysis worker support
missing_value_predictor.py
                         Missing-value prediction worker
react-app/src/App.jsx    Main React application wiring
react-app/src/components/
                         Reusable UI, Data Explorer, results, plots, and console components
react-app/src/index.css  Application styling and theme overrides
scripts/                 Setup, packaging, and local integration helpers
assets/                  Application and packaging assets
react-app/dist/          Generated frontend build output
```

## Documentation

For the lower-level function and IPC reference, see [`skills/README_FUNCTIONS.md`](./skills/README_FUNCTIONS.md).
For a source-based comparison with Galaxy and jamovi, see [`NGR_vs_Galaxy_vs_Jamovi.md`](./NGR_vs_Galaxy_vs_Jamovi.md).

## Security and data handling

NGR can execute R/Python processes and connect to local or cloud AI providers. **Confidentiality mode is designed to keep the active DEM's original cell values out of AI requests that use the DEM as context.** It replaces those values locally before the AI context is built. Column names and structural details such as row and column counts can still be included, and the mode does not redact original data pasted into a prompt, attached separately, or supplied through another app feature. It is not a security boundary or a guarantee of anonymization. Check the context and provider before sending data to an AI service, especially a cloud provider.

Review provider settings before use, avoid storing credentials in source files, and do not commit API keys or sensitive datasets.
