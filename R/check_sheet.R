# Checks a project's mapping sheets before a build and reports each problem by sheet and row.
# Errors are things the build would skip or refuse; warnings are deviations from the mapping workbook format (#14) or likely mistakes.

# Columns of the mapping workbook format. `required` columns that are missing give a warning, except the two the build cannot do without.
workbook_columns <- c("source_system", "source_category", "source_vocabulary_id", "source_domain", "source_concept_class",
  "source_concept_id", "source_code", "source_description", "source_description_synonym", "predicate_id", "confidence",
  "target_concept_id", "target_concept_name", "target_vocabulary_id", "target_domain_id", "author_name", "author_orcid",
  "author_affiliation", "author_comment", "reviewer_name", "reviewer_orcid", "reviewer_affiliation", "reviewer_comment",
  "mapping_justification", "mapping_tool", "mapping_tool_version", "mapping_date")
workbook_optional <- c("source_category", "author_orcid", "author_affiliation", "author_comment", "reviewer_orcid",
  "reviewer_affiliation", "reviewer_comment", "mapping_tool", "mapping_tool_version")
# alternative names accepted for the workbook column names
workbook_alias <- c(source_code_set = "source_system", source_domain_id = "source_domain",
  source_concept_class_id = "source_concept_class", subject_id = "source_code", source_concept_code = "source_code",
  subject_label = "source_description", object_id = "target_concept_id", object_label = "target_concept_name",
  author_label = "author_name", reviewer_label = "reviewer_name", valid_start_date = "mapping_date",
  reviewer_comments = "reviewer_comment")
predicates <- c("exactmatch", "closematch", "broadmatch", "narrowmatch", "relatedmatch", "nomatch")
related_domains <- c("Procedure", "Condition", "Measurement", "Observation", "Device", "Visit")

# Reads one sheet keeping every row in place, so row numbers match the spreadsheet (the header is row 1).
read_sheet_raw <- function(f) {
  d <- utils::read.csv(f, colClasses = "character", na.strings = character(0), check.names = FALSE,
                       encoding = "UTF-8", blank.lines.skip = FALSE)
  n <- tolower(trimws(names(d)))
  names(d) <- ifelse(n %in% names(workbook_alias), workbook_alias[n], n)
  d
}

check_sheet <- function(files, labels = basename(files), p = list(), con = NULL, project = NULL) {
  out <- list()
  add <- function(sheet, row, column, severity, problem)
    if (length(row)) out[[length(out) + 1]] <<- data.frame(sheet = sheet, row = row, column = column, severity = severity,
                                                           problem = problem, stringsAsFactors = FALSE)
  rows <- list()
  for (k in seq_along(files)) {
    lab <- labels[k]
    d <- read_sheet_raw(files[k])
    if (!"source_code" %in% names(d)) add(lab, 1L, "source_code", "error", "no source_code column")
    if (!"source_description" %in% names(d)) add(lab, 1L, "source_description", "error", "no source_description column")
    miss <- setdiff(setdiff(workbook_columns, names(d)), workbook_optional)
    if (length(miss)) add(lab, 1L, paste(miss, collapse = ", "), "warning", "columns of the mapping workbook format are missing")
    # a column supplied under two names must not disagree
    for (nm in unique(names(d)[duplicated(names(d))])) {
      v <- as.matrix(d[names(d) == nm]); v[trimws(v) == ""] <- NA
      clash <- which(apply(v, 1, function(x) length(unique(x[!is.na(x)])) > 1))
      add(lab, clash + 1L, nm, "error", "the same column is given under two names with different values")
      d[[which(names(d) == nm)[1]]] <- apply(v, 1, function(x) if (all(is.na(x))) "" else x[!is.na(x)][1])
      d <- d[, !duplicated(names(d)), drop = FALSE]
    }
    d[setdiff(c(workbook_columns, "relationship_id"), names(d))] <- ""
    d[] <- lapply(d, function(x) trimws(x))
    if (!is.null(p$rename)) {
      d$source_domain <- rename_values(d$source_domain, p$rename$domain)
      d$source_concept_class <- rename_values(d$source_concept_class, p$rename$class)
    }
    d$row <- seq_len(nrow(d)) + 1L   # the header is row 1
    d$sheet <- lab
    d <- d[!apply(d[c(workbook_columns, "relationship_id")], 1, function(x) all(x == "")), , drop = FALSE]   # empty rows are ignored
    blank <- function(x) x == ""
    pred <- sub("^skos:", "", tolower(d$predicate_id))
    num <- grepl("^[1-9][0-9]*$", d$target_concept_id)   # a usable target concept id
    tgt <- num
    add(lab, d$row[blank(d$source_code)], "source_code", "error", "blank source code: the row is skipped")
    add(lab, d$row[blank(d$source_description)], "source_description", "error", "blank description: the row is skipped")
    add(lab, d$row[nchar(d$source_code) > 50], "source_code", "warning", "code longer than 50 characters: it is shortened with a hash suffix")
    add(lab, d$row[nchar(d$source_description) > 255], "source_description", "warning", "description longer than 255 characters: it is truncated")
    add(lab, d$row[nchar(d$source_domain) > 20], "source_domain", "error", "domain longer than 20 characters (use `rename:` or shorten it)")
    add(lab, d$row[nchar(d$source_concept_class) > 20], "source_concept_class", "error", "concept class longer than 20 characters (use `rename:` or shorten it)")
    add(lab, d$row[nchar(d$source_vocabulary_id) > 20], "source_vocabulary_id", "error", "vocabulary id longer than 20 characters")
    add(lab, d$row[!blank(d$source_concept_id) & !grepl("^[0-9]+$", d$source_concept_id)], "source_concept_id", "error", "source_concept_id is not a whole number")
    if (!is.null(p$id_start)) {
      id <- suppressWarnings(as.numeric(d$source_concept_id))
      add(lab, d$row[!is.na(id) & id != 0 & (id < p$id_start | id >= p$id_end)], "source_concept_id", "warning", "source_concept_id is outside the project's ID block: it is ignored and the concept is matched by code")
    }
    bad <- !blank(d$target_concept_id) & !grepl("^[0-9]+$", d$target_concept_id)
    add(lab, d$row[bad & pred != "nomatch"], "target_concept_id", "error", "target_concept_id is not a whole number (resolve identifiers to OMOP concept IDs)")
    add(lab, d$row[bad & pred == "nomatch"], "target_concept_id", "warning", "no match should have target_concept_id 0")
    conf <- suppressWarnings(as.numeric(d$confidence))
    add(lab, d$row[!blank(d$confidence) & (is.na(conf) | conf < 0 | conf > 1)], "confidence", "error", "confidence is not a number from 0 to 1")
    np <- !blank(d$predicate_id) & !pred %in% predicates
    add(lab, d$row[np & blank(d$relationship_id)], "predicate_id", "error", "predicate_id is not exact, close, broad, narrow, related or no match")
    add(lab, d$row[np & !blank(d$relationship_id)], "predicate_id", "warning", "predicate_id is not exact, close, broad, narrow, related or no match (relationship_id is used)")
    add(lab, d$row[tgt & blank(d$relationship_id) & !pred %in% setdiff(predicates, "nomatch")], "relationship_id", "error", "target given but no relationship_id or usable predicate: the row is skipped")
    add(lab, d$row[pred == "nomatch" & tgt], "target_concept_id", "error", "no match with a target: use 0 or leave the target blank")
    add(lab, d$row[blank(d$relationship_id) & pred == "relatedmatch" & tgt & !d$target_domain_id %in% related_domains & !blank(d$target_domain_id)],
        "predicate_id", "warning", "relatedMatch to a domain with no relationship rule: use relationship_id")
    has_tcode <- if ("target_concept_code" %in% names(d)) !blank(d$target_concept_code) else rep(FALSE, nrow(d))
    mapped <- tgt | has_tcode
    semapv <- grepl("^semapv:[A-Za-z]+$", d$mapping_justification)
    add(lab, d$row[mapped & blank(d$mapping_justification)], "mapping_justification", "error", "mapping_justification is blank: give a SEMAPV identifier such as semapv:ManualMappingCuration (the build stops)")
    add(lab, d$row[mapped & !blank(d$mapping_justification) & !semapv], "mapping_justification", "error", "mapping_justification is not a SEMAPV identifier such as semapv:ManualMappingCuration (the build stops)")
    add(lab, d$row[!mapped & !blank(d$mapping_justification) & !semapv], "mapping_justification", "warning", "mapping_justification is not a SEMAPV identifier")
    if (!"target_concept_code" %in% names(d)) d$target_concept_code <- ""
    rows[[k]] <- d[c(workbook_columns, "relationship_id", "target_concept_code", "row", "sheet")]
  }
  d <- do.call(rbind, rows)
  d <- d[d$source_code != "", , drop = FALSE]
  d$code <- toupper(d$source_code)
  key <- paste(d$source_vocabulary_id, d$code, d$relationship_id, d$target_concept_id, d$target_concept_code, sep = "\r")
  dup <- d[duplicated(key), ]
  for (s in unique(dup$sheet)) add(s, dup$row[dup$sheet == s], "source_code", "warning", "same code, relationship and target as an earlier row")
  for (ix in split(seq_len(nrow(d)), paste(d$source_vocabulary_id, d$code, sep = "\r"))) {
    if (length(ix) < 2) next
    sg <- d[ix, ]
    later <- seq_len(nrow(sg)) > 1
    desc <- sg$source_description[sg$source_description != ""]
    if (length(desc)) { x <- later & sg$source_description != "" & sg$source_description != desc[1]
      add(sg$sheet[x], sg$row[x], "source_description", "warning", "different description from the first row for this code: the first is used") }
    dom <- sg$source_domain[sg$source_domain != ""]
    if (length(dom)) { x <- later & sg$source_domain != "" & sg$source_domain != dom[1]
      add(sg$sheet[x], sg$row[x], "source_domain", "warning", "different domain from an earlier row for this code") }
    r <- tolower(sg$predicate_id)
    hier <- grepl("broadmatch|narrowmatch", r) | sg$relationship_id %in% c("Is a", "Subsumes")
    maps <- grepl("exactmatch|closematch", r) | sg$relationship_id %in% c("Maps to", "Maps to value")
    if (any(hier) && any(maps))
      add(sg$sheet[hier], sg$row[hier], "predicate_id", "warning", "broad/narrow row on a code that also has an exact/close mapping")
  }
  if (!is.null(con)) out <- c(out, list(check_sheet_db(con, d, p, project)))
  res <- if (length(out)) do.call(rbind, out) else data.frame(sheet = character(), row = integer(), column = character(), severity = character(), problem = character())
  res[order(res$sheet, res$row, res$column), ]
}

# Checks that need the vocabulary tables: targets, relationships, domains and classes.
check_sheet_db <- function(con, d, p, project) {
  out <- list()
  add <- function(sheet, row, column, severity, problem)
    if (length(row)) out[[length(out) + 1]] <<- data.frame(sheet = sheet, row = row, column = column, severity = severity, problem = problem, stringsAsFactors = FALSE)
  ids <- unique(d$target_concept_id[grepl("^[1-9][0-9]*$", d$target_concept_id)])
  found <- NULL
  for (chunk in split(ids, ceiling(seq_along(ids) / 5000)))
    found <- rbind(found, query(con, sprintf("SELECT concept_id, domain_id, standard_concept, invalid_reason FROM @core.concept WHERE concept_id IN (%1$s)
      UNION ALL SELECT concept_id, domain_id, standard_concept, invalid_reason FROM @delta.concept_delta WHERE concept_id IN (%1$s)", paste(chunk, collapse = ","))))
  if (is.null(found)) found <- data.frame(concept_id = character(), domain_id = character(), standard_concept = character(), invalid_reason = character())
  names(found) <- tolower(names(found))
  m <- match(d$target_concept_id, as.character(found$concept_id))
  has <- grepl("^[1-9][0-9]*$", d$target_concept_id)
  for (s in unique(d$sheet)) {
    i <- d$sheet == s
    add(s, d$row[i & has & is.na(m)], "target_concept_id", "error", "target concept not found in the vocabulary: the row is skipped")
    ok <- i & has & !is.na(m)
    add(s, d$row[ok][!found$standard_concept[m[ok]] %in% "S" & d$relationship_id[ok] %in% c("Maps to", "") ], "target_concept_id", "warning", "target is not a Standard concept")
    add(s, d$row[ok][!is.na(found$invalid_reason[m[ok]]) & found$invalid_reason[m[ok]] != ""], "target_concept_id", "warning", "target concept is no longer valid")
    dd <- ok & d$target_domain_id != "" & d$target_domain_id != found$domain_id[m]
    add(s, d$row[dd], "target_domain_id", "warning", "target_domain_id differs from the vocabulary's domain for that concept")
  }
  rel <- query(con, "SELECT relationship_id FROM @core.relationship UNION SELECT relationship_id FROM @delta.relationship_delta")[[1]]
  if (!is.null(p$relationships)) {
    rd <- tryCatch(utils::read.csv(p$relationships, colClasses = "character"), error = function(e) NULL)
    if (!is.null(rd)) rel <- c(rel, rd$relationship_id, rd$reverse_relationship_id)
  }
  for (s in unique(d$sheet)) {
    i <- d$sheet == s
    add(s, d$row[i & d$relationship_id != "" & !d$relationship_id %in% rel], "relationship_id", "error", "relationship_id does not exist in the vocabulary")
  }
  dom <- query(con, "SELECT domain_id FROM @core.domain UNION SELECT domain_id FROM @delta.domain_delta")[[1]]
  cls <- query(con, "SELECT concept_class_id FROM @core.concept_class UNION SELECT concept_class_id FROM @delta.concept_class_delta")[[1]]
  dom <- c(dom, vapply(p$domains, `[[`, "", "id"))
  cls <- c(cls, vapply(p$concept_classes, `[[`, "", "id"))
  for (s in unique(d$sheet)) {
    i <- d$sheet == s
    add(s, d$row[i & d$source_domain != "" & !d$source_domain %in% dom], "source_domain", "error", "domain does not exist in the vocabulary")
    add(s, d$row[i & d$source_concept_class != "" & !d$source_concept_class %in% cls], "source_concept_class", "error", "concept class does not exist in the vocabulary")
  }
  do.call(rbind, out)
}

# Prints the problems grouped by sheet and message, with example rows, and writes them all to a CSV.
report_sheet_check <- function(res, out = NULL) {
  if (!nrow(res)) cat("No problems found.\n")
  else {
    g <- split(res, paste(res$severity, res$sheet, res$problem, sep = "\r"))
    g <- g[order(vapply(g, function(x) x$severity[1] != "error", NA), vapply(g, function(x) x$sheet[1], ""), -vapply(g, nrow, 1L))]
    for (x in g)
      cat(sprintf("%-7s %s: %s (%d rows, e.g. %s)\n", toupper(x$severity[1]), x$sheet[1], x$problem[1], nrow(x),
                  paste(utils::head(x$row, 5), collapse = ", ")))
    cat(sprintf("\n%d errors and %d warnings in %d sheet(s)\n", sum(res$severity == "error"), sum(res$severity == "warning"), length(unique(res$sheet))))
  }
  if (!is.null(out)) { dir.create(dirname(out), showWarnings = FALSE, recursive = TRUE); utils::write.csv(res, out, row.names = FALSE); cat("Details:", out, "\n") }
  invisible(res)
}

# Downloads a project's sheets (or uses --file) and checks them.
check_project_sheets <- function(id, src = NULL, con = NULL) {
  p <- projects()[[id]]
  if (is.null(p)) stop("unknown project: ", id, call. = FALSE)
  src <- unlist(if (is.null(src)) p$sheet else src)
  if (is.null(src)) stop("project ", id, " has no sheet", call. = FALSE)
  dir <- file.path("release", id, "sheet_check")
  local <- mapply(snapshot, src, file.path(dir, sprintf("mapping_%02d.csv", seq_along(src))))
  labels <- ifelse(grepl("gid=", src), sprintf("sheet %d (gid %s)", seq_along(src), sub(".*gid=([0-9]+).*", "\\1", src)), sprintf("sheet %d", seq_along(src)))
  for (k in c("concept_classes", "domains"))
    p[[k]] <- resolve_defs(p[[k]], k, p$rename[[if (k == "domains") "domain" else "class"]], file.path(dir, paste0(k, ".csv")))
  res <- check_sheet(local, labels, p, con, id)
  report_sheet_check(res, file.path("release", id, "sheet_check.csv"))
  res
}
