-- error: 'OMOP generated' concept outside the Metadata domain, duplicate 'OMOP generated' concepts, or a relationship concept whose name is already used in the 'OMOP Extension' vocabulary
SELECT 'OMOP generated outside Metadata' AS issue, concept_id, concept_name FROM @delta.concept_delta
WHERE project_id = @project AND concept_code = 'OMOP generated' AND domain_id <> 'Metadata'
UNION ALL
SELECT 'duplicate OMOP generated', c.concept_id, c.concept_name FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.concept_code = 'OMOP generated' AND c.invalid_reason IS NULL
  AND EXISTS (SELECT 1 FROM @delta.concept_delta o WHERE o.concept_id <> c.concept_id AND o.concept_code = c.concept_code
    AND o.vocabulary_id = c.vocabulary_id AND o.concept_name = c.concept_name AND o.invalid_reason IS NULL)
UNION ALL
SELECT 'duplicate name in OMOP Extension', c.concept_id, c.concept_name FROM @delta.concept_delta c
WHERE c.project_id = @project AND c.vocabulary_id = 'OMOP Extension' AND c.invalid_reason IS NULL
  AND (EXISTS (SELECT 1 FROM @delta.concept_delta o WHERE o.concept_id <> c.concept_id AND o.vocabulary_id = 'OMOP Extension'
        AND o.invalid_reason IS NULL AND lower(o.concept_name) = lower(c.concept_name))
    OR EXISTS (SELECT 1 FROM @core.concept o WHERE o.vocabulary_id = 'OMOP Extension' AND o.invalid_reason IS NULL
        AND lower(o.concept_name) = lower(c.concept_name)))
