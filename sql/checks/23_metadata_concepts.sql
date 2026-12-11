-- error: metadata concepts off the OMOP convention: 'OMOP generated' concept outside the Metadata domain, Metadata concept flagged Standard, relationship concept outside vocabulary 'Relationship', or duplicate 'OMOP generated' concepts
SELECT 'OMOP generated outside Metadata' AS issue, concept_id, concept_name FROM @delta.concept_delta
WHERE project_id = @project AND concept_code = 'OMOP generated' AND domain_id <> 'Metadata'
UNION ALL
SELECT 'Metadata concept flagged Standard', concept_id, concept_name FROM @delta.concept_delta
WHERE project_id = @project AND domain_id = 'Metadata' AND standard_concept IS NOT NULL
UNION ALL
SELECT 'relationship concept outside vocabulary Relationship', concept_id, concept_name FROM @delta.concept_delta
WHERE project_id = @project AND domain_id = 'Metadata' AND concept_class_id = 'Relationship' AND vocabulary_id <> 'Relationship'
UNION ALL
SELECT 'duplicate OMOP generated', c.concept_id, c.concept_name FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.concept_code = 'OMOP generated' AND c.invalid_reason IS NULL
  AND EXISTS (SELECT 1 FROM @delta.concept_delta o WHERE o.project_id = @project AND o.concept_id <> c.concept_id AND o.concept_code = c.concept_code
    AND o.vocabulary_id = c.vocabulary_id AND o.concept_name = c.concept_name AND o.invalid_reason IS NULL)
