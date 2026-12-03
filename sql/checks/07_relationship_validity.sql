-- error: invalid dates or validity/invalid_reason mismatches on relationships (an active one ends on 2099-12-31 and does not start in the future)
SELECT concept_id_1, concept_id_2, relationship_id, valid_start_date, valid_end_date, invalid_reason
FROM @delta.concept_relationship_delta WHERE project_id = @project
  AND (valid_start_date IS NULL OR valid_end_date IS NULL
    OR valid_start_date > valid_end_date OR valid_start_date > current_date
    OR invalid_reason NOT IN ('D', 'U')
    OR (invalid_reason IS NULL AND valid_end_date <> DATE '2099-12-31')
    OR (invalid_reason IS NOT NULL AND valid_end_date = DATE '2099-12-31')
    OR (invalid_reason IS NOT NULL AND valid_end_date > current_date))
