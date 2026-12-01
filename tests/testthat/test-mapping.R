source("../../R/cvb.R")

test_that("read_mapping normalises headers and fills missing columns", {
  f <- tempfile(fileext = ".csv")
  writeLines(c("source_code, source_domain_id,reviewer_name", "A,Drug,Jo"), f)
  d <- read_mapping(f)
  expect_named(d, canon)
  expect_equal(d$source_domain, "Drug")
  expect_equal(d$reviewer_label, "Jo")
  expect_true(is.na(d$predicate_id))
})

test_that("render substitutes core schema and project", {
  Sys.setenv(CVB_CORE = "core")
  expect_equal(render("@core.concept"), "core.concept")
})

test_that("read_mapping accepts the workbook column names", {
  f <- tempfile(fileext = ".csv")
  writeLines(c("subject_id,subject_label,source_system,source_concept_class,object_id,author_name",
               "A1,Alpha,DICOM,Attribute,123,Jo"), f)
  d <- read_mapping(f)
  expect_equal(d$source_code, "A1")
  expect_equal(d$source_description, "Alpha")
  expect_equal(d$source_code_set, "DICOM")
  expect_equal(d$source_concept_class_id, "Attribute")
  expect_equal(d$target_concept_id, "123")
  expect_equal(d$author_label, "Jo")
})

test_that("read_mapping merges a column supplied under two names", {
  f <- tempfile(fileext = ".csv")
  writeLines(c("source_code,source_domain,source_domain_id", "A,Drug,", "B,,Measurement", "C,Drug,Drug"), f)
  expect_equal(read_mapping(f)$source_domain, c("Drug", "Measurement", "Drug"))
})

test_that("read_mapping stops when two names for one column disagree", {
  f <- tempfile(fileext = ".csv")
  writeLines(c("source_code,source_domain,source_domain_id", "A,Drug,Measurement"), f)
  expect_error(read_mapping(f), "disagree on row 2")
})
