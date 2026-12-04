# Adding a vocabulary

This walks through registering a vocabulary, checking it with a dry run and publishing its first release. Files for a starter project are in [`docs/starter/`](starter/).

## 1. Reserve a block of concept IDs
Pick an unused block from the two-billion ID space (below 2,147,483,647) and add a row to the table in the README. A block is `[id_start, id_end)`; 100,000 IDs is plenty for most vocabularies. Blocks must not overlap, and a validation check refuses a project whose block overlaps another.

## 2. Create the project
Copy `docs/starter/project.yml` to `projects/<id>/project.yml` (the id is lower case letters, digits and underscores) and set `project_id`, the ID block and the `vocabulary` (its id is at most 20 characters). The settings are described in the README under *Project settings*.

## 3. Prepare the mapping sheet
Start from `docs/starter/mapping.csv`, in a Google Sheet or any CSV editor. Each row is one assertion about a source term:

- `source_code` and `source_description` are required. Leave `source_concept_id` as `0` (or blank) for a new concept.
- Every row with a target needs a `mapping_justification`: a SEMAPV identifier such as `semapv:ManualMappingCuration`. Nothing is filled in for you, and a blank or invalid value stops the build. All fields are described in [mapping-fields.md](mapping-fields.md).
- `predicate_id` says how the term relates to its target: `skos:exactMatch` or `closeMatch` become `Maps to`, `broadMatch` becomes `Is a`, `narrowMatch` becomes `Subsumes`, `relatedMatch` becomes a domain-specific relationship, and `skos:noMatch` with target `0` defines a concept with no target. You can instead give `relationship_id` directly.
- `source_domain` is the concept's domain. If you leave it blank, a term with exactly one `Maps to` takes its target's domain.
- Share the sheet with "Anyone with the link can view" and add its CSV export URL as `sheet` in `project.yml`. Use one URL per tab.

Run `bin/cvb check-sheet <id> --file mapping.csv` to get a list of problems by sheet and row before anything is built.

## 4. Open a pull request
Add the project folder and the README row in a pull request. Reviewers can then see the block and the sheet link.

## 5. Run a dry run
In **Actions > Build vocabulary > Run workflow**, type the project id and leave *apply* unchecked. After the run, download:

- `sheet-check-<id>`: problems in the sheet, by sheet and row.
- `review-<id>`: new, changed and deprecated concepts, added and removed relationships, changed mapping metadata, changed synonyms, ID continuity, the result of each validation check, and `input_rows.csv`, which says what became of every input row.
- `package-<id>`: the candidate vocabulary (`Mappings/`, `Ontology/`, `Provenance/`, `manifest.json`).

Nothing is written to the database. Fix the sheet and run again until `would_abort.txt` is empty.

You can do the same locally against a database: `bin/cvb init`, then `bin/cvb build <id> --file mapping.csv --dry-run`.

## 6. Apply and publish
Run the workflow again with *apply* checked. After a reviewer approves the `apply` environment, it builds, validates before committing, and publishes a GitHub release containing `Mappings/`, `Ontology/` and `manifest.json`.

## A vocabulary that already has published IDs
- **With a mapping sheet:** put each concept's existing ID in `source_concept_id`. The build matches by ID first, then by code, and never reuses an ID. The `id_continuity.csv` review file lists any code whose sheet ID differs from the published one.
- **Without a sheet:** put the existing delta tables (`concept_delta.csv` and the others, as published) in a folder, set `legacy_dir` in `project.yml`, and build without a `sheet`. Those files are then the source of truth. `bin/cvb import-legacy <id>` loads them once without review.
