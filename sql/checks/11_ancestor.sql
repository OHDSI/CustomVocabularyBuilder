-- error: malformed ancestor rows (bad references or separations), a valid 'Is a' edge with no ancestor row, or an ancestor row lacking an ancestor of its parent
SELECT 'bad row' AS issue, ancestor_concept_id AS a, descendant_concept_id AS d FROM @delta.concept_ancestor_delta x
WHERE project_id = @project AND (min_levels_of_separation IS NULL OR max_levels_of_separation IS NULL
  OR min_levels_of_separation < 0 OR min_levels_of_separation > max_levels_of_separation
  OR (ancestor_concept_id = descendant_concept_id AND (min_levels_of_separation <> 0 OR max_levels_of_separation <> 0))
  OR (ancestor_concept_id <> descendant_concept_id AND min_levels_of_separation <= 0)
  OR NOT EXISTS (SELECT 1 FROM @views.concept c WHERE c.concept_id = x.ancestor_concept_id)
  OR NOT EXISTS (SELECT 1 FROM @views.concept c WHERE c.concept_id = x.descendant_concept_id))
UNION ALL
SELECT 'missing for Is a', r.concept_id_2, r.concept_id_1 FROM @delta.concept_relationship_delta r
WHERE r.project_id = @project AND r.relationship_id = 'Is a' AND r.invalid_reason IS NULL
  AND NOT EXISTS (SELECT 1 FROM @delta.concept_ancestor_delta x WHERE x.project_id = @project AND x.ancestor_concept_id = r.concept_id_2
    AND x.descendant_concept_id = r.concept_id_1)
UNION ALL
-- transitivity: every ancestor of a parent must also be an ancestor of the child
SELECT 'missing transitive ancestor', pa.ancestor_concept_id, r.concept_id_1
FROM @delta.concept_relationship_delta r
JOIN @views.concept_ancestor pa ON pa.descendant_concept_id = r.concept_id_2 AND pa.ancestor_concept_id <> r.concept_id_2
WHERE r.project_id = @project AND r.relationship_id = 'Is a' AND r.invalid_reason IS NULL AND r.concept_id_1 <> r.concept_id_2
  AND NOT EXISTS (SELECT 1 FROM @views.concept_ancestor x WHERE x.ancestor_concept_id = pa.ancestor_concept_id AND x.descendant_concept_id = r.concept_id_1)
UNION ALL
-- an ancestor row one level apart needs a valid 'Is a' edge behind it
SELECT 'one-level ancestor without Is a', x.ancestor_concept_id, x.descendant_concept_id
FROM @delta.concept_ancestor_delta x
WHERE x.project_id = @project AND x.min_levels_of_separation = 1 AND x.max_levels_of_separation = 1
  AND NOT EXISTS (SELECT 1 FROM @views.concept_relationship r WHERE r.concept_id_1 = x.descendant_concept_id AND r.concept_id_2 = x.ancestor_concept_id
    AND r.relationship_id = 'Is a' AND r.invalid_reason IS NULL)
