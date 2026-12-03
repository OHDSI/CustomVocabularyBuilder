-- error: ancestor rows of the project's Standard concepts differ from the closure recomputed from valid 'Is a' relationships (missing pair, pair without a path, or wrong minimum or maximum separation)
WITH RECURSIVE edges AS (
  SELECT concept_id_1 AS child, concept_id_2 AS parent FROM @views.concept_relationship
  WHERE relationship_id = 'Is a' AND invalid_reason IS NULL AND concept_id_1 <> concept_id_2),
starts AS (
  SELECT concept_id FROM @delta.concept_delta WHERE project_id = @project AND invalid_reason IS NULL AND domain_id <> 'Metadata'
    AND (standard_concept = 'S' OR concept_id IN (SELECT concept_id_1 FROM @delta.concept_relationship_delta r
      WHERE r.project_id = @project AND r.relationship_id = 'Is a' AND r.invalid_reason IS NULL))),
up (d, a, lvl) AS (
  SELECT concept_id, concept_id, 0 FROM starts
  UNION SELECT up.d, e.parent, up.lvl + 1 FROM up JOIN edges e ON e.child = up.a WHERE up.lvl < 30),
expected AS (SELECT d, a, min(lvl) AS mn, max(lvl) AS mx FROM up GROUP BY d, a),
actual AS (SELECT descendant_concept_id AS d, ancestor_concept_id AS a, min_levels_of_separation AS mn, max_levels_of_separation AS mx
  FROM @delta.concept_ancestor_delta WHERE project_id = @project AND descendant_concept_id IN (SELECT concept_id FROM starts))
SELECT CASE WHEN a.d IS NULL THEN 'missing ancestor row' WHEN e.d IS NULL THEN 'ancestor row without a path' ELSE 'wrong separation' END AS issue,
  coalesce(e.a, a.a) AS ancestor_concept_id, coalesce(e.d, a.d) AS descendant_concept_id, e.mn AS expected_min, e.mx AS expected_max, a.mn AS actual_min, a.mx AS actual_max
FROM expected e FULL JOIN actual a ON a.d = e.d AND a.a = e.a
WHERE a.d IS NULL OR e.d IS NULL OR a.mn <> e.mn OR a.mx <> e.mx
