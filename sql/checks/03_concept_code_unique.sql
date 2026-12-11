-- error: duplicate (vocabulary_id, concept_code) after trimming and case folding (Metadata concepts are exempt: by OMOP convention they share the code 'OMOP generated')
SELECT vocabulary_id, upper(trim(concept_code)) AS code, count(*) AS n, array_agg(concept_id) AS ids
FROM @delta.concept_delta WHERE project_id = @project AND domain_id <> 'Metadata'
GROUP BY 1, 2 HAVING count(*) > 1
