-- warning: mapping_metadata whose source concept (the first parts of its code: source code or name, and vocabulary) is not a concept of this project
SELECT m.mapping_concept_id, m.mapping_concept_code FROM @delta.mapping_metadata_delta m
WHERE m.project_id = @project
  AND NOT EXISTS (SELECT 1 FROM @delta.concept_delta c WHERE c.project_id = @project
    AND (c.concept_code = split_part(m.mapping_concept_code, '|| - ||', 1) OR c.concept_name = split_part(m.mapping_concept_code, '|| - ||', 1)) AND c.vocabulary_id = split_part(m.mapping_concept_code, '|| - ||', 2))
