-- warning: Measurement mapped to a value outside the Meas Value domain (a Builder convention, not an OMOP rule)
WITH cr AS (SELECT * FROM @delta.concept_relationship_delta WHERE project_id = @project),
affected_sources AS (
  SELECT DISTINCT concept_id_1 AS source_id FROM cr
  WHERE relationship_id IN ('Maps to', 'Maps to value')),
maps AS (
  SELECT r.concept_id_1 AS source_id, r.concept_id_2 AS target_id, r.relationship_id
  FROM cr r JOIN affected_sources a ON a.source_id = r.concept_id_1
  WHERE r.relationship_id IN ('Maps to', 'Maps to value') AND r.invalid_reason IS NULL),
single_event AS (SELECT source_id FROM maps WHERE relationship_id = 'Maps to' GROUP BY source_id HAVING count(DISTINCT target_id) = 1),
bad_value AS (
  SELECT DISTINCT m.source_id FROM maps m LEFT JOIN @views.concept t ON t.concept_id = m.target_id
  WHERE m.relationship_id = 'Maps to value'
    AND (t.concept_id IS NULL OR t.standard_concept IS DISTINCT FROM 'S' OR t.invalid_reason IS NOT NULL OR t.domain_id IS NULL))
SELECT DISTINCT mt.source_id AS source_concept_id, mt.target_id AS event_concept_id, event.concept_name AS event_concept_name,
  mv.target_id AS value_concept_id, val.concept_name AS value_concept_name, val.domain_id AS value_domain_id,
  'Measurement mapped to a value outside Meas Value domain' AS validation_message
FROM maps mt
JOIN single_event se ON se.source_id = mt.source_id
JOIN maps mv ON mv.source_id = mt.source_id AND mv.relationship_id = 'Maps to value'
JOIN @views.concept event ON event.concept_id = mt.target_id
JOIN @views.concept val ON val.concept_id = mv.target_id
WHERE mt.relationship_id = 'Maps to'
  AND event.standard_concept = 'S' AND event.invalid_reason IS NULL AND val.standard_concept = 'S' AND val.invalid_reason IS NULL
  AND event.domain_id = 'Measurement' AND val.domain_id IS NOT NULL AND val.domain_id <> 'Meas Value'
  AND NOT EXISTS (SELECT 1 FROM bad_value b WHERE b.source_id = mt.source_id)
