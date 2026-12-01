SELECT d.mapping_concept_code, o.confidence AS old_confidence, d.confidence, o.predicate_id AS old_predicate, d.predicate_id AS predicate,
  o.mapping_justification AS old_justification, d.mapping_justification AS justification,
  o.author_label AS old_author, d.author_label AS author, o.reviewer_label AS old_reviewer, d.reviewer_label AS reviewer,
  o.mapping_tool AS old_tool, d.mapping_tool AS tool, o.mapping_tool_version AS old_tool_version, d.mapping_tool_version AS tool_version
FROM @delta.mapping_metadata_delta d JOIN old_meta o ON o.mapping_concept_code = d.mapping_concept_code
WHERE d.project_id = @project
  AND (d.confidence, d.predicate_id, d.mapping_justification, d.author_label, d.reviewer_label, d.mapping_tool, d.mapping_tool_version)
    IS DISTINCT FROM (o.confidence, o.predicate_id, o.mapping_justification, o.author_label, o.reviewer_label, o.mapping_tool, o.mapping_tool_version)
ORDER BY d.mapping_concept_code
