-- error: 'Maps to' or 'Maps to value' whose source or target is ineligible (target missing, invalid or not Standard; Classification source; Standard source mapping elsewhere)
-- Scope: the project's relationship rows, read against the effective concepts. A deprecated source may keep a valid mapping.
SELECT r.concept_id_1, r.concept_id_2, r.relationship_id,
  s.standard_concept AS source_standard, t.domain_id AS target_domain, t.standard_concept AS target_standard, t.invalid_reason AS target_invalid_reason,
  CASE WHEN s.concept_id IS NULL THEN 'Source concept does not exist'
       WHEN t.concept_id IS NULL THEN 'Target concept does not exist'
       WHEN t.invalid_reason IS NOT NULL THEN 'Target concept is invalid'
       WHEN t.standard_concept IS DISTINCT FROM 'S' THEN 'Target concept is not Standard'
       WHEN s.standard_concept = 'C' THEN 'Classification concept has a mapping relationship'
       WHEN s.standard_concept = 'S' AND r.relationship_id = 'Maps to value' THEN 'Standard concept has a Maps to value relationship'
       WHEN s.standard_concept = 'S' THEN 'Standard concept maps to another concept' END AS validation_message
FROM @delta.concept_relationship_delta r
LEFT JOIN @views.concept s ON s.concept_id = r.concept_id_1
LEFT JOIN @views.concept t ON t.concept_id = r.concept_id_2
WHERE r.project_id = @project AND r.invalid_reason IS NULL AND r.relationship_id IN ('Maps to', 'Maps to value')
  AND (s.concept_id IS NULL OR t.concept_id IS NULL OR t.standard_concept IS DISTINCT FROM 'S' OR t.invalid_reason IS NOT NULL
    OR s.standard_concept = 'C'
    OR (s.standard_concept = 'S' AND (r.concept_id_1 <> r.concept_id_2 OR r.relationship_id = 'Maps to value')))
