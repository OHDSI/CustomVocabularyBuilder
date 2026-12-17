-- error: ancestor rows differ from the closure over the project's valid 'Is a' relationships and the published core concept_ancestor (missing pair, pair without a path, or wrong minimum or maximum separation)
WITH RECURSIVE edges AS (
  SELECT concept_id_1 AS child, concept_id_2 AS parent FROM @delta.concept_relationship_delta
  WHERE project_id = @project AND relationship_id = 'Is a' AND invalid_reason IS NULL AND concept_id_1 <> concept_id_2),
project_concepts AS (
  SELECT concept_id, invalid_reason, domain_id, standard_concept FROM @delta.concept_delta WHERE project_id = @project),
starts AS (
  SELECT concept_id FROM project_concepts WHERE invalid_reason IS NULL AND domain_id <> 'Metadata'
    AND (standard_concept = 'S' OR concept_id IN (SELECT child FROM edges))),
up (d, a, lvl) AS (
  SELECT concept_id, concept_id, 0 FROM starts
  UNION SELECT up.d, e.parent, up.lvl + 1 FROM up JOIN edges e ON e.child = up.a WHERE up.lvl < 30),
-- The published core closure can differ from the raw core Is a graph, including its stored path lengths.
core_entries AS (
  SELECT DISTINCT up.a FROM up WHERE NOT EXISTS (SELECT 1 FROM project_concepts c WHERE c.concept_id = up.a)),
core_paths AS MATERIALIZED (
  SELECT e.a AS entry_id, ca.ancestor_concept_id, ca.min_levels_of_separation, ca.max_levels_of_separation
  FROM core_entries e
  JOIN @core.concept_ancestor ca ON ca.descendant_concept_id = e.a AND ca.ancestor_concept_id <> e.a),
paths (d, a, mn, mx) AS (
  SELECT d, a, lvl, lvl FROM up
  UNION ALL
  SELECT up.d, ca.ancestor_concept_id, up.lvl + ca.min_levels_of_separation, up.lvl + ca.max_levels_of_separation
  FROM up JOIN core_paths ca ON ca.entry_id = up.a),
expected AS (SELECT d, a, min(mn) AS mn, max(mx) AS mx FROM paths GROUP BY d, a),
actual AS (SELECT descendant_concept_id AS d, ancestor_concept_id AS a, min_levels_of_separation AS mn, max_levels_of_separation AS mx
  FROM @delta.concept_ancestor_delta WHERE project_id = @project AND descendant_concept_id IN (SELECT concept_id FROM starts))
SELECT CASE WHEN a.d IS NULL THEN 'missing ancestor row' WHEN e.d IS NULL THEN 'ancestor row without a path' ELSE 'wrong separation' END AS issue,
  coalesce(e.a, a.a) AS ancestor_concept_id, coalesce(e.d, a.d) AS descendant_concept_id, e.mn AS expected_min, e.mx AS expected_max, a.mn AS actual_min, a.mx AS actual_max
FROM expected e FULL JOIN actual a ON a.d = e.d AND a.a = e.a
WHERE a.d IS NULL OR e.d IS NULL OR a.mn <> e.mn OR a.mx <> e.mx
