-- warning: valid Standard concept whose name, ignoring case, is shared with another valid Standard concept in the project or the core vocabulary
WITH mine AS (
  SELECT concept_id, concept_name, domain_id, lower(concept_name) AS n FROM @delta.concept_delta
  WHERE project_id = @project AND standard_concept = 'S' AND invalid_reason IS NULL AND domain_id <> 'Metadata' AND concept_name NOT LIKE '%...%'),
others AS (
  SELECT concept_id, domain_id, lower(concept_name) AS n FROM @core.concept
  WHERE standard_concept = 'S' AND invalid_reason IS NULL AND lower(concept_name) IN (SELECT n FROM mine)
  UNION ALL SELECT concept_id, domain_id, n FROM mine)
SELECT m.concept_id, m.concept_name, m.domain_id, o.concept_id AS other_concept_id,
       CASE WHEN o.domain_id = m.domain_id THEN 'same domain' ELSE o.domain_id END AS other_domain
FROM mine m JOIN others o ON o.n = m.n AND o.concept_id <> m.concept_id
