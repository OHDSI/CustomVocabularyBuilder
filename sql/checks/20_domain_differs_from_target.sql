-- warning: non-standard concept with a single non-self 'Maps to' whose domain differs from its target's domain
SELECT c.concept_id, c.concept_code, c.domain_id, t.concept_id AS target_id, t.domain_id AS target_domain
FROM @delta.concept_delta c
JOIN @delta.concept_relationship_delta r ON r.concept_id_1 = c.concept_id AND r.relationship_id = 'Maps to'
  AND r.invalid_reason IS NULL AND r.concept_id_1 <> r.concept_id_2
JOIN @views.concept t ON t.concept_id = r.concept_id_2
WHERE c.project_id = @project AND c.invalid_reason IS NULL AND c.standard_concept IS NULL AND c.domain_id <> 'Metadata'
  AND t.domain_id <> c.domain_id
  AND NOT EXISTS (SELECT 1 FROM @delta.concept_relationship_delta o WHERE o.concept_id_1 = c.concept_id
    AND o.relationship_id IN ('Maps to', 'Maps to value') AND o.invalid_reason IS NULL AND o.concept_id_2 <> r.concept_id_2 AND o.concept_id_1 <> o.concept_id_2)
