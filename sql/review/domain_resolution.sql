SELECT r.vocabulary_id, r.code, r.concept_id, array_to_string(r.edoms, ', ') AS sheet_domains, array_to_string(r.tdoms, ', ') AS target_domains,
  r.policy AS target_domain_policy, r.inherited AS inherited_domain, r.domain_source,
  o.domain_id AS published_domain, r.domain_id AS sheet_resolved_domain,
  CASE WHEN o.domain_id IS NOT NULL AND r.domain_id IS DISTINCT FROM o.domain_id THEN 'differs from published (published domain kept)' END AS note
FROM domain_resolution r LEFT JOIN old_concept o ON o.concept_id = r.concept_id
WHERE r.domain_source IN ('conflict', 'unresolved') OR r.policy IN ('prohibited', 'review')
   OR (o.domain_id IS NOT NULL AND r.domain_id IS DISTINCT FROM o.domain_id)
ORDER BY r.domain_source, r.vocabulary_id, r.code
