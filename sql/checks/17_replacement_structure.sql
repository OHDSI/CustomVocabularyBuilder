-- error: several valid replacements of one kind for a concept, or a replacement pointing at a missing or invalid (D or U) concept
WITH rep AS (
  SELECT r.concept_id_1, r.concept_id_2, r.relationship_id FROM @delta.concept_relationship_delta r
  WHERE r.project_id = @project AND r.invalid_reason IS NULL
    AND r.relationship_id IN ('Concept replaced by', 'Concept same_as to', 'Concept alt_to to', 'Concept was_a to'))
SELECT 'several replacements' AS issue, concept_id_1 AS concept_id, count(*)::text AS detail
FROM rep GROUP BY concept_id_1, relationship_id HAVING count(*) > 1
UNION ALL
SELECT CASE WHEN t.concept_id IS NULL THEN 'replacement does not exist' ELSE 'replacement is invalid' END, r.concept_id_1, r.concept_id_2::text
FROM rep r LEFT JOIN @views.concept t ON t.concept_id = r.concept_id_2 WHERE t.concept_id IS NULL OR t.invalid_reason IS NOT NULL
