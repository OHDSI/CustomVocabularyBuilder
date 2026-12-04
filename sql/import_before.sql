DROP TABLE IF EXISTS pg_temp.old_syn, pg_temp.justification_issue, pg_temp.domain_resolution, pg_temp.old_meta, pg_temp.id_mismatch, pg_temp.summary, pg_temp.abort, pg_temp.old_concept, pg_temp.old_rel, pg_temp.old_rel_all, pg_temp.cn;
CREATE TEMP TABLE summary (step text, n bigint);
CREATE TEMP TABLE abort (reason text);
CREATE TEMP TABLE old_concept AS SELECT concept_id, concept_code, concept_name, domain_id, concept_class_id, invalid_reason, standard_concept
  FROM @delta.concept_delta WHERE project_id = @project;
CREATE TEMP TABLE old_rel AS SELECT concept_id_1, concept_id_2, relationship_id
  FROM @delta.concept_relationship_delta WHERE project_id = @project AND invalid_reason IS NULL;
CREATE TEMP TABLE old_rel_all AS SELECT concept_id_1, concept_id_2, relationship_id
  FROM @delta.concept_relationship_delta WHERE project_id = @project;
CREATE TEMP TABLE old_meta AS SELECT mapping_concept_code, confidence, predicate_id, mapping_justification, author_label,
  reviewer_label, mapping_tool, mapping_tool_version FROM @delta.mapping_metadata_delta WHERE project_id = @project;
CREATE TEMP TABLE id_mismatch (issue text, vocabulary_id text, code text, sheet_concept_id integer, published_concept_id integer, published_code text);
CREATE TEMP TABLE old_syn AS SELECT concept_id, concept_synonym_name, language_concept_id FROM @delta.concept_synonym_delta WHERE project_id = @project;
CREATE TEMP TABLE domain_resolution (vocabulary_id text, code text, concept_id integer, edoms text[], tdoms text[], policy text, inherited text, domain_id text, domain_source text);
CREATE TEMP TABLE justification_issue (src_file text, src_row integer, source_code text, mapping_justification text, issue text);
