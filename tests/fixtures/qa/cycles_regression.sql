WITH RECURSIVE
fixture(test_id, src, dst) AS (
    VALUES ('H01', 1, 2), ('H02', 1, 1), ('H03', 1, 2), ('H03', 2, 1), ('H04', 1, 2), ('H04', 2, 3), ('H04', 3, 1),
           ('H07', 1, 2), ('H07', 1, 3), ('H07', 2, 4), ('H07', 3, 4),
           ('H13', 1, 2), ('H13', 2, 3), ('H13', 3, 4), ('H13', 4, 2)),
reach(test_id, origin, node) AS (
    SELECT test_id, src, dst FROM fixture
    UNION
    SELECT r.test_id, r.origin, f.dst FROM reach r JOIN fixture f ON f.test_id = r.test_id AND f.src = r.node WHERE r.origin <> r.node),
detected AS (SELECT DISTINCT test_id FROM reach WHERE origin = node),
expected(test_id, has_cycle) AS (
    VALUES ('H01', false), ('H02', true), ('H03', true), ('H04', true), ('H07', false), ('H13', true))
SELECT e.test_id, e.has_cycle AS expected, (d.test_id IS NOT NULL) AS actual
FROM expected e LEFT JOIN detected d USING (test_id) ORDER BY e.test_id
