DROP TABLE IF EXISTS pg_temp.summary, pg_temp.abort, pg_temp.old_concept, pg_temp.old_rel, pg_temp.old_rel_all, pg_temp.cn;
CREATE TEMP TABLE summary (step text, n bigint);
CREATE TEMP TABLE abort (reason text);
CREATE TEMP TABLE old_concept AS SELECT concept_id, concept_code, concept_name, domain_id, concept_class_id, invalid_reason
  FROM @delta.concept_delta WHERE project_id = @project;
CREATE TEMP TABLE old_rel AS SELECT concept_id_1, concept_id_2, relationship_id
  FROM @delta.concept_relationship_delta WHERE project_id = @project AND invalid_reason IS NULL;
CREATE TEMP TABLE old_rel_all AS SELECT concept_id_1, concept_id_2, relationship_id
  FROM @delta.concept_relationship_delta WHERE project_id = @project;
