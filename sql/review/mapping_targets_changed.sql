WITH nw AS (SELECT concept_id_1 AS c, concept_id_2 AS t FROM @delta.concept_relationship_delta
    WHERE project_id = @project AND relationship_id = 'Maps to' AND invalid_reason IS NULL AND concept_id_1 <> concept_id_2),
  od AS (SELECT concept_id_1 AS c, concept_id_2 AS t FROM old_rel WHERE relationship_id = 'Maps to' AND concept_id_1 <> concept_id_2),
  chg AS (SELECT c FROM (SELECT c, t FROM nw EXCEPT SELECT c, t FROM od) a UNION SELECT c FROM (SELECT c, t FROM od EXCEPT SELECT c, t FROM nw) b)
SELECT chg.c AS concept_id, k.concept_code, k.concept_name,
  (SELECT string_agg(t::text, ' ' ORDER BY t) FROM od WHERE od.c = chg.c) AS old_targets,
  (SELECT string_agg(t::text, ' ' ORDER BY t) FROM nw WHERE nw.c = chg.c) AS new_targets,
  CASE WHEN NOT EXISTS (SELECT 1 FROM nw WHERE nw.c = chg.c) THEN 'lost all mappings'
       WHEN NOT EXISTS (SELECT 1 FROM od WHERE od.c = chg.c) THEN 'first mapping'
       ELSE 'targets changed' END AS change
FROM chg JOIN @delta.concept_delta k ON k.project_id = @project AND k.concept_id = chg.c
ORDER BY change, chg.c
