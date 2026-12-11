-- warning: valid relationship linking a core concept that is deprecated or upgraded in the loaded vocabulary (re-point it to the replacement, or retire the row); mappings are checked by 08 and replacements by 17
SELECT r.concept_id_1, r.concept_id_2, r.relationship_id, c.concept_id AS invalid_concept_id, c.concept_name, c.vocabulary_id, c.invalid_reason
FROM @delta.concept_relationship_delta r
JOIN @core.concept c ON c.concept_id IN (r.concept_id_1, r.concept_id_2) AND c.invalid_reason IS NOT NULL
WHERE r.project_id = @project AND r.invalid_reason IS NULL
  AND r.relationship_id NOT IN ('Maps to', 'Mapped from', 'Maps to value', 'Value mapped from',
    'Concept replaced by', 'Concept replaces', 'Concept same_as to', 'Concept same_as from', 'Concept alt_to to', 'Concept alt_to from',
    'Concept was_a to', 'Concept was_a from', 'Concept poss_eq to', 'Concept poss_eq from')
