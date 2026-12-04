-- error: directed cycle of any length (self-loop included) in the project's own 'Is a'/'Subsumes' hierarchy or 'Maps to' graph
-- Inverse hierarchy rows are normalised to child -> parent; hierarchy and mapping are separate graphs. The walk follows only the project's own
-- relationship rows: the core vocabulary is acyclic, and walking the effective views from every origin took 15+ minutes on GIS (38,000 hierarchy edges).
-- A cycle that leaves the project and re-enters through core needs a core concept to be given a project concept as a parent, which check 30 lists.
WITH RECURSIVE
edge AS (
  SELECT 'hierarchy' AS g, CASE WHEN relationship_id = 'Subsumes' THEN concept_id_2 ELSE concept_id_1 END AS src,
         CASE WHEN relationship_id = 'Subsumes' THEN concept_id_1 ELSE concept_id_2 END AS dst
  FROM @delta.concept_relationship_delta WHERE project_id = @project AND invalid_reason IS NULL AND relationship_id IN ('Is a', 'Subsumes')
  UNION SELECT 'mapping', concept_id_1, concept_id_2 FROM @delta.concept_relationship_delta
   WHERE project_id = @project AND invalid_reason IS NULL AND relationship_id = 'Maps to' AND concept_id_1 <> concept_id_2),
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
