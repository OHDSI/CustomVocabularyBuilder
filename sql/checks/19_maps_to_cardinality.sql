-- warning: concept with several valid 'Maps to' targets, or mapped to both a concept and one of its ancestors
WITH m AS (
  SELECT r.concept_id_1 AS c, r.concept_id_2 AS t FROM @delta.concept_relationship_delta r
  WHERE r.project_id = @project AND r.relationship_id = 'Maps to' AND r.invalid_reason IS NULL AND r.concept_id_1 <> r.concept_id_2)
SELECT 'several targets' AS issue, c AS concept_id, count(*)::text AS detail FROM m GROUP BY c HAVING count(*) > 1
UNION ALL
SELECT 'target and its ancestor', a.c, a.t || ' is an ancestor of ' || d.t
FROM m a JOIN m d ON d.c = a.c AND d.t <> a.t
JOIN @views.concept_ancestor x ON x.ancestor_concept_id = a.t AND x.descendant_concept_id = d.t
