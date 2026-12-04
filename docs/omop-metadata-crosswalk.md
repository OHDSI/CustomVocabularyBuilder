# Crosswalk to the OMOP 5.5 metadata tables

OMOP CDM 5.5 adds two vocabulary metadata tables. This page says where each field of a mapping row goes. Column lists for the OMOP tables are taken from the [v5.5 release notes](https://newreleases.io/project/github/OHDSI/CommonDataModel/release/v5.5.0); **confirm them against the official specification before the Browser depends on them**.

- `CONCEPT_RELATIONSHIP_METADATA` is keyed to one relationship by `concept_id_1`, `concept_id_2` and `relationship_id`, and describes how that relationship was made (`relationship_predicate_id` and, as the OMOP specification allows, further fields such as confidence, resource or tool, approach, curation status, mapper and reviewer).
- `CONCEPT_METADATA` describes a concept itself (`concept_category`, `reuse_status`).

The standard tables have no columns for ORCIDs, affiliations, tool version or the original SEMAPV justification. Those stay in the approved provenance output.

| Sheet field | `mapping_metadata` today (Browser) | OMOP 5.5 table and field | Kept in |
|---|---|---|---|
| `source_code`, `source_vocabulary_id`, relationship, target | `mapping_concept_code` (source code, vocabulary, target code, target vocabulary joined) | `CONCEPT_RELATIONSHIP_METADATA`: `concept_id_1`, `concept_id_2`, `relationship_id` | `Provenance/input_rows.csv` |
| `predicate_id` | `predicate_id` (the spelling the sheet used) | `CONCEPT_RELATIONSHIP_METADATA.relationship_predicate_id` | `Mappings/` |
| `confidence` | `confidence` | confidence, where the table supports it | `Mappings/` |
| `author_name`, `reviewer_name` | `author_label`, `reviewer_label` | mapper and reviewer identifiers, where the table supports them | `Mappings/`, `Provenance/` |
| `mapping_tool` | `mapping_tool` | mapping resource or tool | `Mappings/` |
| `mapping_justification` | `mapping_justification` | none | `Mappings/`, `Provenance/` |
| `author_orcid`, `*_affiliation`, `*_comment`, `mapping_tool_version`, `mapping_date` | `mapping_tool_version` only | none | `Mappings/` |
| concept category, reuse status | not produced | `CONCEPT_METADATA` | not produced yet |

Open questions, for the curators: which of the optional `CONCEPT_RELATIONSHIP_METADATA` fields the Browser reads, whether `CONCEPT_METADATA` should be filled, and the accepted values for approach and curation status.
