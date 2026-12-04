-- warning: source domain requires review (differs from the domain inferred from its 'Maps to' targets, or an unknown target domain combination)
WITH cr AS (SELECT * FROM @delta.concept_relationship_delta WHERE project_id = @project),
affected_sources AS (
  SELECT DISTINCT concept_id_1 AS source_id FROM cr
  WHERE relationship_id IN ('Maps to', 'Maps to value')),
mapping_domains AS (
  SELECT r.concept_id_1 AS source_concept_id,
    count(DISTINCT r.concept_id_2) AS n_targets,
    count(DISTINCT t.concept_id) FILTER (WHERE t.standard_concept = 'S' AND t.invalid_reason IS NULL AND t.domain_id IS NOT NULL) AS n_valid_targets,
    array_agg(DISTINCT t.domain_id::text ORDER BY t.domain_id::text) FILTER (WHERE t.standard_concept = 'S' AND t.invalid_reason IS NULL
      AND t.domain_id IS NOT NULL) AS target_domains
  FROM cr r
  JOIN affected_sources a ON a.source_id = r.concept_id_1
  LEFT JOIN @views.concept t ON t.concept_id = r.concept_id_2
  WHERE r.relationship_id = 'Maps to' AND r.invalid_reason IS NULL AND r.concept_id_1 <> r.concept_id_2
  GROUP BY r.concept_id_1),
domain_compatibility AS (
  SELECT m.*, CASE
      WHEN n_valid_targets <> n_targets THEN 'INVALID_TARGET'
      WHEN cardinality(target_domains) = 1 THEN 'ALLOWED'
      WHEN target_domains @> ARRAY['Measurement', 'Condition'] OR target_domains @> ARRAY['Measurement', 'Device']
        OR target_domains @> ARRAY['Measurement', 'Drug'] OR target_domains @> ARRAY['Procedure', 'Condition']
        OR target_domains @> ARRAY['Condition', 'Device'] OR target_domains @> ARRAY['Condition', 'Drug']
        OR target_domains @> ARRAY['Observation', 'Device'] OR target_domains @> ARRAY['Observation', 'Drug'] THEN 'PROHIBITED'
      WHEN NOT target_domains <@ ARRAY['Measurement', 'Procedure', 'Condition', 'Drug', 'Device', 'Observation'] THEN 'REVIEW_REQUIRED'
      ELSE 'ALLOWED' END AS validation_policy
  FROM mapping_domains m),
domain_resolution AS (
  SELECT d.*, CASE WHEN validation_policy <> 'ALLOWED' THEN NULL
      WHEN cardinality(target_domains) = 1 THEN target_domains[1]
      WHEN 'Measurement' = ANY(target_domains) THEN 'Measurement' WHEN 'Procedure' = ANY(target_domains) THEN 'Procedure'
      WHEN 'Condition' = ANY(target_domains) THEN 'Condition' WHEN 'Drug' = ANY(target_domains) THEN 'Drug'
      WHEN 'Device' = ANY(target_domains) THEN 'Device' WHEN 'Observation' = ANY(target_domains) THEN 'Observation' END AS inherited_domain
  FROM domain_compatibility d)
SELECT c.concept_id, c.concept_code, c.domain_id AS source_domain, array_to_string(d.target_domains, ', ') AS target_domains, d.inherited_domain,
  CASE WHEN d.validation_policy = 'REVIEW_REQUIRED' THEN 'Unconfigured target domain combination' ELSE 'Source domain differs from inferred domain' END AS issue
FROM domain_resolution d JOIN @views.concept c ON c.concept_id = d.source_concept_id
WHERE c.invalid_reason IS NULL AND c.standard_concept IS NULL AND c.domain_id IS DISTINCT FROM 'Metadata'
  AND (d.validation_policy = 'REVIEW_REQUIRED' OR (d.validation_policy = 'ALLOWED' AND c.domain_id IS DISTINCT FROM d.inherited_domain))
