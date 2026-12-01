-- warning: valid Standard concept with no ancestor and no descendant in the hierarchy
SELECT c.concept_id, c.concept_code, c.concept_name, c.domain_id, c.concept_class_id
FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.standard_concept = 'S' AND c.invalid_reason IS NULL AND c.domain_id <> 'Metadata'
  AND NOT EXISTS (SELECT 1 FROM @views.concept_ancestor a WHERE a.descendant_concept_id = c.concept_id AND a.ancestor_concept_id <> c.concept_id)
  AND NOT EXISTS (SELECT 1 FROM @views.concept_ancestor a WHERE a.ancestor_concept_id = c.concept_id AND a.descendant_concept_id <> c.concept_id)
