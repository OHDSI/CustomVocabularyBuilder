# Mapping sheet fields

One row of a mapping sheet describes one assertion: a source term, and optionally how it maps to a target. Headers are matched ignoring case and surrounding spaces. `check-sheet` reports problems by sheet and row before a build (see the README).

"Blank allowed" says when an empty cell is accepted. A mapping row is a row that has a target (a `target_concept_id` of 1 or more, or a `target_concept_code`).

| Field | Type and accepted values | Required | Blank allowed | Aliases | Example |
|---|---|---|---|---|---|
| `source_code` | text, up to 50 characters (longer is shortened with a hash suffix); matched ignoring case | Yes | Never | `source_concept_code`, `subject_id` | `I50.9` |
| `source_description` | text, up to 255 characters (longer is truncated) | Yes | Never | `subject_label` | `Heart failure, unspecified` |
| `source_description_synonym` | text; several synonyms separated by `\|\|` | No | Always | | `CHF\|\|cardiac failure` |
| `source_vocabulary_id` | text, up to 20 characters | No | Yes: the project's first vocabulary is used | | `EXAMPLE` |
| `source_domain` | an existing OMOP [domain_id](https://athena.ohdsi.org), up to 20 characters | For a new concept, unless it can be inherited | Yes, if the concept inherits one from its `Maps to` targets, or already exists. If rows for one code give different values the build stops | `source_domain_id` | `Condition` |
| `source_concept_class_id` | an existing concept class, up to 20 characters | No | Yes: taken from the project's `classes` using `source_code_set`, else `Suppl Concept` | `source_concept_class` | `Clinical Finding` |
| `source_code_set` | text; key into `classes` in `project.yml` | No | Always | `source_system` | `icd10` |
| `source_concept_id` | whole number; `0` or blank for a new concept, otherwise the concept's published ID in the project's block | No | Yes | | `0` |
| `predicate_id` | `skos:exactMatch`, `closeMatch`, `broadMatch`, `narrowMatch`, `relatedMatch`, or `noMatch` (the `skos:` prefix is optional); the spelling you give is kept | For a mapping row without `relationship_id` | Yes, if `relationship_id` is given | | `skos:exactMatch` |
| `relationship_id` | an existing OMOP relationship, for example `Maps to`, `Maps to value`, `Is a` | For a mapping row without a usable `predicate_id` | Yes, if the predicate implies it (exact and close: `Maps to`; broad: `Is a`; narrow: `Subsumes`) | | `Maps to` |
| `target_concept_id` | whole number: the OMOP concept ID; `0` for no match | For a mapping row, unless `target_concept_code` is given | Yes for a no match or a source-only row | `object_id` | `316139` |
| `target_concept_code`, `target_vocabulary_id` | text: another concept defined in the same build (the vocabulary defaults to the source's) | No | Always | | `EX003` |
| `target_concept_name`, `target_domain_id` | text, for the reviewer; `target_domain_id` is compared with the target's actual domain by `check-sheet --db` | No | Always | `object_label` | `Heart failure` |
| `confidence` | number from 0 to 1 | No | Always | | `0.9` |
| `mapping_justification` | a [SEMAPV](https://mapping-commons.github.io/semantic-mapping-vocabulary/) identifier: `semapv:` followed by a name | **Yes for a mapping row** | **Not for a mapping row.** A blank or invalid value is an error with the sheet and row, and the build stops. Nothing is filled in by default, so the value records what was actually done | | `semapv:ManualMappingCuration` |
| `author_name` (`author_label`), `reviewer_name` (`reviewer_label`) | text | No | Always. A blank cell never erases a published value | | `A. Curator` |
| `author_orcid`, `author_affiliation`, `author_comment`, `reviewer_orcid`, `reviewer_affiliation`, `reviewer_comment` | text | No | Always | | `0000-0002-1825-0097` |
| `mapping_tool`, `mapping_tool_version` | text | No | Always | | `Usagi`, `1.4.3` |
| `mapping_date` | date, `YYYY-MM-DD` | No | Always | | `2026-12-01` |

Where each field ends up (`mapping_metadata`, `Mappings/`, `Provenance/`) is in the [OMOP metadata crosswalk](omop-metadata-crosswalk.md).

## Prepared deltas (no sheet)

A project with no `sheet` loads the CSV delta tables in its `legacy_dir`. Those files carry whatever provenance their authors supplied in `mapping_metadata` and nothing more: `Provenance/input_rows.csv` has no rows for them, because there is no sheet row to trace. Say in the project's pull request where the original mappings are kept.
