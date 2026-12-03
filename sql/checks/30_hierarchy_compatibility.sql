-- warning: 'Is a' between different domains, or a valid relationship that defines ancestry other than Is a / Subsumes (the Builder builds ancestors from Is a only)
SELECT 'Is a across domains' AS issue, r.concept_id_1, r.concept_id_2, c1.domain_id || ' -> ' || c2.domain_id AS detail
FROM @delta.concept_relationship_delta r
JOIN @views.concept c1 ON c1.concept_id = r.concept_id_1 JOIN @views.concept c2 ON c2.concept_id = r.concept_id_2
WHERE r.project_id = @project AND r.relationship_id = 'Is a' AND r.invalid_reason IS NULL AND c1.domain_id <> c2.domain_id
  AND c1.domain_id <> 'Metadata' AND c2.domain_id <> 'Metadata'
UNION ALL
SELECT 'relationship defines ancestry but builds no ancestors', r.concept_id_1, r.concept_id_2, r.relationship_id
FROM @delta.concept_relationship_delta r JOIN @views.relationship x ON x.relationship_id = r.relationship_id
WHERE r.project_id = @project AND r.invalid_reason IS NULL AND x.defines_ancestry = '1' AND r.relationship_id NOT IN ('Is a', 'Subsumes')
