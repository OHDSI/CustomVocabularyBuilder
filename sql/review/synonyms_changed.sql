SELECT 'added' AS change, d.concept_id, c.concept_code, d.concept_synonym_name AS synonym
FROM @delta.concept_synonym_delta d LEFT JOIN @delta.concept_delta c ON c.concept_id = d.concept_id
WHERE d.project_id = @project AND NOT EXISTS (SELECT 1 FROM old_syn o WHERE o.concept_id = d.concept_id
  AND o.concept_synonym_name = d.concept_synonym_name AND o.language_concept_id = d.language_concept_id)
UNION ALL
SELECT 'removed', o.concept_id, c.concept_code, o.concept_synonym_name
FROM old_syn o LEFT JOIN @delta.concept_delta c ON c.concept_id = o.concept_id
WHERE NOT EXISTS (SELECT 1 FROM @delta.concept_synonym_delta d WHERE d.project_id = @project AND d.concept_id = o.concept_id
  AND d.concept_synonym_name = o.concept_synonym_name AND d.language_concept_id = o.language_concept_id)
ORDER BY 1, 2, 4
