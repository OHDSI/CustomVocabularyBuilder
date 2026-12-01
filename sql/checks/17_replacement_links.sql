-- warning: replacement relationships used inconsistently: several valid replacements, a replacement pointing at a deprecated concept, a replacement without a valid 'Maps to', or a replaced concept that is still valid
WITH rep AS (
  SELECT r.concept_id_1, r.concept_id_2, r.relationship_id FROM @delta.concept_relationship_delta r
  WHERE r.project_id = @project AND r.invalid_reason IS NULL
    AND r.relationship_id IN ('Concept replaced by', 'Concept same_as to', 'Concept alt_to to', 'Concept was_a to'))
SELECT 'several replacements' AS issue, concept_id_1 AS concept_id, count(*)::text AS detail
FROM rep GROUP BY concept_id_1, relationship_id HAVING count(*) > 1
UNION ALL
SELECT 'replacement is deprecated', r.concept_id_1, r.concept_id_2::text
FROM rep r JOIN @views.concept t ON t.concept_id = r.concept_id_2 WHERE t.invalid_reason = 'D'
UNION ALL
SELECT 'replacement without Maps to', r.concept_id_1, r.concept_id_2::text
FROM rep r WHERE r.relationship_id = 'Concept replaced by'
  AND NOT EXISTS (SELECT 1 FROM @delta.concept_relationship_delta m WHERE m.concept_id_1 = r.concept_id_1
    AND m.relationship_id = 'Maps to' AND m.concept_id_2 = r.concept_id_2 AND m.invalid_reason IS NULL)
UNION ALL
SELECT 'replaced concept is still valid', c.concept_id, c.concept_code
FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.invalid_reason IS NULL
  AND EXISTS (SELECT 1 FROM rep r WHERE r.concept_id_1 = c.concept_id AND r.relationship_id = 'Concept replaced by')
