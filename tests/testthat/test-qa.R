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
