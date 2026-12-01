-- error: invalid concept still flagged Standard or Classification (OMOP convention: invalid concepts are non-standard)
SELECT concept_id, concept_code, concept_name, standard_concept, invalid_reason
FROM @delta.concept_delta WHERE project_id = @project
  AND invalid_reason IS NOT NULL AND standard_concept IS NOT NULL
