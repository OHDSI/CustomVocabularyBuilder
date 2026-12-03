-- warning: a replaced concept that is still valid, or one with a replacement but no valid 'Maps to' of its own or through the replacement
WITH rep AS (
  SELECT r.concept_id_1, r.concept_id_2, r.relationship_id FROM @delta.concept_relationship_delta r
  WHERE r.project_id = @project AND r.invalid_reason IS NULL AND r.relationship_id = 'Concept replaced by')
SELECT 'replaced concept is still valid' AS issue, c.concept_id, c.concept_code AS detail
FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.invalid_reason IS NULL AND EXISTS (SELECT 1 FROM rep r WHERE r.concept_id_1 = c.concept_id)
UNION ALL
SELECT 'replacement without any Maps to', r.concept_id_1, r.concept_id_2::text
FROM rep r
WHERE NOT EXISTS (SELECT 1 FROM @views.concept_relationship m WHERE m.concept_id_1 IN (r.concept_id_1, r.concept_id_2)
    AND m.relationship_id = 'Maps to' AND m.invalid_reason IS NULL)
