# CustomVocabularyBuilder
Builds OMOP-shaped custom vocabularies from SSSOM-style mapping sheets. Previously TuftsCTSI/CVB. To add a vocabulary, see [Adding a Vocabulary](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Adding-a-Vocabulary); starter files are in [`docs/starter/`](docs/starter/).

**Documentation.** The guides are on the [project wiki](https://github.com/OHDSI/CustomVocabularyBuilder/wiki): [Find and Use a Vocabulary](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Find-and-Use-a-Vocabulary), [Submit or Update a Vocabulary](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Submit-or-Update-a-Vocabulary), [Adding a Vocabulary](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Adding-a-Vocabulary), [Mapping Input Reference](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Mapping-Input-Reference), [Mapping Field Reference](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Mapping-Field-Reference), [OMOP Metadata Crosswalk](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/OMOP-Metadata-Crosswalk), [Relationship and Domain Rules](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Relationship-and-Domain-Rules), [Concept IDs and Lifecycle](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Concept-IDs-and-Lifecycle), [Review and Validate a Build](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Review-and-Validate-a-Build), [Validation Check Index](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Validation-Check-Index), [Run Locally](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Run-Locally), [Release Packages and Provenance](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Release-Packages-and-Provenance), [Troubleshooting](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Troubleshooting) and a page for each vocabulary. This README describes the current code; when the two differ, change the wiki page too.

Core vocabulary tables (e.g. Athena) are read-only. Each project's additions live in shared `<schema>.*_delta` tables keyed by `project_id`, and each project gets views named `<project>_<table>` (e.g. `mimic4_concept`) in the same schema that union the core tables with its own delta.

## Reserved ID ranges
Projects reserve a block in the two-billion concept_id space (max 2.147b). A block is `[start, end)`; the `projects/<id>/project.yml` values must match this table.

| Project    | Block start (bil) | Block end (bil) | Mapping sheet |
|------------|-------------------|-----------------|---------------|
| OHDSI GIS  | 2.05150           | 2.05250         | [sheet 1](https://docs.google.com/spreadsheets/d/1_v1lShEJLtAhBBZEIv8fPTVKjyBOJ-NA_cibyAXMZG8/export?format=csv&gid=1914144239), [sheet 2](https://docs.google.com/spreadsheets/d/1_v1lShEJLtAhBBZEIv8fPTVKjyBOJ-NA_cibyAXMZG8/export?format=csv&gid=379331907), [sheet 3](https://docs.google.com/spreadsheets/d/1_v1lShEJLtAhBBZEIv8fPTVKjyBOJ-NA_cibyAXMZG8/export?format=csv&gid=1153370593), [relationship definitions](https://docs.google.com/spreadsheets/d/1_v1lShEJLtAhBBZEIv8fPTVKjyBOJ-NA_cibyAXMZG8/export?format=csv&gid=1368411041) |
| MIMIC4     | 2.06150           | 2.06350         | [sheet](https://docs.google.com/spreadsheets/d/1LgNSwxx7uDjc6hAJb4m6o_6WvVmuBgH5QYzAqeS3aD0/edit?gid=1932813645) |
| PSYCHIATRY | 2.07150           | 2.07250         | [sheet](https://docs.google.com/spreadsheets/d/1hWFDQ620buxGAZPXDPRHXbs-tz5m3zqEGWBgyCEPYtM/export?format=csv&gid=0) |
| WAVEFORM   | 2.08150           | 2.08250         | [sheet](https://docs.google.com/spreadsheets/d/1oHA_v3ejNQrv1vjkviUKzMQZX1hbt88bmMOG8Kpc4DE/export?format=csv&gid=9889984) |
| O3         | 2.11150           | 2.11160         | [TG263 mappings](https://docs.google.com/spreadsheets/d/1_2V0doiJ38tsVXVS9ZQ-hD-2A-NjQb-iB-cZ4q_XJ1A/edit?gid=1047042325), [relationship definitions](https://docs.google.com/spreadsheets/d/1_2V0doiJ38tsVXVS9ZQ-hD-2A-NjQb-iB-cZ4q_XJ1A/edit?gid=75584082), [concept classes](https://docs.google.com/spreadsheets/d/1_2V0doiJ38tsVXVS9ZQ-hD-2A-NjQb-iB-cZ4q_XJ1A/edit?gid=885634518) |
| EVIQ       | 2.11160           | 2.11170         | [eviQ mappings](https://docs.google.com/spreadsheets/d/1nbbyGjRlJ7TCq_-3Pm6o2W1klr6BGHuzCCZPO404Kf8/export?format=csv&gid=1916103000), [relationship definitions](https://docs.google.com/spreadsheets/d/1nbbyGjRlJ7TCq_-3Pm6o2W1klr6BGHuzCCZPO404Kf8/export?format=csv&gid=1893842660), [concept classes](https://docs.google.com/spreadsheets/d/1nbbyGjRlJ7TCq_-3Pm6o2W1klr6BGHuzCCZPO404Kf8/export?format=csv&gid=955877149) |
| DICOM      | 2.12800           | 2.12810         | none (medical imaging); built with `build dicom` from `legacy/DICOM/Ontology` |
## Requirements
R with `DatabaseConnector`, `SqlRender`, `yaml` and `jsonlite`, and a JDK (needed by `rJava`). The PostgreSQL JDBC driver is downloaded on first use into `~/.cvb/jdbc` (override with `DATABASECONNECTOR_JAR_FOLDER`). The delta schema defaults to the core schema; set `CVB_SCHEMA` to change it (it may equal `CVB_CORE`; no schemas are created, so it must already exist) (and `CVB_CORE` for the core vocabulary schema). Set `PGSSLMODE=require` for a remote host that needs TLS.

## Usage
Connection uses the standard `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD` variables; `CVB_CORE` names the core vocabulary schema (default `vocabulary`).

```
bin/cvb init                             # create the delta schema, register projects
bin/cvb import-legacy <project> [dir]    # one-time load of an existing *_delta CSV set
bin/cvb build <project> [--dry-run] [--file mapping.csv]
bin/cvb check-sheet <project> [--file mapping.csv] [--db]   # checks the mapping sheets before a build
bin/cvb indexes                               # once per database: indexes on the core vocabulary tables (about 4 GB on a full Athena load), which speed up the build and checks
bin/cvb validate <project>               # exits non-zero if any error-level check fails
bin/cvb export <project>                 # writes release/<project>/*.csv
```

## GitHub Action (review, then apply)
`.github/workflows/build.yml` runs from **Actions > Build vocabulary > Run workflow**. Type the project id (any folder under `projects/`; see [Adding a Vocabulary](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Adding-a-Vocabulary)). With `apply` unchecked it only does a dry run (nothing is written) and uploads `review-<project>`: CSVs of new, changed and deprecated concepts, added and removed relationships, changed mapping metadata (`metadata_changed.csv`), how each concept's domain was resolved (`domain_resolution.csv`), changes in Standard status (`standard_status_changes.csv`; an existing Standard concept that the sheet maps to another concept becomes non-Standard, and a non-Standard concept is never promoted), concepts whose `Maps to` targets changed or were lost (`mapping_targets_changed.csv`), added and removed synonyms (`synonyms_changed.csv`), published codes whose ID differs from the sheet's (`id_continuity.csv`), what became of every input row (`input_rows.csv`: the source file and row, the concept and relationship it produced, its author and reviewer, and whether it produced a relationship, supported an existing one, defined a concept only, duplicated an earlier row or was rejected, with the reason; a copy goes into the package under `Provenance/`), and the validation results (`validation.csv`, plus the offending rows of each failed check under `validation/`). Before the build, the dry run checks the project's mapping sheets (`check-sheet --db`), prints the problems by sheet and row, and uploads them as `sheet-check-<project>`. Errors there are reported as a warning and don't stop the dry run. If an apply would be refused, the dry run prints each reason as `would abort: ...` and lists them in `would_abort.txt`.

A dry run also uploads `package-<project>`, the full candidate vocabulary for inspection, even if checks fail:

```
Mappings/       # snapshots of the inputs this run was built from
Ontology/       # the project's delta tables as an apply would leave them
manifest.json   # build commit, core vocabulary version, checksums and any would-abort reasons
```

After the review, run it again with `apply` checked. That job waits for approval on the `apply` environment, then builds (which validates before committing) and publishes a GitHub release. The release zip has the same layout as the candidate package: `Mappings/`, `Ontology/`, `Provenance/` and `manifest.json`. The same files are also committed under `projects/<project>/` on the release tag (a commit on no branch), so the Browser or a reviewer can open an individual CSV, for example `projects/gis/Ontology/concept_delta.csv` at that tag, without unpacking the zip. The zip and the standalone files come from the same build. Add `publish_mappings: false` to `project.yml` to leave the source mapping snapshots out of both where they may not be redistributed.

One-time setup in the GitHub repo (Settings > Secrets and variables > Actions):
- **Secrets:** `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD`, `CVB_CORE` (the schema that holds the core vocabulary tables). Optional: `CVB_SCHEMA` (defaults to `CVB_CORE`) and `PGSSLMODE` (e.g. `require`).
- **Environment:** Settings > Environments > New environment named `apply`, with yourself under Required reviewers.
- **Workflow permissions:** Settings > Actions > General > Workflow permissions > Read and write.
- The database host must accept connections from GitHub-hosted runners.

## Projects without a mapping sheet
If `project.yml` has no `sheet`, `build` loads the CSVs in `legacy_dir` instead, with the same review files, validation gate and candidate package. Those files are the source of truth: each apply replaces the project's delta rows with them. A build is refused if it would delete a concept or relationship that already exists, so retire one by setting its `invalid_reason`. `import-legacy` remains a one-time load that skips review and validation.

## Mapping sheets
`sheet` in `project.yml` is a CSV export URL, or a list of them for a vocabulary kept on several tabs or sheets. Use one URL per tab:

```
https://docs.google.com/spreadsheets/d/<sheet id>/export?format=csv&gid=<tab id>
```

**Share each sheet with "Anyone with the link can view".** The build downloads the CSV without signing in, so it can't read a private sheet.

The tabs are read in the order listed and their rows are combined, so rows for the same code may sit on different tabs. Where they disagree on a concept's name, domain or class, the earliest row that is not rejected wins. Domain and class are set when a concept is created; later differences are listed in `concepts_changed.csv` but not applied.

Headers are matched ignoring case and surrounding spaces. Other columns are ignored, and a missing column is treated as blank.

| Column | Use |
|---|---|
| `source_code` | Required. Identifies the concept within its vocabulary, ignoring case |
| `source_description` | Required. Concept name |
| `source_description_synonym` | Synonyms, separated by `\|\|` |
| `source_concept_id` | ID of an existing custom concept, if known. A published code keeps its published ID. An ID that belongs to a concept with another code or in another vocabulary stops the build (`id_continuity.csv` lists the published code) |
| `source_vocabulary_id` | Defaults to the project's first vocabulary |
| `source_domain` (or `source_domain_id`) | If blank, the concept inherits a domain from its plain `Maps to` Standard targets (never `Maps to value`). One target domain is used as is. Several are allowed together only if compatible, and then the highest priority wins: Measurement, Procedure, Condition, Drug, Device, Observation. Incompatible pairs (Measurement with Condition, Device or Drug; Procedure with Condition; Condition with Device or Drug; Observation with Device or Drug) and unknown domains inherit nothing. Different explicit domains for one code stop the build. An existing concept keeps its domain (with a warning in the build summary); a new concept left without a domain is skipped. `domain_resolution.csv` in the review files shows what was explicit, inferred or unresolved |
| `source_concept_class_id` | If blank, taken from `classes` using `source_code_set`, otherwise `Suppl Concept` |
| `source_code_set` | Key into `classes` |
| `target_concept_id` | Target in the core vocabulary or among the project's existing concepts; blank or `0` means none |
| `target_concept_code`, `target_vocabulary_id` | Alternative when there is no target ID: the code of another concept in the same build. The vocabulary defaults to the source vocabulary |
| `relationship_id`, `predicate_id` | The relationship to the target (see below) |
| `mapping_justification` | **Required on every row with a target**: a SEMAPV identifier such as `semapv:ManualMappingCuration`. A blank or invalid value is an error with the sheet and row, `check-sheet` reports it and the build stops (`justification_issues.csv`). Nothing is filled in by default |
| `confidence`, `author_label` (or `author_name`), `reviewer_label` (or `reviewer_name`), `mapping_tool`, `mapping_tool_version` | Copied to `mapping_metadata` for rows with a `target_concept_id` |

Every field's type, accepted values, aliases and examples are in [Mapping Field Reference](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/Mapping-Field-Reference); where each lands in the OMOP tables is in the [metadata crosswalk](https://github.com/OHDSI/CustomVocabularyBuilder/wiki/OMOP-Metadata-Crosswalk).

These alternative column names are also accepted: `source_concept_code` and `subject_id` for `source_code`; `subject_label` for `source_description`; `source_system` for `source_code_set`; `source_concept_class` for `source_concept_class_id`; `object_id` for `target_concept_id`. If both names of a pair are present, a blank cell takes the other column's value and two different values stop the build. Rows with a blank code or description, a target ID that can't be found, or a missing or unknown relationship are rejected. The build summary counts them by reason and prints the first few.

### Checking sheets before a build
`bin/cvb check-sheet <project>` downloads the project's sheets and lists every problem by sheet and row (the header is row 1), without touching the database. It exits non-zero if there are errors, and writes all rows to `release/<project>/sheet_check.csv`.

- **Errors** are rows the build would skip or refuse: a blank code or description, a domain, class or vocabulary over 20 characters, a target ID that isn't a number, a confidence outside 0 to 1, an unknown predicate, a target with no usable relationship, or a column given under two names with different values.
- **Warnings** are likely mistakes or differences from the mapping workbook format: missing workbook columns, duplicate rows, a code with different descriptions or domains, broad/narrow rows on a code that also has an exact or close mapping, codes or descriptions that will be shortened, a `source_concept_id` outside the project's block, and a `mapping_justification` that isn't a SEMAPV identifier.
- With `--db` it also checks, against the vocabulary tables, that targets exist (and are Standard and valid), that `relationship_id`, domains and classes exist, and that `target_domain_id` matches. This needs the database settings and an initialised schema.

Predicates may be written with or without the `skos:` prefix (`exactMatch` or `skos:exactMatch`).

## Project settings (`project.yml`)
| Key | Use |
|---|---|
| `project_id`, `id_start`, `id_end` | Project name and reserved ID block |
| `id_split` | Optional. The point that separates the two ID counts; defaults to the middle of the block |
| `vocabulary` or `vocabularies` | `{id, name}`, or a list of them. The first is the default |
| `force_vocabulary` | `true` puts every row in the first vocabulary, whatever the sheet says |
| `sheet` | Mapping sheet URL or list of URLs |
| `relationships` | URL of a custom relationship definitions tab |
| `classes` | Map from `source_code_set` to concept class |
| `concept_classes` | Custom concept classes to create: a list of `{id, name}`, or the URL of a tab with one row per class |
| `domains` | Custom domains to create: a list of `{id, name}`, or the URL of a tab with one row per domain |
| `rename` | Shorter replacements for long domain and class names |
| `license`, `license_url`, `rights_holder`, `attribution`, `source_url`, `source_version`, `constraints` | Optional, inside each `vocabulary` entry: source and licence details (see below) |
| `legacy_dir` | Existing delta CSVs, used by `import-legacy` and by projects without a sheet |
| `publish_mappings` | `false` leaves `Mappings/` out of the release zip and the tagged files (default: published) |

### Recording sources and licences
Each vocabulary entry in `project.yml` can say where it comes from and under what terms it may be reused. All fields are optional text:

```yaml
vocabularies:
  - id: TG263
    name: AAPM TG-263 structure nomenclature
    license: CC BY 4.0
    license_url: https://creativecommons.org/licenses/by/4.0/
    rights_holder: AAPM
    attribution: "Adapted from AAPM TG-263 ..."
    source_url: https://example.org/tg263
    source_version: "2018"
    constraints: "Redistribution requires ..."
```

- `Provenance/LICENSES.md` in the package lists these for every vocabulary, with "not recorded" for any that is blank, and `manifest.json` carries them under `vocabularies`.
- `source_url` is written to the vocabulary's `vocabulary_reference`, and `source_version` to `vocabulary_version` (the build date if blank), in a sheet build.
- A build prints `warning: no licence recorded` for a vocabulary with no `license`, and lists those in `license_not_recorded` in the manifest. It is not an error.

### Defining custom concept classes and domains
A sheet may use a domain or concept class that the core vocabulary doesn't have. Declare it in `project.yml` and the build creates it, so `import-legacy` isn't needed:

```yaml
concept_classes:
  - {id: Anatomic Group, name: Anatomic Group}
  - {id: Major Category, name: TG263 major category}
domains:
  - {id: Environment Feature, name: Environment Feature}
```

Or point at a tab of the workbook, as `relationships` does:

```yaml
concept_classes: "https://docs.google.com/spreadsheets/d/<id>/export?format=csv&gid=<tab>"
```

The tab needs a `concept_class_id` column (`class_id`, `concept_class`, `class` or `id` also work) and may have a `concept_class_name` column (or `class_name`, `name`); a blank or missing name uses the id. For domains the columns are `domain_id` (or `domain`, `id`) and `domain_name` (or `name`). Ids on the tab go through `rename:`, and the tab is saved with the other inputs as `Mappings/concept_classes.csv` or `Mappings/domains.csv`.

Each one gets a concept ID from the end of the project's block, plus a `Metadata` concept, the same way the vocabularies do. One that already exists in the core vocabulary or the project's delta is left alone, so builds can be repeated; a changed `name` does not update an existing one. IDs are limited to the core column lengths (see below), and the sheet's values must match them exactly (after any `rename`).

### Renaming long names
Domain and class IDs are limited by the core table column lengths (20 characters in the standard OMOP schema). A build or import with a longer value stops and lists it. Fix it in the sheet, or map it in `project.yml`:

```yaml
rename:
  domain:
    Environmental Feature: Environment Feature
  class:
    Geometry Relationship: Geometry Relation
```

Names must match exactly. The replacement is applied to the sheet's domain and class columns, and to the legacy CSVs when they are loaded; the sheet itself is not changed. Renaming does not create a domain or class: it must already exist in the core or the project's delta tables, or be declared under `concept_classes` or `domains`.

### Custom relationships
To use relationships that the core vocabulary lacks, add a tab with these columns and set its CSV export URL as `relationships`:

```
relationship_id,relationship_name,is_hierarchical,defines_ancestry,reverse_relationship_id
```

The build creates each relationship that doesn't exist yet, with a concept ID from the project's block. If the reverse has no row of its own, it is created with the ID as its name and the same flags. Editing the definition of an existing relationship has no effect. Ancestors are derived only from `Is a`, whatever `defines_ancestry` says.

## How a build works (`sql/build.sql`)
- Each sheet row is keyed by `(source_vocabulary_id, upper(source_code))`; an existing concept is matched by the sheet's `source_concept_id` first, then by code. Codes over 50 characters are shortened to 39 characters plus a hash suffix.
- New non-standard concepts get IDs counting up from the bottom of the block and new standard concepts count down from the top. Non-standard IDs continue from the highest one below `id_split`, standard IDs continue from the lowest one at or above it, and both skip IDs that existing rows use or point at. An empty block starts standard IDs 101 below the end. A build is refused when fewer than 100 IDs remain between the two counts.
- Relationships come from the sheet's `relationship_id`; if blank, they fall back to the `predicate_id` (exact/close → `Maps to`, broad → `Is a`, narrow → `Subsumes`, related → a domain-specific relationship: Procedure, Condition, Measurement, Observation, Device or Visit).
- A concept is non-standard when any of its rows is a `Maps to`/`Maps to value`, otherwise standard (with self `Maps to`/`Mapped from`). The flag is set when the concept is created and not changed afterwards, except that a deprecated concept loses it and a concept that returns gets it again from its mappings.
- A vocabulary, domain or concept class row with an ID in the project's block but no concept gets a `Metadata` concept. Metadata concepts follow the OMOP convention: non-standard, code `OMOP generated`, and relationship concepts in vocabulary `Relationship`. A sheet build brings existing ones to it; check 23 reports any that differ.
- The build stops if the sheet uses a domain or concept class that exists neither in the core vocabulary nor in the project's delta tables. A project with a `legacy_dir` but no concepts in the database is refused a sheet build until `import-legacy` has run, because the sheets carry no IDs and every concept would be numbered afresh.
- Re-running is idempotent. Concepts and relationships that disappear from the sheet are deprecated, never deleted; a build that would deprecate more than 10% aborts.
- Ancestors are the closure of custom `Is a` edges through the core `concept_ancestor`. An `Is a` from a concept to itself is left out of the closure; check 24 still reports it.
- The validation suite runs inside the build transaction. An error-level failure rolls the build back; a dry run reports it and finishes.
- `source_to_concept_map`, synonyms (split on `||`) and `mapping_metadata` are derived from the same rows. A mapping's metadata (author, reviewer, confidence, predicate, justification, tool) is added the first time it is seen and corrected on later builds; a value the sheet leaves blank does not erase one already published. The predicate keeps the spelling the sheet used.

`sql/checks/` holds the validation suite; each file states its severity on the first line. Each build also writes `review/validation.svg`, one row per check coloured pass, fail or warning, with the rows found, the change since the previous run in the same folder and the seconds taken, and `review/validation.md`, which adds the reasons an apply would be refused and a table of the checks that need attention; `review/validation_summary.md` draws the same picture in text (coloured symbols and block-character bars), and the dry-run workflow adds it to the run's Summary page. Checks read only the current project's delta rows (through `project_id`) and its effective views. `validation.csv` lists, for each check, `rule_id`, `severity`, `scope`, `status` (pass, warn or fail), `affected_rows` and the `evidence_file`. Checks 24 to 28 cover cycles of any length in the `Is a`/`Subsumes` and `Maps to` graphs, the structure and domains of `Maps to value`, and incompatible `Maps to` target domains. Check 29 recomputes the ancestor closure from the project's valid `Is a` relationships and the published core `concept_ancestor` distances (as the build does), and compares it with the generated rows; check 30 warns about `Is a` across domains and about relationships that define ancestry but get no ancestor rows (the Builder builds ancestors from `Is a` only). Check 31 warns about valid relationships that link a core concept that is deprecated or upgraded in the loaded vocabulary (mappings and replacements are covered by 08 and 17). Metadata concepts are exempt from the code-uniqueness check (03), since they share `OMOP generated`. Mapping metadata is checked for duplicates (15, error) and for rows with no source concept (15, warning). Rows the sheet marks as `noMatch` show as `reviewed: no match` in `input_rows.csv`, apart from unmapped concepts that were never reviewed (check 10). Before the ancestors are built, a cycle among the project's own `Is a` edges stops the build.
