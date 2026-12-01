-- warning: 'Concept replaced by' used inconsistently: several valid replacements, a replacement without a valid 'Maps to', or a replaced concept that is still valid
SELECT 'several replacements' AS issue, r.concept_id_1 AS concept_id, count(*)::text AS detail
FROM @delta.concept_relationship_delta r
WHERE r.project_id = @project AND r.relationship_id = 'Concept replaced by' AND r.invalid_reason IS NULL
GROUP BY r.concept_id_1 HAVING count(*) > 1
UNION ALL
SELECT 'replacement without Maps to', r.concept_id_1, r.concept_id_2::text
FROM @delta.concept_relationship_delta r
WHERE r.project_id = @project AND r.relationship_id = 'Concept replaced by' AND r.invalid_reason IS NULL
  AND NOT EXISTS (SELECT 1 FROM @delta.concept_relationship_delta m WHERE m.concept_id_1 = r.concept_id_1
    AND m.relationship_id = 'Maps to' AND m.concept_id_2 = r.concept_id_2 AND m.invalid_reason IS NULL)
UNION ALL
SELECT 'replaced concept is still valid', c.concept_id, c.concept_code
FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.invalid_reason IS NULL
  AND EXISTS (SELECT 1 FROM @delta.concept_relationship_delta r WHERE r.concept_id_1 = c.concept_id
    AND r.relationship_id = 'Concept replaced by' AND r.invalid_reason IS NULL)
