-- concepts_changed.csv compares old_concept with cn
CREATE TEMP TABLE cn AS SELECT concept_id, concept_name AS name, domain_id, concept_class_id AS class_id
  FROM @delta.concept_delta WHERE project_id = @project AND invalid_reason IS NULL;

-- published ids are deprecated, never deleted
INSERT INTO abort
SELECT 'import would delete ' || count(*) || ' existing concepts; keep them in the files with an invalid_reason'
FROM old_concept o WHERE NOT EXISTS (SELECT 1 FROM @delta.concept_delta d WHERE d.project_id = @project AND d.concept_id = o.concept_id)
HAVING count(*) > 0;
INSERT INTO abort
SELECT 'import would delete ' || count(*) || ' existing relationships; keep them in the files with an invalid_reason'
FROM old_rel_all o WHERE NOT EXISTS (SELECT 1 FROM @delta.concept_relationship_delta r WHERE r.project_id = @project
  AND r.concept_id_1 = o.concept_id_1 AND r.concept_id_2 = o.concept_id_2 AND r.relationship_id = o.relationship_id)
HAVING count(*) > 0;
