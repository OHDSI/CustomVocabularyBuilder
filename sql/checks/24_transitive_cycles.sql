-- error: directed cycle of any length (self-loop included) in the project's own 'Is a'/'Subsumes' hierarchy or 'Maps to' graph
-- Inverse hierarchy rows are normalised to child -> parent; hierarchy and mapping are separate graphs. The walk follows only the project's own
-- relationship rows, plus one 'jump' edge for every path through core: a project concept X with a core parent A, and a core concept B (A itself or one of
-- A's ancestors) that the project gave a project parent P, gives X -> P. Walking the effective views from every origin took 15+ minutes on GIS.
WITH RECURSIVE
edge0 AS (
  SELECT 'hierarchy' AS g, CASE WHEN relationship_id = 'Subsumes' THEN concept_id_2 ELSE concept_id_1 END AS src,
         CASE WHEN relationship_id = 'Subsumes' THEN concept_id_1 ELSE concept_id_2 END AS dst
  FROM @delta.concept_relationship_delta WHERE project_id = @project AND invalid_reason IS NULL AND relationship_id IN ('Is a', 'Subsumes')
  UNION SELECT 'mapping', concept_id_1, concept_id_2 FROM @delta.concept_relationship_delta
   WHERE project_id = @project AND invalid_reason IS NULL AND relationship_id = 'Maps to' AND concept_id_1 <> concept_id_2),
-- paths through core: X -> A (core) ... B (core ancestor of A, or A) -> P (project parent of B)
jump AS (
  SELECT DISTINCT x.src, p.dst, 'hierarchy' AS g
  FROM edge0 p
  JOIN @core.concept_ancestor ca ON ca.ancestor_concept_id = p.src
  JOIN edge0 x ON x.g = 'hierarchy' AND x.dst = ca.descendant_concept_id
  WHERE p.g = 'hierarchy' AND NOT EXISTS (SELECT 1 FROM @delta.concept_delta d WHERE d.project_id = @project AND d.concept_id = p.src)),
edge AS (SELECT g, src, dst FROM edge0 UNION SELECT g, src, dst FROM jump),
-- only nodes that have both an incoming and an outgoing edge can lie on a cycle
cand AS (SELECT g, src AS n FROM edge INTERSECT SELECT g, dst FROM edge),
e2 AS (SELECT e.* FROM edge e JOIN cand a ON a.g = e.g AND a.n = e.src JOIN cand b ON b.g = e.g AND b.n = e.dst),
reach(g, origin, node) AS (
  SELECT g, src, dst FROM e2
  UNION
  SELECT r.g, r.origin, e.dst FROM reach r JOIN e2 e ON e.g = r.g AND e.src = r.node WHERE r.origin <> r.node)
SELECT DISTINCT g AS graph_type, origin AS concept_id,
  CASE WHEN EXISTS (SELECT 1 FROM e2 x WHERE x.g = reach.g AND x.src = reach.origin AND x.dst = reach.origin) THEN 'self-loop' ELSE 'directed cycle' END AS issue
FROM reach WHERE origin = node
