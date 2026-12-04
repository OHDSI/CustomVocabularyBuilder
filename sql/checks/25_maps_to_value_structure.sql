-- error: invalid 'Maps to' / 'Maps to value' structure: a value without exactly one valid Standard Measurement or Observation event, or an unusable value target
WITH cr AS (SELECT * FROM @delta.concept_relationship_delta WHERE project_id = @project),
affected_sources AS (
  SELECT DISTINCT concept_id_1 AS source_id FROM cr
  WHERE relationship_id IN ('Maps to', 'Maps to value')),
active_maps AS (
  SELECT r.concept_id_1 AS source_id, r.concept_id_2 AS target_id, r.relationship_id, t.concept_id AS resolved_target_id,
    t.domain_id AS target_domain, t.standard_concept AS target_standard, t.invalid_reason AS target_invalid_reason
  FROM cr r JOIN affected_sources a ON a.source_id = r.concept_id_1
  LEFT JOIN @views.concept t ON t.concept_id = r.concept_id_2
  WHERE r.invalid_reason IS NULL AND r.relationship_id IN ('Maps to', 'Maps to value')),
summary AS (
  SELECT source_id,
    count(DISTINCT target_id) FILTER (WHERE relationship_id = 'Maps to') AS n_maps,
    count(DISTINCT target_id) FILTER (WHERE relationship_id = 'Maps to value') AS n_values,
    count(DISTINCT target_id) FILTER (WHERE relationship_id = 'Maps to' AND resolved_target_id IS NOT NULL
      AND target_domain IN ('Measurement', 'Observation') AND target_standard = 'S' AND target_invalid_reason IS NULL) AS n_valid_events,
    count(DISTINCT target_id) FILTER (WHERE relationship_id = 'Maps to value' AND resolved_target_id IS NOT NULL
      AND target_standard = 'S' AND target_invalid_reason IS NULL AND target_domain IS NOT NULL) AS n_valid_values,
    string_agg(DISTINCT target_domain, ', ' ORDER BY target_domain) FILTER (WHERE relationship_id = 'Maps to') AS event_domains,
    string_agg(DISTINCT target_domain, ', ' ORDER BY target_domain) FILTER (WHERE relationship_id = 'Maps to value') AS value_domains
  FROM active_maps GROUP BY source_id)
SELECT s.*, c.concept_name AS source_concept_name, c.domain_id AS source_domain, v.rule_id, v.validation_message
FROM summary s LEFT JOIN @views.concept c ON c.concept_id = s.source_id
CROSS JOIN LATERAL (VALUES
  ('MTV001', s.n_maps = 0, 'Maps to value without Maps to'),
  ('MTV002', s.n_maps > 1, 'Multiple Maps to targets associated with Maps to value'),
  ('MTV003', s.n_maps = 1 AND s.n_valid_events <> 1, 'Event target is not a valid Standard Measurement or Observation'),
  ('MTV004', s.n_valid_values <> s.n_values, 'One or more value targets are invalid, non-standard, missing or have no domain')
) v(rule_id, failed, validation_message)
WHERE s.n_values > 0 AND v.failed
ORDER BY s.source_id, v.rule_id
