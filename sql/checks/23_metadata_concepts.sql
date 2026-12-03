-- error: 'OMOP generated' concept outside the Metadata domain, duplicate 'OMOP generated' concepts, or a relationship concept whose Standard name is already used by another Standard concept in 'OMOP Extension'
SELECT 'OMOP generated outside Metadata' AS issue, concept_id, concept_name FROM @delta.concept_delta
WHERE project_id = @project AND concept_code = 'OMOP generated' AND domain_id <> 'Metadata'
UNION ALL
SELECT 'duplicate OMOP generated', c.concept_id, c.concept_name FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.concept_code = 'OMOP generated' AND c.invalid_reason IS NULL
  AND EXISTS (SELECT 1 FROM @delta.concept_delta o WHERE o.project_id = @project AND o.concept_id <> c.concept_id AND o.concept_code = c.concept_code
    AND o.vocabulary_id = c.vocabulary_id AND o.concept_name = c.concept_name AND o.invalid_reason IS NULL)
UNION ALL
SELECT 'duplicate Standard name in OMOP Extension', c.concept_id, c.concept_name FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.vocabulary_id = 'OMOP Extension' AND c.invalid_reason IS NULL
  AND c.standard_concept = 'S'
  AND EXISTS (SELECT 1 FROM @views.concept o WHERE o.concept_id <> c.concept_id AND o.vocabulary_id = 'OMOP Extension'
        AND o.standard_concept = 'S' AND o.invalid_reason IS NULL AND lower(o.concept_name) = lower(c.concept_name))
