-- Project concept 101 'Is a' core concept 11. The published core concept_ancestor puts 20 above 11 at 2 to 4 levels,
-- so 101 gets 20 at 3 to 5 levels. Check 29 must take those distances from concept_ancestor, not from the raw core Is a graph.
CREATE TEMP TABLE concept_delta (
  project_id text, concept_id integer, standard_concept text, domain_id text, invalid_reason text);
INSERT INTO concept_delta VALUES ('fixture', 101, 'S', 'Observation', NULL), ('other', 102, 'S', 'Observation', NULL);

CREATE TEMP TABLE concept_relationship_delta (
  project_id text, concept_id_1 integer, concept_id_2 integer, relationship_id text, invalid_reason text);
INSERT INTO concept_relationship_delta VALUES
  ('fixture', 101, 11, 'Is a', NULL), ('fixture', 101, 19, 'Is a', 'D'), ('other', 101, 19, 'Is a', NULL);

CREATE TEMP TABLE concept_ancestor (
  ancestor_concept_id integer, descendant_concept_id integer,
  min_levels_of_separation integer, max_levels_of_separation integer);
INSERT INTO concept_ancestor VALUES (11, 11, 0, 0), (20, 11, 2, 4), (20, 19, 1, 1);

CREATE TEMP TABLE concept_ancestor_delta (
  project_id text, ancestor_concept_id integer, descendant_concept_id integer,
  min_levels_of_separation integer, max_levels_of_separation integer);
INSERT INTO concept_ancestor_delta VALUES
  ('fixture', 101, 101, 0, 0), ('fixture', 11, 101, 1, 1), ('fixture', 20, 101, 3, 5),
  ('other', 19, 101, 1, 1);
