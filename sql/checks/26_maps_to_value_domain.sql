-- warning: Measurement mapped to a value outside the Meas Value domain (a Builder convention, not an OMOP rule)
WITH affected_sources AS (
  SELECT DISTINCT concept_id_1 AS source_id FROM @delta.concept_relationship_delta
  WHERE project_id = @project AND relationship_id IN ('Maps to', 'Maps to value'))
SELECT DISTINCT mt.concept_id_1 AS source_concept_id, mt.concept_id_2 AS event_concept_id, event.concept_name AS event_concept_name,
  mv.concept_id_2 AS value_concept_id, val.concept_name AS value_concept_name, val.domain_id AS value_domain_id,
  'Measurement mapped to a value outside Meas Value domain' AS validation_message
FROM @views.concept_relationship mt
JOIN affected_sources a ON a.source_id = mt.concept_id_1
JOIN @views.concept_relationship mv ON mv.concept_id_1 = mt.concept_id_1 AND mv.relationship_id = 'Maps to value' AND mv.invalid_reason IS NULL
JOIN @views.concept event ON event.concept_id = mt.concept_id_2
JOIN @views.concept val ON val.concept_id = mv.concept_id_2
WHERE mt.relationship_id = 'Maps to' AND mt.invalid_reason IS NULL
  AND event.standard_concept = 'S' AND event.invalid_reason IS NULL AND val.standard_concept = 'S' AND val.invalid_reason IS NULL
  AND event.domain_id = 'Measurement' AND val.domain_id IS NOT NULL AND val.domain_id <> 'Meas Value'
  AND (SELECT count(DISTINCT r.concept_id_2) FROM @views.concept_relationship r
       WHERE r.concept_id_1 = mt.concept_id_1 AND r.relationship_id = 'Maps to' AND r.invalid_reason IS NULL) = 1
  AND NOT EXISTS (SELECT 1 FROM @views.concept_relationship r LEFT JOIN @views.concept t ON t.concept_id = r.concept_id_2
    WHERE r.concept_id_1 = mt.concept_id_1 AND r.relationship_id = 'Maps to value' AND r.invalid_reason IS NULL
      AND (t.concept_id IS NULL OR t.standard_concept IS DISTINCT FROM 'S' OR t.invalid_reason IS NOT NULL OR t.domain_id IS NULL))
