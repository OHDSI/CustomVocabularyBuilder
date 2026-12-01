-- error: relationship running both ways between the same two concepts, or a pair linked by a relationship and its reverse in the same direction
SELECT 'cycle' AS issue, r.concept_id_1, r.concept_id_2, r.relationship_id
FROM @delta.concept_relationship_delta r
JOIN @views.relationship x ON x.relationship_id = r.relationship_id AND x.reverse_relationship_id <> x.relationship_id
JOIN @delta.concept_relationship_delta b ON b.concept_id_1 = r.concept_id_2 AND b.concept_id_2 = r.concept_id_1
  AND b.relationship_id = r.relationship_id AND b.invalid_reason IS NULL
WHERE r.project_id = @project AND r.invalid_reason IS NULL AND r.concept_id_1 <> r.concept_id_2
UNION ALL
SELECT 'opposing relationships', r.concept_id_1, r.concept_id_2, r.relationship_id
FROM @delta.concept_relationship_delta r
JOIN @views.relationship x ON x.relationship_id = r.relationship_id AND x.reverse_relationship_id <> x.relationship_id
JOIN @delta.concept_relationship_delta o ON o.concept_id_1 = r.concept_id_1 AND o.concept_id_2 = r.concept_id_2
  AND o.relationship_id = x.reverse_relationship_id AND o.invalid_reason IS NULL
WHERE r.project_id = @project AND r.invalid_reason IS NULL AND r.concept_id_1 <> r.concept_id_2
