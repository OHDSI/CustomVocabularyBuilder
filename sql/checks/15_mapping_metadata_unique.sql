-- error: the same mapping recorded twice in mapping_metadata
SELECT mapping_concept_code, count(*) AS n FROM @delta.mapping_metadata_delta WHERE project_id = @project GROUP BY mapping_concept_code HAVING count(*) > 1
