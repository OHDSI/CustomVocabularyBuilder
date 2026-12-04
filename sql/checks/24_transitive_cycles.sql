-- error: directed cycle of any length (self-loop included) in the effective 'Is a'/'Subsumes' hierarchy or 'Maps to' graph, through a relationship this project adds
-- Inverse hierarchy rows are normalised to child -> parent; hierarchy and mapping are separate graphs. Only cycles involving a project edge are reported.
WITH RECURSIVE
seeds AS (
  SELECT 'hierarchy' AS g, CASE WHEN relationship_id = 'Subsumes' THEN concept_id_2 ELSE concept_id_1 END AS src,
         CASE WHEN relationship_id = 'Subsumes' THEN concept_id_1 ELSE concept_id_2 END AS dst
  FROM @delta.concept_relationship_delta WHERE project_id = @project AND invalid_reason IS NULL AND relationship_id IN ('Is a', 'Subsumes')
  UNION SELECT 'mapping', concept_id_1, concept_id_2 FROM @delta.concept_relationship_delta
   WHERE project_id = @project AND invalid_reason IS NULL AND relationship_id = 'Maps to' AND concept_id_1 <> concept_id_2),
reach(g, origin, node) AS (
  SELECT g, src, dst FROM seeds
  UNION
  SELECT r.g, r.origin, e.dst FROM reach r CROSS JOIN LATERAL (
    SELECT x.concept_id_2 AS dst FROM @views.concept_relationship x
      WHERE r.g = 'hierarchy' AND x.concept_id_1 = r.node AND x.relationship_id = 'Is a' AND x.invalid_reason IS NULL
    UNION ALL
    SELECT x.concept_id_1 FROM @views.concept_relationship x
      WHERE r.g = 'hierarchy' AND x.concept_id_2 = r.node AND x.relationship_id = 'Subsumes' AND x.invalid_reason IS NULL
    UNION ALL
    SELECT x.concept_id_2 FROM @views.concept_relationship x
      WHERE r.g = 'mapping' AND x.concept_id_1 = r.node AND x.relationship_id = 'Maps to' AND x.invalid_reason IS NULL AND x.concept_id_2 <> x.concept_id_1
  ) e WHERE r.origin <> r.node)
SELECT DISTINCT g AS graph_type, origin AS concept_id, 'directed cycle' AS issue FROM reach WHERE origin = node
