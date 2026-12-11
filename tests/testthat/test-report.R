source("../../R/report.R")

test_that("the validation report draws one row per check and counts changes against the previous run", {
  res <- data.frame(check = c("01_a", "02_b", "03_c", "04_d"), severity = c("error", "error", "warning", "error"),
                    violations = c(0L, 5L, 3L, 1L), seconds = c(1, 2.5, 3, 900), description = c("a", "b & <c>", "c", "d"),
                    status = c("pass", "fail", "warn", "did not finish"),
                    evidence_file = c("", "validation/02_b.csv", "validation/03_c.csv", "validation/04_d.csv"), stringsAsFactors = FALSE)
  prev <- data.frame(check = c("01_a", "02_b"), violations = c(0L, 9L))
  expect_equal(count_change(res, prev), c("", "-4", "new", "new"))
  dir <- tempfile(); dir.create(dir)
  write_validation_report(res, dir, "demo", aborts = "validation failed: 02_b", prev = prev)
  svg <- paste(readLines(file.path(dir, "validation.svg")), collapse = "\n")
  expect_equal(lengths(regmatches(svg, gregexpr("<g><title>", svg))), 4)
  expect_match(svg, "b &amp; &lt;c&gt;", fixed = TRUE)
  md <- readLines(file.path(dir, "validation.md"))
  expect_match(md[1], "1 of 4 checks pass", fixed = TRUE)
  expect_true(any(grepl("^\\| FAIL \\| 02_b \\| 5 \\| -4 \\|", md)))
  sm <- readLines(file.path(dir, "validation_summary.md"), encoding = "UTF-8")
  expect_equal(sum(grepl("^\\| \\S+ \\| 0[1-4]_", sm)), 4)
  expect_equal(text_bar(c(0, 9), scale = 1, width = 2), c("", strrep("\u2588", 2)))
})
