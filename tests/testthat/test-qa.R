source("../../R/cvb.R")

check_files <- Sys.glob("../../sql/checks/*.sql")

test_that("every check file starts with its severity and a description", {
  expect_gt(length(check_files), 20)
  for (f in check_files) expect_match(readLines(f, n = 1), "^-- (error|warning): .{10,}", info = basename(f))
})

test_that("checks only read project-owned delta rows through a project_id filter", {
  for (f in check_files) {
    sql <- paste(readLines(f), collapse = "\n")
    n_delta <- lengths(regmatches(sql, gregexpr("@delta\\.\\w+_delta", sql)))
    n_filter <- lengths(regmatches(sql, gregexpr("project_id = (@project|r\\.project_id)", sql)))
    expect_gte(n_filter, n_delta, label = basename(f))
  }
})

test_that("the cycle detection pattern finds cycles of any length and passes a diamond", {
  skip_if(Sys.getenv("PGPASSWORD") == "", "needs a database")
  con <- connect_db(); on.exit(disconnect(con))
  res <- DatabaseConnector::querySql(con, paste(readLines("../fixtures/qa/cycles_regression.sql"), collapse = "\n"), snakeCaseToCamelCase = FALSE)
  names(res) <- tolower(names(res))
  expect_equal(res$expected, res$actual)
})

test_that("the ancestor closure check uses the published core distances", {
  skip_if(Sys.getenv("PGPASSWORD") == "", "needs a database")
  con <- connect_db(); on.exit(disconnect(con))
  jx(con, read_sql("../fixtures/qa/core_ancestor_distances.sql"))
  check29 <- SqlRender::render(read_sql("../../sql/checks/29_ancestor_closure.sql"), warnOnMissingParameters = FALSE,
                               core = "pg_temp", delta = "pg_temp", project = "'fixture'")
  expect_equal(nrow(jq(con, check29)), 0)

  jx(con, "UPDATE concept_ancestor_delta SET max_levels_of_separation = 9 WHERE ancestor_concept_id = 20;
    DELETE FROM concept_ancestor_delta WHERE ancestor_concept_id = 11;
    INSERT INTO concept_ancestor_delta VALUES ('fixture', 30, 101, 2, 2)")
  expect_setequal(jq(con, check29)$issue, c("missing ancestor row", "wrong separation", "ancestor row without a path"))
})
