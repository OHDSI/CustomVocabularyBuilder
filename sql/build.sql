DROP TABLE IF EXISTS pg_temp.old_syn, pg_temp.justification_issue, pg_temp.old_meta, pg_temp.dom_pair, pg_temp.dom_agg, pg_temp.domain_resolution, pg_temp.id_mismatch, pg_temp.row_report, pg_temp.row_tcn, pg_temp.want_meta, pg_temp.new_vocab, pg_temp.new_def, pg_temp.new_rel, pg_temp.src, pg_temp.tgt, pg_temp.src_ok, pg_temp.src_reject, pg_temp.cn, pg_temp.ex, pg_temp.keys, pg_temp.want_s2c, pg_temp.want_rel, pg_temp.want_anc, pg_temp.want_syn, pg_temp.pc, pg_temp.custom, pg_temp.up, pg_temp.up_core, pg_temp.core_anc, pg_temp.summary, pg_temp.abort, pg_temp.id_base, pg_temp.reserved, pg_temp.old_concept, pg_temp.old_rel;
CREATE TEMP TABLE summary (step text, n bigint);
CREATE TEMP TABLE abort (reason text);
CREATE TEMP TABLE old_concept AS SELECT concept_id, concept_code, concept_name, domain_id, concept_class_id, invalid_reason, standard_concept
  FROM @delta.concept_delta WHERE project_id = @project;
CREATE TEMP TABLE old_rel AS SELECT concept_id_1, concept_id_2, relationship_id
  FROM @delta.concept_relationship_delta WHERE project_id = @project AND invalid_reason IS NULL;

CREATE TEMP TABLE old_syn AS SELECT concept_id, concept_synonym_name, language_concept_id FROM @delta.concept_synonym_delta WHERE project_id = @project;
CREATE TEMP TABLE old_meta AS SELECT mapping_concept_code, confidence, predicate_id, mapping_justification, author_label,
  reviewer_label, mapping_tool, mapping_tool_version FROM @delta.mapping_metadata_delta WHERE project_id = @project;

-- ids already taken, including metadata ids that have no concept_delta row and custom ids that rows still point at
CREATE TEMP TABLE reserved AS
SELECT concept_id FROM @delta.concept_delta
UNION SELECT vocabulary_concept_id FROM @delta.vocabulary_delta
UNION SELECT domain_concept_id FROM @delta.domain_delta
UNION SELECT concept_class_concept_id FROM @delta.concept_class_delta
UNION SELECT relationship_concept_id FROM @delta.relationship_delta
UNION SELECT x.id FROM (
  SELECT concept_id_1 AS id FROM @delta.concept_relationship_delta
  UNION ALL SELECT concept_id_2 FROM @delta.concept_relationship_delta
  UNION ALL SELECT concept_id FROM @delta.concept_synonym_delta
  UNION ALL SELECT ancestor_concept_id FROM @delta.concept_ancestor_delta
  UNION ALL SELECT descendant_concept_id FROM @delta.concept_ancestor_delta
  UNION ALL SELECT source_concept_id FROM @delta.source_to_concept_map_delta
  UNION ALL SELECT target_concept_id FROM @delta.source_to_concept_map_delta) x
WHERE x.id >= 2000000000;

-- vocabulary bootstrap: free ids counting down from the end of the block
CREATE TEMP TABLE new_vocab AS
WITH n AS (
  SELECT v.id, v.name, row_number() OVER (ORDER BY v.ord) AS rn FROM vocabs v
  WHERE NOT EXISTS (SELECT 1 FROM @delta.vocabulary_delta d WHERE d.project_id = @project AND d.vocabulary_id = v.id)),
free AS (
  SELECT g AS concept_id, row_number() OVER (ORDER BY g DESC) AS rn FROM @delta.project r,
    LATERAL generate_series(r.id_end - 1, (r.id_end - 1 - (SELECT count(*) FROM n) - (SELECT count(*) FROM reserved))::integer, -1) g
  WHERE r.project_id = @project AND NOT EXISTS (SELECT 1 FROM reserved x WHERE x.concept_id = g))
SELECT free.concept_id, n.id, n.name FROM n JOIN free USING (rn);
INSERT INTO reserved SELECT concept_id FROM new_vocab;
INSERT INTO @delta.concept_delta
SELECT @project, concept_id, name, 'Metadata', 'Vocabulary', 'Vocabulary', NULL, 'OMOP generated', current_date, '2099-12-31', NULL FROM new_vocab;
INSERT INTO @delta.vocabulary_delta
SELECT @project, id, name, 'OMOP generated', current_date::text, concept_id FROM new_vocab;
DROP TABLE new_vocab;

-- custom concept classes and domains declared in project.yml: those found neither in the core vocabulary nor in the project's
-- own rows get a free id from the end of the block, as the vocabularies do; existing ones are left as they are
CREATE TEMP TABLE new_def AS
WITH n AS (
  SELECT d.kind, d.id, d.name, row_number() OVER (ORDER BY d.ord) AS rn FROM meta_defs d
  WHERE NOT EXISTS (SELECT 1 FROM @views.concept_class x WHERE d.kind = 'class' AND x.concept_class_id = d.id)
    AND NOT EXISTS (SELECT 1 FROM @views.domain x WHERE d.kind = 'domain' AND x.domain_id = d.id)),
free AS (
  SELECT g AS concept_id, row_number() OVER (ORDER BY g DESC) AS rn FROM @delta.project r,
    LATERAL generate_series(r.id_end - 1, (r.id_end - 1 - (SELECT count(*) FROM n) - (SELECT count(*) FROM reserved))::integer, -1) g
  WHERE r.project_id = @project AND NOT EXISTS (SELECT 1 FROM reserved x WHERE x.concept_id = g))
SELECT free.concept_id, n.kind, n.id, n.name FROM n JOIN free USING (rn);
INSERT INTO abort SELECT 'the project block has no free ids for the declared classes and domains'
WHERE (SELECT count(*) FROM meta_defs d WHERE NOT EXISTS (SELECT 1 FROM @views.concept_class x WHERE d.kind = 'class' AND x.concept_class_id = d.id)
    AND NOT EXISTS (SELECT 1 FROM @views.domain x WHERE d.kind = 'domain' AND x.domain_id = d.id)) > (SELECT count(*) FROM new_def);
INSERT INTO @delta.concept_class_delta SELECT @project, id, name, concept_id FROM new_def WHERE kind = 'class';
INSERT INTO @delta.domain_delta SELECT @project, id, name, concept_id FROM new_def WHERE kind = 'domain';
INSERT INTO reserved SELECT concept_id FROM new_def;
INSERT INTO summary SELECT 'concept classes defined', count(*) FROM new_def WHERE kind = 'class' HAVING count(*) > 0;
INSERT INTO summary SELECT 'domains defined', count(*) FROM new_def WHERE kind = 'domain' HAVING count(*) > 0;
DROP TABLE new_def;

-- concepts for vocabulary, domain and class rows whose id in this project's block has no concept
-- (OMOP convention: metadata concepts are non-standard and coded 'OMOP generated'; check 03 exempts them from code uniqueness)
WITH m (concept_id, name, vocabulary_id) AS (
  SELECT vocabulary_concept_id, vocabulary_name, 'Vocabulary' FROM @delta.vocabulary_delta WHERE project_id = @project
  UNION ALL SELECT domain_concept_id, domain_name, 'Domain' FROM @delta.domain_delta WHERE project_id = @project
  UNION ALL SELECT concept_class_concept_id, concept_class_name, 'Concept Class'
    FROM @delta.concept_class_delta WHERE project_id = @project),
x AS (INSERT INTO @delta.concept_delta
  SELECT @project, m.concept_id, m.name, 'Metadata', m.vocabulary_id, m.vocabulary_id, NULL, 'OMOP generated', current_date, '2099-12-31', NULL
  FROM m JOIN @delta.project r ON r.project_id = @project AND m.concept_id >= r.id_start AND m.concept_id < r.id_end
  WHERE NOT EXISTS (SELECT 1 FROM @views.concept c WHERE c.concept_id = m.concept_id)
  ON CONFLICT (concept_id) DO NOTHING RETURNING 1)
INSERT INTO summary SELECT 'metadata concepts created', count(*) FROM x HAVING count(*) > 0;

-- custom relationship definitions (a reverse is generated when the sheet does not define it)
CREATE TEMP TABLE new_rel AS
WITH d AS (
  SELECT trim(relationship_id) AS rid, trim(relationship_name) AS rname, trim(is_hierarchical) AS ih, trim(defines_ancestry) AS da,
         trim(reverse_relationship_id) AS rev, 0 AS pri FROM rel_defs
  UNION ALL SELECT trim(reverse_relationship_id), trim(reverse_relationship_id), trim(is_hierarchical), trim(defines_ancestry),
         trim(relationship_id), 1 FROM rel_defs),
u AS (SELECT DISTINCT ON (rid) * FROM d WHERE rid <> '' ORDER BY rid, pri),
n AS (SELECT u.*, row_number() OVER (ORDER BY u.rid) AS rn FROM u
  WHERE NOT EXISTS (SELECT 1 FROM @views.relationship x WHERE x.relationship_id = u.rid)),
b AS (SELECT coalesce((SELECT max(relationship_concept_id) FROM @delta.relationship_delta WHERE project_id = @project) + 1, r.id_start) AS lo
  FROM @delta.project r WHERE r.project_id = @project),
free AS (
  SELECT g AS concept_id, row_number() OVER (ORDER BY g) AS rn FROM b,
    LATERAL generate_series(b.lo, (b.lo + (SELECT count(*) FROM n) + (SELECT count(*) FROM reserved))::integer) g
  WHERE NOT EXISTS (SELECT 1 FROM reserved x WHERE x.concept_id = g))
SELECT free.concept_id, n.* FROM n JOIN free USING (rn);
INSERT INTO reserved SELECT concept_id FROM new_rel;
INSERT INTO @delta.concept_delta
SELECT @project, concept_id, rname, 'Metadata', 'Relationship', 'Relationship', NULL, 'OMOP generated', current_date, '2099-12-31', NULL FROM new_rel;
INSERT INTO @delta.relationship_delta SELECT @project, rid, rname, ih, da, rev, concept_id FROM new_rel;
INSERT INTO summary SELECT 'relationships defined', count(*) FROM new_rel HAVING count(*) > 0;
DROP TABLE new_rel;

-- metadata concepts made by earlier builds or imports are brought to the OMOP convention: never Standard, coded 'OMOP generated',
-- and relationship concepts in vocabulary 'Relationship'
WITH x AS (UPDATE @delta.concept_delta SET standard_concept = NULL, concept_code = 'OMOP generated',
    vocabulary_id = CASE WHEN concept_class_id = 'Relationship' THEN 'Relationship' ELSE vocabulary_id END
  WHERE project_id = @project AND domain_id = 'Metadata'
    AND (standard_concept IS NOT NULL OR concept_code <> 'OMOP generated' OR (concept_class_id = 'Relationship' AND vocabulary_id <> 'Relationship'))
  RETURNING 1)
INSERT INTO summary SELECT 'metadata concepts corrected to the OMOP convention', count(*) FROM x HAVING count(*) > 0;

-- staged source rows
CREATE OR REPLACE FUNCTION pg_temp.btrim_ws(t text) RETURNS text LANGUAGE sql IMMUTABLE AS 'SELECT regexp_replace(t, ''^\s+|\s+$'', '''', ''g'')';
ANALYZE src_raw;
CREATE TEMP TABLE tgt AS
SELECT concept_id, domain_id, concept_code, vocabulary_id, standard_concept FROM @views.concept
WHERE concept_id IN (SELECT trim(target_concept_id)::integer FROM src_raw WHERE trim(target_concept_id) ~ '^[1-9][0-9]*$');
ANALYZE tgt;
CREATE TEMP TABLE src AS
WITH raw AS (
  SELECT ord, src_file, src_row,
    CASE WHEN length(pg_temp.btrim_ws(source_code)) <= 50 THEN nullif(pg_temp.btrim_ws(source_code), '')
         ELSE left(pg_temp.btrim_ws(source_code), 39) || '_' || substr(md5(upper(pg_temp.btrim_ws(source_code))), 1, 10) END AS code,
    length(pg_temp.btrim_ws(source_code)) > 50 AS shortened,
    CASE WHEN trim(source_concept_id) ~ '^[1-9][0-9]*$' THEN trim(source_concept_id)::integer END AS sheet_id,
    CASE WHEN (SELECT value FROM cfg WHERE ckey = 'force_vocabulary') = 'TRUE'
         THEN (SELECT value FROM cfg WHERE ckey = 'vocabulary')
         ELSE coalesce(nullif(trim(source_vocabulary_id), ''), (SELECT value FROM cfg WHERE ckey = 'vocabulary')) END AS vocabulary_id,
    nullif(trim(source_code_set), '') AS code_set,
    nullif(trim(source_domain), '') AS domain_id,
    nullif(trim(source_concept_class_id), '') AS class_id,
    nullif(trim(source_description), '') AS name,
    nullif(nullif(trim(source_description_synonym), ''), '?') AS synonym,
    nullif(trim(relationship_id), '') AS rel,
    CASE WHEN nullif(trim(predicate_id), '') IS NULL OR trim(predicate_id) ~* '^skos:' THEN nullif(trim(predicate_id), '')
         ELSE 'skos:' || trim(predicate_id) END AS predicate,
    CASE WHEN trim(target_concept_id) ~ '^[1-9][0-9]*$' THEN trim(target_concept_id)::integer END AS target_id,
    CASE WHEN NOT coalesce(trim(target_concept_id) ~ '^[1-9][0-9]*$', false) THEN nullif(pg_temp.btrim_ws(target_concept_code), '') END AS tcode,
    nullif(trim(target_vocabulary_id), '') AS tvocab_in,
    CASE WHEN trim(confidence) ~ '^[0-9.]+$' THEN trim(confidence)::float END AS confidence,
    nullif(trim(author_label), '') AS author, nullif(trim(reviewer_label), '') AS reviewer,
    nullif(trim(mapping_justification), '') AS justification,
    nullif(trim(mapping_tool), '') AS tool, nullif(trim(mapping_tool_version), '') AS tool_version
  FROM src_raw)
SELECT raw.*, coalesce(raw.tvocab_in, raw.vocabulary_id) AS tvocab, upper(code) AS ckey, t.domain_id AS target_domain, t.concept_code AS target_code,
  t.vocabulary_id AS target_vocabulary, t.standard_concept AS target_std,
  CASE WHEN target_id IS NULL AND tcode IS NULL THEN NULL ELSE coalesce(rel, CASE lower(predicate)
    WHEN 'skos:exactmatch' THEN 'Maps to' WHEN 'skos:closematch' THEN 'Maps to'
    WHEN 'skos:broadmatch' THEN 'Is a' WHEN 'skos:narrowmatch' THEN 'Subsumes'
    WHEN 'skos:relatedmatch' THEN CASE t.domain_id WHEN 'Procedure' THEN 'Has asso proc'
      WHEN 'Condition' THEN 'Has asso finding' WHEN 'Measurement' THEN 'Has measurement'
      WHEN 'Observation' THEN 'Has relat context' WHEN 'Device' THEN 'Has relat context' WHEN 'Visit' THEN 'Has asso visit' END END) END AS rel_eff,
  (t.concept_id IS NOT NULL) AS target_found
FROM raw LEFT JOIN tgt t ON t.concept_id = raw.target_id;

CREATE TEMP TABLE src_reject AS
SELECT ord, code, CASE
    WHEN code IS NULL THEN 'blank code'
    WHEN name IS NULL THEN 'blank description'
    WHEN target_id IS NOT NULL AND NOT target_found THEN 'target concept not found'
    WHEN (target_id IS NOT NULL OR tcode IS NOT NULL) AND rel_eff IS NULL THEN 'no relationship_id and no usable predicate'
    WHEN (target_id IS NOT NULL OR tcode IS NOT NULL) AND NOT EXISTS (SELECT 1 FROM @views.relationship r WHERE r.relationship_id = src.rel_eff)
      THEN 'unknown relationship_id' END AS reason
FROM src;
DELETE FROM src_reject WHERE reason IS NULL;
INSERT INTO summary SELECT 'rejected: ' || reason, count(*) FROM src_reject GROUP BY reason;
INSERT INTO summary SELECT 'warning: codes over 50 characters shortened with hash suffix', count(*) FROM src WHERE shortened;

CREATE TEMP TABLE src_ok AS
SELECT DISTINCT ON (vocabulary_id, ckey, rel_eff, target_id, tcode, tvocab) * FROM src
WHERE ord NOT IN (SELECT ord FROM src_reject) ORDER BY vocabulary_id, ckey, rel_eff, target_id, tcode, tvocab, ord;

ANALYZE src_ok;

-- concepts
CREATE TEMP TABLE ex AS
SELECT DISTINCT ON (vocabulary_id, upper(trim(concept_code))) vocabulary_id, upper(trim(concept_code)) AS ckey,
       concept_id, standard_concept FROM @delta.concept_delta WHERE project_id = @project
ORDER BY vocabulary_id, upper(trim(concept_code)), concept_id;
ANALYZE ex;
CREATE TEMP TABLE cn AS
SELECT DISTINCT ON (s.vocabulary_id, s.ckey) s.vocabulary_id, s.ckey, s.code, left(s.name, 255) AS name,
  NULL::text AS domain_id,
  coalesce(s.class_id, (SELECT m.class_id FROM class_map m WHERE m.code_set = s.code_set), 'Suppl Concept') AS class_id,
  max(s.synonym) OVER (PARTITION BY s.vocabulary_id, s.ckey) AS synonym,
  -- a row that maps a concept to itself is the Standard-concept convention, not a mapping elsewhere
  bool_or(coalesce(s.rel_eff IN ('Maps to', 'Maps to value'), false)
    AND NOT coalesce(s.target_id IN (e.concept_id, s.sheet_id), false)
    AND NOT (s.tcode IS NOT NULL AND upper(s.tcode) = s.ckey AND s.tvocab = s.vocabulary_id)) OVER (PARTITION BY s.vocabulary_id, s.ckey) AS maps,
  min(s.sheet_id) OVER (PARTITION BY s.vocabulary_id, s.ckey) AS sheet_id,
  e.concept_id, e.standard_concept AS old_flag
FROM src_ok s
LEFT JOIN ex e ON e.vocabulary_id = s.vocabulary_id AND e.ckey = s.ckey
WINDOW p AS (PARTITION BY s.vocabulary_id, s.ckey)
ORDER BY s.vocabulary_id, s.ckey, s.ord;
-- domain: one explicit sheet domain, else inherited from the plain 'Maps to' Standard targets (never 'Maps to value'). Compatible target domains
-- resolve by priority; incompatible or unknown combinations resolve to nothing. Conflicting explicit domains stop the build.
CREATE TEMP TABLE dom_pair (a text, b text);
INSERT INTO dom_pair VALUES ('Measurement', 'Condition'), ('Measurement', 'Device'), ('Measurement', 'Drug'), ('Procedure', 'Condition'),
  ('Condition', 'Device'), ('Condition', 'Drug'), ('Observation', 'Device'), ('Observation', 'Drug');
CREATE TEMP TABLE dom_agg AS
SELECT vocabulary_id, ckey,
  array_agg(DISTINCT domain_id::text ORDER BY domain_id::text) FILTER (WHERE domain_id IS NOT NULL) AS edoms,
  array_agg(DISTINCT target_domain::text ORDER BY target_domain::text) FILTER (WHERE rel_eff = 'Maps to' AND target_std = 'S' AND target_domain IS NOT NULL) AS tdoms
FROM src_ok GROUP BY vocabulary_id, ckey;
CREATE TEMP TABLE domain_resolution AS
SELECT cn.vocabulary_id, cn.code, cn.concept_id, d.edoms, d.tdoms,
  CASE WHEN d.tdoms IS NULL THEN NULL
       WHEN cardinality(d.tdoms) = 1 THEN 'allowed'
       WHEN EXISTS (SELECT 1 FROM dom_pair p WHERE p.a = ANY(d.tdoms) AND p.b = ANY(d.tdoms)) THEN 'prohibited'
       WHEN NOT d.tdoms <@ ARRAY['Measurement', 'Procedure', 'Condition', 'Drug', 'Device', 'Observation'] THEN 'review'
       ELSE 'allowed' END AS policy
FROM cn JOIN dom_agg d USING (vocabulary_id, ckey);
ALTER TABLE domain_resolution ADD COLUMN inherited text, ADD COLUMN domain_id text, ADD COLUMN domain_source text;
UPDATE domain_resolution SET inherited = CASE WHEN policy <> 'allowed' THEN NULL WHEN cardinality(tdoms) = 1 THEN tdoms[1]
  ELSE (SELECT x FROM unnest(ARRAY['Measurement', 'Procedure', 'Condition', 'Drug', 'Device', 'Observation']) WITH ORDINALITY u(x, i)
        WHERE x = ANY(tdoms) ORDER BY i LIMIT 1) END;
UPDATE domain_resolution SET domain_id = CASE WHEN cardinality(edoms) = 1 THEN edoms[1] ELSE inherited END,
  domain_source = CASE WHEN cardinality(edoms) > 1 THEN 'conflict' WHEN cardinality(edoms) = 1 THEN 'explicit'
    WHEN inherited IS NOT NULL THEN 'inferred' ELSE 'unresolved' END;
UPDATE cn SET domain_id = r.domain_id FROM domain_resolution r WHERE r.vocabulary_id = cn.vocabulary_id AND r.code = cn.code;
INSERT INTO abort SELECT count(*) || ' concepts have conflicting domains in the sheet (see review/domain_resolution.csv)'
FROM domain_resolution WHERE domain_source = 'conflict' HAVING count(*) > 0;
INSERT INTO summary SELECT 'warning: Maps to target domains need review (incompatible or unknown combination)', count(*)
FROM domain_resolution WHERE policy IN ('prohibited', 'review') HAVING count(*) > 0;
-- continuity: a published code that the sheet gives another id, and a sheet id that belongs to a concept with another code
CREATE TEMP TABLE id_mismatch AS
SELECT 'code has a different published id' AS issue, cn.vocabulary_id, cn.code, cn.sheet_id AS sheet_concept_id, cn.concept_id AS published_concept_id,
  NULL::text AS published_code
FROM cn WHERE cn.sheet_id >= 2000000000 AND cn.concept_id IS NOT NULL AND cn.sheet_id <> cn.concept_id;
UPDATE cn SET concept_id = d.concept_id, old_flag = d.standard_concept FROM @delta.concept_delta d
WHERE d.project_id = @project AND d.concept_id = cn.sheet_id AND d.vocabulary_id = cn.vocabulary_id AND upper(trim(d.concept_code)) = cn.ckey;
INSERT INTO id_mismatch
SELECT CASE WHEN d.vocabulary_id <> cn.vocabulary_id THEN 'sheet id belongs to a concept in another vocabulary'
            ELSE 'sheet id belongs to a concept with another code' END,
  cn.vocabulary_id, cn.code, cn.sheet_id, d.concept_id, d.concept_code
FROM cn JOIN @delta.concept_delta d ON d.concept_id = cn.sheet_id
WHERE d.project_id = @project AND (d.vocabulary_id <> cn.vocabulary_id OR upper(trim(d.concept_code)) <> cn.ckey);
INSERT INTO abort SELECT count(*) || ' sheet IDs belong to a concept with another code or vocabulary (see review/id_continuity.csv)'
FROM id_mismatch WHERE issue LIKE 'sheet id belongs%' HAVING count(*) > 0;
-- an existing concept keeps its domain when the sheet gives none; a new one without a domain is rejected
INSERT INTO summary SELECT 'warning: existing concepts with no domain in the sheet (domain kept)', count(*) FROM cn
WHERE domain_id IS NULL AND concept_id IS NOT NULL HAVING count(*) > 0;
UPDATE cn SET domain_id = d.domain_id FROM @delta.concept_delta d
WHERE cn.domain_id IS NULL AND cn.concept_id = d.concept_id;
INSERT INTO summary SELECT 'rejected: concept without domain', count(*) FROM cn WHERE domain_id IS NULL HAVING count(*) > 0;
DELETE FROM cn WHERE domain_id IS NULL;
-- a domain or class must exist in the core vocabulary or in the project's own rows (a new project's custom ones come from import-legacy)
INSERT INTO abort SELECT 'the sheet uses domains that are not defined: ' || string_agg(DISTINCT cn.domain_id, ', ')
FROM cn WHERE NOT EXISTS (SELECT 1 FROM @views.domain d WHERE d.domain_id = cn.domain_id) HAVING count(*) > 0;
INSERT INTO abort SELECT 'the sheet uses concept classes that are not defined: ' || string_agg(DISTINCT cn.class_id, ', ')
FROM cn WHERE NOT EXISTS (SELECT 1 FROM @views.concept_class c WHERE c.concept_class_id = cn.class_id) HAVING count(*) > 0;
-- every mapping row needs a SEMAPV mapping_justification; none is filled in by default
CREATE TEMP TABLE justification_issue AS
SELECT s.src_file, s.src_row, s.code AS source_code, s.justification AS mapping_justification,
  CASE WHEN s.justification IS NULL THEN 'blank' ELSE 'not a SEMAPV identifier' END AS issue
FROM src_ok s WHERE (s.target_id IS NOT NULL OR s.tcode IS NOT NULL) AND (s.justification IS NULL OR s.justification !~ '^semapv:[A-Za-z]+$');
INSERT INTO abort SELECT count(*) || ' mapping rows have a blank or invalid mapping_justification (see review/justification_issues.csv)'
FROM justification_issue HAVING count(*) > 0;
CREATE TEMP TABLE keys AS SELECT DISTINCT vocabulary_id, ckey FROM src WHERE code IS NOT NULL;
ANALYZE cn;
ANALYZE keys;

ALTER TABLE cn ADD COLUMN is_new boolean, ADD COLUMN react boolean, ADD COLUMN std boolean;
UPDATE cn SET is_new = (concept_id IS NULL);
-- a deprecated concept loses its standard flag, so one that comes back gets the flag from its mappings again
UPDATE cn SET react = EXISTS (SELECT 1 FROM @delta.concept_delta d WHERE d.concept_id = cn.concept_id AND d.invalid_reason IS NOT NULL);
-- an existing Standard concept that the sheet now maps to another concept stops being Standard (listed in standard_status_changes.csv);
-- an existing non-Standard concept is never promoted
UPDATE cn SET std = CASE WHEN is_new OR react THEN NOT maps ELSE coalesce(old_flag = 'S', false) AND NOT maps END;

-- new ids: non-standard concepts count up from the bottom of the block and standard concepts count down from the top,
-- each continuing from the last id used on its side of id_split
CREATE TEMP TABLE id_base AS
SELECT r.id_start, r.id_end,
  coalesce(max(d.concept_id) FILTER (WHERE d.standard_concept IS DISTINCT FROM 'S' AND d.concept_id < s.split), r.id_start - 1) AS ns_last,
  coalesce(min(d.concept_id) FILTER (WHERE d.standard_concept = 'S' AND d.concept_id >= s.split), r.id_end - 100) AS s_last
FROM @delta.project r
CROSS JOIN (SELECT value::integer AS split FROM cfg WHERE ckey = 'id_split') s
LEFT JOIN @delta.concept_delta d ON d.project_id = r.project_id AND d.concept_id BETWEEN r.id_start AND r.id_end - 1
 AND d.concept_class_id NOT IN ('Vocabulary', 'Domain', 'Concept Class', 'Relationship')
WHERE r.project_id = @project GROUP BY r.id_start, r.id_end, s.split;
ANALYZE reserved;

WITH x AS (SELECT vocabulary_id, ckey, row_number() OVER (ORDER BY vocabulary_id, ckey) AS rn FROM cn WHERE is_new AND NOT std),
free AS (
  SELECT g AS concept_id, row_number() OVER (ORDER BY g) AS rn FROM id_base b,
    LATERAL generate_series(b.ns_last + 1,
      least(b.id_end - 1, b.ns_last + (SELECT count(*) FROM x) + (SELECT count(*) FROM reserved))::integer) g
  WHERE NOT EXISTS (SELECT 1 FROM reserved r WHERE r.concept_id = g))
UPDATE cn SET concept_id = free.concept_id
FROM x JOIN free USING (rn)
WHERE cn.vocabulary_id = x.vocabulary_id AND cn.ckey = x.ckey;
INSERT INTO reserved SELECT concept_id FROM cn WHERE is_new AND concept_id IS NOT NULL;

WITH x AS (SELECT vocabulary_id, ckey, row_number() OVER (ORDER BY vocabulary_id, ckey) AS rn FROM cn WHERE is_new AND std),
free AS (
  SELECT g AS concept_id, row_number() OVER (ORDER BY g DESC) AS rn FROM id_base b,
    LATERAL generate_series(b.s_last - 1,
      greatest(b.id_start, b.s_last - (SELECT count(*) FROM x) - (SELECT count(*) FROM reserved))::integer, -1) g
  WHERE NOT EXISTS (SELECT 1 FROM reserved r WHERE r.concept_id = g))
UPDATE cn SET concept_id = free.concept_id
FROM x JOIN free USING (rn)
WHERE cn.vocabulary_id = x.vocabulary_id AND cn.ckey = x.ckey;

-- the block is full when fewer than 100 ids are left between the two counts
INSERT INTO abort SELECT 'id block exhausted' FROM id_base b
WHERE least(b.s_last, (SELECT min(concept_id) FROM cn WHERE is_new AND std))
    - greatest(b.ns_last, (SELECT max(concept_id) FROM cn WHERE is_new AND NOT std)) <= 100
   OR EXISTS (SELECT 1 FROM cn WHERE concept_id IS NULL);
DELETE FROM cn WHERE concept_id IS NULL;

WITH x AS (INSERT INTO @delta.concept_delta
  SELECT @project, concept_id, name, domain_id, vocabulary_id, class_id, CASE WHEN std THEN 'S' END, code,
         current_date, '2099-12-31', NULL FROM cn WHERE is_new RETURNING 1)
INSERT INTO summary SELECT 'concepts inserted', count(*) FROM x;

WITH x AS (UPDATE @delta.concept_delta d SET concept_name = cn.name, valid_end_date = '2099-12-31',
    standard_concept = CASE WHEN d.invalid_reason IS NULL THEN d.standard_concept WHEN cn.std THEN 'S' END, invalid_reason = NULL
  FROM cn WHERE d.concept_id = cn.concept_id AND NOT cn.is_new
   AND (d.concept_name IS DISTINCT FROM cn.name OR d.invalid_reason IS NOT NULL) RETURNING 1)
INSERT INTO summary SELECT 'concepts updated or reactivated', count(*) FROM x;

WITH x AS (UPDATE @delta.concept_delta d SET standard_concept = NULL
  FROM cn WHERE d.project_id = @project AND d.concept_id = cn.concept_id AND NOT cn.is_new AND NOT cn.std
   AND d.standard_concept = 'S' AND d.invalid_reason IS NULL RETURNING 1)
INSERT INTO summary SELECT 'concepts no longer Standard (now mapped to another concept)', count(*) FROM x;

WITH x AS (UPDATE @delta.concept_delta d SET invalid_reason = 'D', standard_concept = NULL, valid_end_date = greatest(valid_start_date, current_date - 1)
  WHERE d.project_id = @project AND d.invalid_reason IS NULL AND d.domain_id <> 'Metadata'
    AND d.concept_id NOT IN (SELECT concept_id FROM cn WHERE concept_id IS NOT NULL)
    AND NOT EXISTS (SELECT 1 FROM keys k WHERE k.vocabulary_id = d.vocabulary_id AND k.ckey = upper(trim(d.concept_code)))
  RETURNING 1)
INSERT INTO summary SELECT 'concepts deprecated', count(*) FROM x;

-- relationships
CREATE TEMP TABLE want_rel AS
WITH e AS (SELECT cn.concept_id AS c, coalesce(s.target_id, tc.concept_id) AS t, s.rel_eff AS rel FROM src_ok s
  JOIN cn USING (vocabulary_id, ckey)
  LEFT JOIN cn tc ON s.tcode IS NOT NULL AND tc.vocabulary_id = s.tvocab AND tc.ckey = upper(s.tcode)
  WHERE s.rel_eff IS NOT NULL AND coalesce(s.target_id, tc.concept_id) IS NOT NULL)
SELECT c AS id1, t AS id2, rel AS rid FROM e
UNION SELECT e.t, e.c, r.reverse_relationship_id FROM e JOIN @views.relationship r ON r.relationship_id = e.rel
UNION SELECT concept_id, concept_id, 'Maps to' FROM cn WHERE std
UNION SELECT concept_id, concept_id, 'Mapped from' FROM cn WHERE std;

ANALYZE want_rel;
INSERT INTO summary SELECT 'rejected: target code not found', count(*) FROM src_ok s
WHERE s.tcode IS NOT NULL AND s.rel_eff IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM cn tc WHERE tc.vocabulary_id = s.tvocab AND tc.ckey = upper(s.tcode))
HAVING count(*) > 0;
WITH x AS (INSERT INTO @delta.concept_relationship_delta
  SELECT @project, id1, id2, rid, current_date, '2099-12-31', NULL FROM want_rel w
  WHERE NOT EXISTS (SELECT 1 FROM @delta.concept_relationship_delta r
    WHERE r.concept_id_1 = w.id1 AND r.concept_id_2 = w.id2 AND r.relationship_id = w.rid) RETURNING 1)
INSERT INTO summary SELECT 'relationships inserted', count(*) FROM x;

WITH x AS (UPDATE @delta.concept_relationship_delta r SET invalid_reason = NULL, valid_end_date = '2099-12-31'
  FROM want_rel w WHERE r.concept_id_1 = w.id1 AND r.concept_id_2 = w.id2 AND r.relationship_id = w.rid
    AND r.invalid_reason IS NOT NULL RETURNING 1)
INSERT INTO summary SELECT 'relationships reactivated', count(*) FROM x;

WITH x AS (UPDATE @delta.concept_relationship_delta r SET invalid_reason = 'D', valid_end_date = greatest(valid_start_date, current_date - 1)
  WHERE r.project_id = @project AND r.invalid_reason IS NULL
    AND NOT EXISTS (SELECT 1 FROM want_rel w WHERE w.id1 = r.concept_id_1 AND w.id2 = r.concept_id_2 AND w.rid = r.relationship_id)
    AND NOT EXISTS (SELECT 1 FROM @delta.concept_delta m WHERE m.project_id = @project AND m.domain_id = 'Metadata'
                      AND m.concept_id IN (r.concept_id_1, r.concept_id_2))
  RETURNING 1)
INSERT INTO summary SELECT 'relationships deprecated', count(*) FROM x;

-- source_to_concept_map
CREATE TEMP TABLE want_s2c AS
SELECT left(c.concept_code, 50) AS source_code, c.concept_id AS source_concept_id, c.vocabulary_id AS source_vocabulary_id,
       left(c.concept_name, 255) AS descr, r.concept_id_2 AS target_concept_id, t.vocabulary_id AS target_vocabulary_id
FROM @delta.concept_relationship_delta r
JOIN @delta.concept_delta c ON c.concept_id = r.concept_id_1
JOIN @views.concept t ON t.concept_id = r.concept_id_2
WHERE r.project_id = @project AND r.relationship_id IN ('Maps to', 'Maps to value') AND r.invalid_reason IS NULL;

ANALYZE want_s2c;
WITH x AS (INSERT INTO @delta.source_to_concept_map_delta
  SELECT @project, source_code, source_concept_id, source_vocabulary_id, descr, target_concept_id, target_vocabulary_id,
         current_date, '2099-12-31', NULL FROM want_s2c w
  WHERE NOT EXISTS (SELECT 1 FROM @delta.source_to_concept_map_delta m WHERE m.project_id = @project
    AND m.source_vocabulary_id = w.source_vocabulary_id AND m.source_code = w.source_code
    AND m.target_concept_id = w.target_concept_id AND m.invalid_reason IS NULL)
  ON CONFLICT DO NOTHING RETURNING 1)
INSERT INTO summary SELECT 'source_to_concept_map inserted', count(*) FROM x;

WITH x AS (UPDATE @delta.source_to_concept_map_delta m SET invalid_reason = 'D', valid_end_date = greatest(valid_start_date, current_date - 1)
  WHERE m.project_id = @project AND m.invalid_reason IS NULL
    AND NOT EXISTS (SELECT 1 FROM want_s2c w WHERE w.source_vocabulary_id = m.source_vocabulary_id AND w.source_code = m.source_code
      AND w.target_concept_id = m.target_concept_id) RETURNING 1)
INSERT INTO summary SELECT 'source_to_concept_map deprecated', count(*) FROM x;

-- synonyms
CREATE TEMP TABLE want_syn AS
SELECT DISTINCT cn.concept_id, left(trim(x), 1000) AS synonym FROM src_ok s JOIN cn USING (vocabulary_id, ckey),
  LATERAL regexp_split_to_table(s.synonym, '\s*\|\|\s*') AS x
WHERE s.synonym IS NOT NULL AND trim(x) NOT IN ('', '?');
INSERT INTO summary SELECT 'warning: synonyms truncated to 1000 characters', count(*) FROM src_ok s,
  LATERAL regexp_split_to_table(s.synonym, '\s*\|\|\s*') AS x WHERE length(trim(x)) > 1000 HAVING count(*) > 0;
WITH x AS (INSERT INTO @delta.concept_synonym_delta SELECT @project, concept_id, synonym, 4180186 FROM want_syn
  ON CONFLICT DO NOTHING RETURNING 1)
INSERT INTO summary SELECT 'synonyms inserted', count(*) FROM x;
WITH x AS (DELETE FROM @delta.concept_synonym_delta s
  WHERE s.project_id = @project AND s.language_concept_id = 4180186 AND s.concept_id IN (SELECT concept_id FROM cn)
    AND NOT EXISTS (SELECT 1 FROM want_syn w WHERE w.concept_id = s.concept_id AND w.synonym = s.concept_synonym_name)
  RETURNING 1)
INSERT INTO summary SELECT 'synonyms deleted', count(*) FROM x;

-- ancestors: custom standard concepts, their Is a paths (through core via concept_ancestor), and direct custom parents of core concepts
-- a concept that 'Is a' itself adds no ancestry; left in, it would inflate the levels of separation to the depth limit (check 24 still reports it)
CREATE TEMP TABLE pc AS
SELECT concept_id_1 AS child, concept_id_2 AS parent FROM @delta.concept_relationship_delta
WHERE project_id = @project AND relationship_id = 'Is a' AND invalid_reason IS NULL AND concept_id_1 <> concept_id_2;
CREATE TEMP TABLE custom AS SELECT concept_id FROM @delta.concept_delta WHERE project_id = @project;
-- a cycle among the project's own Is a edges would make the ancestor build run to its depth limit, so it stops the build here
INSERT INTO abort
WITH RECURSIVE reach (origin, node) AS (
  SELECT child, parent FROM pc
  UNION SELECT r.origin, pc.parent FROM reach r JOIN pc ON pc.child = r.node WHERE r.origin <> r.node)
SELECT 'Is a cycle through ' || count(DISTINCT origin) || ' project concepts (see validation 24_transitive_cycles)' FROM reach WHERE origin = node HAVING count(*) > 0;

CREATE TEMP TABLE up AS
WITH RECURSIVE up (c, x, mn, mx) AS (
  SELECT concept_id, concept_id, 0, 0 FROM @delta.concept_delta
   WHERE project_id = @project AND invalid_reason IS NULL AND domain_id <> 'Metadata'
    AND (standard_concept = 'S' OR concept_id IN (SELECT child FROM pc))
  UNION ALL SELECT up.c, pc.parent, up.mn + 1, up.mx + 1 FROM up JOIN pc ON pc.child = up.x WHERE up.mx < 30)
SELECT * FROM up;
CREATE TEMP TABLE up_core AS SELECT DISTINCT x FROM up WHERE x NOT IN (SELECT concept_id FROM custom);
CREATE TEMP TABLE core_anc AS SELECT ca.* FROM @core.concept_ancestor ca JOIN up_core ON ca.descendant_concept_id = up_core.x
  WHERE ca.ancestor_concept_id <> ca.descendant_concept_id;
CREATE TEMP TABLE want_anc AS
WITH allrows AS (
  SELECT x AS a, c AS d, mn, mx FROM up
  UNION ALL SELECT ca.ancestor_concept_id, up.c, up.mn + ca.min_levels_of_separation, up.mx + ca.max_levels_of_separation
    FROM up JOIN core_anc ca ON ca.descendant_concept_id = up.x
  UNION ALL SELECT up.x, pc.child, up.mn + 1, up.mx + 1 FROM up JOIN pc ON pc.parent = up.c
   WHERE pc.child NOT IN (SELECT concept_id FROM custom))
SELECT a AS ancestor_concept_id, d AS descendant_concept_id, min(mn) AS mn, max(mx) AS mx FROM allrows GROUP BY a, d;
ANALYZE want_anc;
WITH x AS (INSERT INTO @delta.concept_ancestor_delta
  SELECT @project, ancestor_concept_id, descendant_concept_id, mn, mx FROM want_anc w
  ON CONFLICT (ancestor_concept_id, descendant_concept_id) DO UPDATE
    SET min_levels_of_separation = EXCLUDED.min_levels_of_separation, max_levels_of_separation = EXCLUDED.max_levels_of_separation
  WHERE (@delta.concept_ancestor_delta.min_levels_of_separation, @delta.concept_ancestor_delta.max_levels_of_separation)
        IS DISTINCT FROM (EXCLUDED.min_levels_of_separation, EXCLUDED.max_levels_of_separation) RETURNING 1)
INSERT INTO summary SELECT 'ancestors inserted or updated', count(*) FROM x;
WITH x AS (DELETE FROM @delta.concept_ancestor_delta a WHERE a.project_id = @project AND NOT EXISTS (SELECT 1 FROM want_anc w
  WHERE w.ancestor_concept_id = a.ancestor_concept_id AND w.descendant_concept_id = a.descendant_concept_id) RETURNING 1)
INSERT INTO summary SELECT 'ancestors deleted', count(*) FROM x;

-- mapping metadata: new mappings are added and corrected author, reviewer, confidence, predicate and justification are applied
CREATE TEMP TABLE want_meta AS
SELECT DISTINCT ON (mcode) mcode, confidence, predicate, justification, author, reviewer, tool, tool_version
FROM (SELECT s.ord, s.author, s.reviewer, s.confidence, s.predicate, s.justification, s.tool, s.tool_version,
    concat(s.code, '|| - ||', s.vocabulary_id, '|| - ||', s.target_code, '|| - ||', s.target_vocabulary) AS mcode
  FROM src_ok s WHERE s.target_id IS NOT NULL) m
ORDER BY mcode, ord;
WITH x AS (INSERT INTO @delta.mapping_metadata_delta
  SELECT @project, (SELECT coalesce(max(mapping_concept_id), 0) FROM @delta.mapping_metadata_delta WHERE project_id = @project)
         + row_number() OVER (ORDER BY mcode), mcode, confidence, predicate, justification,
         (SELECT value FROM cfg WHERE ckey = 'provider'), NULL, author, NULL, reviewer, coalesce(tool, 'Google Sheet Workflow'), tool_version
  FROM want_meta w
  WHERE NOT EXISTS (SELECT 1 FROM @delta.mapping_metadata_delta d WHERE d.project_id = @project AND d.mapping_concept_code = w.mcode)
  RETURNING 1)
INSERT INTO summary SELECT 'mapping_metadata inserted', count(*) FROM x;
-- a value the sheet leaves blank does not erase one already published
WITH x AS (UPDATE @delta.mapping_metadata_delta d SET confidence = coalesce(w.confidence, d.confidence), predicate_id = coalesce(w.predicate, d.predicate_id),
    mapping_justification = coalesce(w.justification, d.mapping_justification), author_label = coalesce(w.author, d.author_label),
    reviewer_label = coalesce(w.reviewer, d.reviewer_label), mapping_tool = coalesce(w.tool, d.mapping_tool),
    mapping_tool_version = coalesce(w.tool_version, d.mapping_tool_version)
  FROM want_meta w WHERE d.project_id = @project AND d.mapping_concept_code = w.mcode
    AND (d.confidence, d.predicate_id, d.mapping_justification, d.author_label, d.reviewer_label, d.mapping_tool, d.mapping_tool_version)
      IS DISTINCT FROM (coalesce(w.confidence, d.confidence), coalesce(w.predicate, d.predicate_id), coalesce(w.justification, d.mapping_justification),
        coalesce(w.author, d.author_label), coalesce(w.reviewer, d.reviewer_label), coalesce(w.tool, d.mapping_tool), coalesce(w.tool_version, d.mapping_tool_version))
  RETURNING 1)
INSERT INTO summary SELECT 'mapping_metadata updated', count(*) FROM x;

-- what became of every input row (plain joins: a correlated lookup per row is far too slow on a large sheet)
ANALYZE cn;
ANALYZE old_rel;
CREATE TEMP TABLE row_tcn AS
SELECT s.ord, x.concept_id AS t FROM src s JOIN cn x ON s.tcode IS NOT NULL AND x.vocabulary_id = s.tvocab AND x.ckey = upper(s.tcode);
CREATE TEMP TABLE row_report AS
SELECT s.ord, s.src_file, s.src_row, s.code AS source_code, c.concept_id AS source_concept_id, s.rel_eff AS relationship_id,
  coalesce(s.target_id, tc.t) AS target_concept_id, s.author, s.reviewer, s.predicate, s.justification,
  CASE WHEN r.ord IS NOT NULL THEN 'rejected'
       WHEN ok.ord IS NULL THEN 'duplicate of an earlier row'
       WHEN c.concept_id IS NULL THEN 'rejected'
       WHEN s.rel_eff IS NULL AND lower(s.predicate) LIKE '%nomatch' THEN 'reviewed: no match'
       WHEN s.rel_eff IS NULL THEN 'defines a concept only'
       WHEN coalesce(s.target_id, tc.t) IS NULL THEN 'defines a concept; target code not found'
       WHEN o.concept_id_1 IS NOT NULL THEN 'supports an existing relationship'
       ELSE 'produces a new relationship' END AS disposition,
  CASE WHEN r.ord IS NOT NULL THEN r.reason
       WHEN ok.ord IS NOT NULL AND c.concept_id IS NULL THEN 'concept without domain' END AS reason
FROM src s
LEFT JOIN src_reject r ON r.ord = s.ord
LEFT JOIN src_ok ok ON ok.ord = s.ord
LEFT JOIN cn c ON c.vocabulary_id = s.vocabulary_id AND c.ckey = s.ckey
LEFT JOIN row_tcn tc ON tc.ord = s.ord
LEFT JOIN old_rel o ON o.concept_id_1 = c.concept_id AND o.concept_id_2 = coalesce(s.target_id, tc.t) AND o.relationship_id = s.rel_eff;

-- the version is the build date unless project.yml gives a source_version; the reference is the source_url when one is given
UPDATE @delta.vocabulary_delta d SET vocabulary_version = coalesce(v.version, current_date::text),
  vocabulary_reference = coalesce(v.reference, d.vocabulary_reference)
FROM vocabs v WHERE d.project_id = @project AND d.vocabulary_id = v.id;

-- guard against a bad or empty source wiping out the delta
INSERT INTO abort
SELECT 'build would deprecate ' || c.n || ' concepts and ' || r.n || ' relationships (limit ' || l.v || ' of existing)'
FROM (SELECT coalesce(sum(n), 0) AS n FROM summary WHERE step = 'concepts deprecated') c,
     (SELECT coalesce(sum(n), 0) AS n FROM summary WHERE step = 'relationships deprecated') r,
     (SELECT value::numeric AS v FROM cfg WHERE ckey = 'max_deprecate') l
WHERE c.n > l.v * (SELECT greatest(count(*), 1) FROM @delta.concept_delta WHERE project_id = @project)
   OR r.n > l.v * (SELECT greatest(count(*), 1) FROM @delta.concept_relationship_delta WHERE project_id = @project);
