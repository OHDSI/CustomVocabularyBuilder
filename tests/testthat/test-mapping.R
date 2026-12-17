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

source("../../R/check_sheet.R")
check_text <- function(lines, p = list()) {
  f <- tempfile(fileext = ".csv"); writeLines(lines, f); check_sheet(f, "tab", p)
}

test_that("check_sheet accepts a clean workbook", {
  res <- check_text(c("source_code,source_description,source_domain,source_vocabulary_id,predicate_id,target_concept_id,relationship_id,confidence,mapping_justification",
                      "A1,Alpha,Drug,V,skos:exactMatch,123,Maps to,0.9,semapv:ManualMappingCuration", "A2,Beta,Drug,V,skos:noMatch,0,,1,"))
  expect_equal(sum(res$severity == "error"), 0)
})

test_that("a mapping row needs a SEMAPV justification", {
  res <- check_text(c("source_code,source_description,source_domain,predicate_id,target_concept_id,relationship_id,mapping_justification",
                      "A,Alpha,Drug,skos:exactMatch,1,Maps to,", "B,Beta,Drug,skos:exactMatch,1,Maps to,manual",
                      "C,Gamma,Drug,skos:exactMatch,1,Maps to,semapv:LexicalMatching", "D,Delta,Drug,skos:noMatch,0,,"))
  err <- res[res$severity == "error" & res$column == "mapping_justification", ]
  expect_equal(sort(err$row), c(2, 3))
})

test_that("check_sheet reports problems by sheet and row", {
  res <- check_text(c("source_code,source_description,source_domain,predicate_id,target_concept_id,confidence",
                      ",No code,Drug,,,",                                             # row 2
                      "B,,Drug,,,",                                                   # row 3
                      "C,Long domain,A domain name that is too long,,,",              # row 4
                      "D,Bad confidence,Drug,skos:exactMatch,5,1.5",                  # row 5
                      "E,No relationship,Drug,,7,",                                   # row 6
                      "F,Text target,Drug,skos:exactMatch,abc,",                      # row 7
                      "G,Unknown predicate,Drug,skos:sortOfMatch,8,"))                # row 8
  err <- res[res$severity == "error", ]
  expect_true(all(err$sheet == "tab"))
  has <- function(col, row) any(err$column == col & err$row == row)
  expect_true(has("source_code", 2))
  expect_true(has("source_description", 3))
  expect_true(has("source_domain", 4))
  expect_true(has("confidence", 5))
  expect_true(has("relationship_id", 6))
  expect_true(has("target_concept_id", 7))
  expect_true(has("predicate_id", 8))
})

test_that("check_sheet applies rename, flags alias conflicts and no-match targets", {
  res <- check_text(c("source_code,source_description,source_domain,source_domain_id,predicate_id,target_concept_id",
                      "A,Alpha,Environmental Feature,,,", "B,Beta,Drug,Measurement,,", "C,Gamma,Drug,,skos:noMatch,-1"),
                    p = list(rename = list(domain = list("Environmental Feature" = "Environment Feature"))))
  expect_false(any(res$column == "source_domain" & res$row == 2 & res$severity == "error"))
  expect_true(any(res$row == 3 & res$problem == "the same column is given under two names with different values"))
  expect_true(any(res$row == 4 & res$problem == "no match should have target_concept_id 0"))
})

test_that("concept classes and domains come from an inline list or a tab", {
  inline <- list(list(id = "A", name = "Class A"))
  expect_identical(resolve_defs(inline, "concept_classes"), inline)
  expect_null(resolve_defs(NULL, "domains"))

  tab <- tempfile(fileext = ".csv")
  writeLines(c("Concept_Class_ID,Concept_Class_Name,Notes", "Anatomic Group,Anatomic group,x", "Long Class Name Here,,y", ",,z"), tab)
  got <- resolve_defs(tab, "concept_classes", c("Long Class Name Here" = "Long Class"), tempfile(fileext = ".csv"))
  expect_equal(vapply(got, `[[`, "", "id"), c("Anatomic Group", "Long Class"))
  expect_equal(vapply(got, `[[`, "", "name"), c("Anatomic group", "Long Class Name Here"))

  writeLines(c("domain,note", "Environment Feature,x"), tab)
  got <- resolve_defs(tab, "domains", dest = tempfile(fileext = ".csv"))
  expect_equal(got[[1]], list(id = "Environment Feature", name = "Environment Feature"))

  writeLines(c("code,label", "a,b"), tab)
  expect_error(resolve_defs(tab, "domains", dest = tempfile(fileext = ".csv")), "no id column")
  expect_error(resolve_defs(c("a", "b"), "domains"), "list of")
})

test_that("vocabulary licence details are read, listed and written to Provenance", {
  p <- list(project_id = "demo", vocabularies = list(
    list(id = "TG263", name = "AAPM TG-263", license = " CC BY 4.0 ", license_url = "https://creativecommons.org/licenses/by/4.0/",
         rights_holder = "AAPM", source_url = "https://example.org/tg263", source_version = "2018"),
    list(id = "O3", name = "O3 Data Elements")))
  x <- vocab_license(p$vocabularies[[1]])
  expect_equal(x$license, "CC BY 4.0")
  expect_true(is.na(x$attribution))
  expect_equal(license_gaps(p), "O3")
  expect_equal(license_gaps(list(vocabulary = list(id = "W", name = "W", license = "MIT"))), character())
  expect_error(vocab_license(list(id = "X", license = c("a", "b"))), "single text value")

  d <- tempfile(); write_licenses(p, d)
  md <- readLines(file.path(d, "Provenance", "LICENSES.md"))
  expect_true("## TG263 (AAPM TG-263)" %in% md)
  expect_true("- **Rights holder:** AAPM" %in% md)
  expect_true("- **Licence:** not recorded" %in% md)
})
