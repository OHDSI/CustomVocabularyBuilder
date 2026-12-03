SELECT d.concept_id, d.concept_code, d.concept_name, d.domain_id, o.standard_concept AS old_standard, d.standard_concept AS new_standard,
  CASE WHEN o.concept_id IS NULL THEN 'new concept'
       WHEN o.invalid_reason IS NULL AND d.invalid_reason IS NOT NULL THEN 'deprecated'
       WHEN o.invalid_reason IS NOT NULL AND d.invalid_reason IS NULL THEN 'reactivated'
       WHEN d.standard_concept = 'S' THEN 'became Standard' ELSE 'no longer Standard' END AS reason
FROM @delta.concept_delta d LEFT JOIN old_concept o ON o.concept_id = d.concept_id
WHERE d.project_id = @project AND d.domain_id <> 'Metadata'
  AND ((o.concept_id IS NULL AND d.standard_concept IS NOT NULL) OR (o.concept_id IS NOT NULL AND o.standard_concept IS DISTINCT FROM d.standard_concept))
ORDER BY reason, d.concept_id
