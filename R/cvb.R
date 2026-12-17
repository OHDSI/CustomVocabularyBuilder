library(DatabaseConnector)

core_schema <- function() Sys.getenv("CVB_CORE", "vocabulary")
delta_schema <- function() Sys.getenv("CVB_SCHEMA", core_schema())

connect_db <- function() {
  jars <- Sys.getenv("DATABASECONNECTOR_JAR_FOLDER", file.path(path.expand("~"), ".cvb", "jdbc"))
  dir.create(jars, recursive = TRUE, showWarnings = FALSE)
  if (!length(list.files(jars, "postgres"))) downloadJdbcDrivers("postgresql", jars)
  ssl <- Sys.getenv("PGSSLMODE")
  connect(createConnectionDetails(
    dbms = "postgresql", pathToDriver = jars,
    server = paste0(Sys.getenv("PGHOST", "localhost"), "/", Sys.getenv("PGDATABASE", "postgres")),
    port = as.integer(Sys.getenv("PGPORT", "5432")), user = Sys.getenv("PGUSER", "postgres"),
    password = Sys.getenv("PGPASSWORD"), extraSettings = if (nzchar(ssl)) paste0("sslmode=", ssl)))
}

# Every statement gets the same parameters, and most use only some of them, so SqlRender's warning about an unused one is noise.
render <- function(sql, project = NULL) {
  if (is.null(project)) return(SqlRender::render(sql, warnOnMissingParameters = FALSE, core = core_schema(), delta = delta_schema()))
  stopifnot(grepl("^[a-z0-9_]+$", project))
  SqlRender::render(gsub("@views.", paste0("@delta.", project, "_"), sql, fixed = TRUE), warnOnMissingParameters = FALSE,
                    core = core_schema(), delta = delta_schema(), project = paste0("'", project, "'"))
}

run_script <- function(con, sql) executeSql(con, sql, progressBar = FALSE, reportOverallTime = FALSE)
# Runs each statement; one that takes longer than `slow` seconds is named in the log so a slow build can be traced.
jx <- function(con, sql, slow = 20) for (st in SqlRender::splitSql(sql)) {
  s <- rJava::.jcall(con@jConnection, "Ljava/sql/Statement;", "createStatement")
  t0 <- Sys.time()
  tryCatch(rJava::.jcall(s, "Z", "execute", st), finally = rJava::.jcall(s, "V", "close"))
  el <- as.numeric(Sys.time() - t0, units = "secs")
  if (el > slow) message(sprintf("[slow statement, %.0fs] %s", el, substr(gsub("\\s+", " ", st), 1, 110)))
}
jq <- function(con, sql) {
  s <- rJava::.jcall(con@jConnection, "Ljava/sql/Statement;", "createStatement")
  rs <- rJava::.jcall(s, "Ljava/sql/ResultSet;", "executeQuery", sql)
  on.exit(rJava::.jcall(s, "V", "close"))
  n <- rJava::.jcall(rJava::.jcall(rs, "Ljava/sql/ResultSetMetaData;", "getMetaData"), "I", "getColumnCount")
  md <- rJava::.jcall(rs, "Ljava/sql/ResultSetMetaData;", "getMetaData")
  out <- list()
  while (rJava::.jcall(rs, "Z", "next"))
    out[[length(out) + 1]] <- vapply(seq_len(n), function(i) { v <- rJava::.jcall(rs, "S", "getString", i); if (is.null(v)) NA_character_ else v }, "")
  m <- matrix(as.character(unlist(out)), ncol = n, byrow = TRUE)
  setNames(as.data.frame(m, stringsAsFactors = FALSE), vapply(seq_len(n), function(i) rJava::.jcall(md, "S", "getColumnLabel", i), ""))
}
in_txn <- function(con, f, commit = TRUE) {
  jc <- con@jConnection
  rJava::.jcall(jc, "V", "setAutoCommit", FALSE)
  on.exit(rJava::.jcall(jc, "V", "setAutoCommit", TRUE))
  tryCatch({ r <- f(); rJava::.jcall(jc, "V", if (commit) "commit" else "rollback"); r },
           error = function(e) { rJava::.jcall(jc, "V", "rollback"); stop(e) })
}

read_sql <- function(path) paste(readLines(path, warn = FALSE), collapse = "\n")
query <- function(con, sql, project = NULL) querySql(con, render(sql, project), snakeCaseToCamelCase = FALSE)
temp_table <- function(con, name, data)
  insertTable(con, tableName = name, data = data, tempTable = TRUE, dropTableIfExists = TRUE, createTable = TRUE,
              progressBar = FALSE, camelCaseToSnakeCase = FALSE)

projects <- function() {
  f <- Sys.glob("projects/*/project.yml")
  setNames(lapply(f, yaml::read_yaml), basename(dirname(f)))
}

init <- function(con) {
  run_script(con, render(read_sql("sql/schema.sql")))
  p <- projects()
  temp_table(con, "reg", data.frame(project_id = names(p), id_start = sapply(p, `[[`, "id_start"),
                                    id_end = sapply(p, `[[`, "id_end")))
  run_script(con, render("INSERT INTO @delta.project SELECT project_id, id_start, id_end FROM reg
                   ON CONFLICT (project_id) DO UPDATE SET id_start = EXCLUDED.id_start, id_end = EXCLUDED.id_end;"))
}

legacy_files <- c(concept_delta = "concept_delta.csv", concept_relationship_delta = "concept_relationship_delta.csv",
  concept_ancestor_delta = "concept_ancestor_delta.csv", concept_synonym_delta = "concept_synonym_delta.csv",
  vocabulary_delta = "vocabulary_delta.csv", domain_delta = "domain_delta.csv",
  concept_class_delta = "concept_class_delta.csv", relationship_delta = "relationship_delta.csv",
  source_to_concept_map_delta = "source_to_concept_map.csv", mapping_metadata_delta = "mapping_metadata.csv")

# Reads and stages a legacy CSV set; temp tables must be created before the transaction opens.
stage_legacy <- function(con, id, dir) {
  p <- projects()[[id]]
  data <- lapply(legacy_files, function(f) read.csv(file.path(dir, f), colClasses = "character", na.strings = "", check.names = FALSE))
  names(data$concept_class_delta) <- sub("^oncept_class_id$", "concept_class_id", names(data$concept_class_delta))
  rn <- p$rename
  data$concept_delta$domain_id <- rename_values(data$concept_delta$domain_id, rn$domain)
  data$concept_delta$concept_class_id <- rename_values(data$concept_delta$concept_class_id, rn$class)
  data$domain_delta$domain_id <- rename_values(data$domain_delta$domain_id, rn$domain)
  data$concept_class_delta$concept_class_id <- rename_values(data$concept_class_delta$concept_class_id, rn$class)
  k <- as.integer(data$vocabulary_delta$vocabulary_concept_id)
  data$vocabulary_delta <- data$vocabulary_delta[k >= p$id_start & k < p$id_end, ]
  for (t in names(data)) check_lengths(con, t, data[[t]])
  load <- read_sql("sql/load.sql")
  stmts <- lapply(names(data), function(t) {
    if (!nrow(data[[t]])) return(NULL)
    temp_table(con, paste0("stage_", t), data[[t]])
    query(con, gsub("@stage", paste0("stage_", t), gsub("@tbl", t, load, fixed = TRUE), fixed = TRUE), id)$stmt
  })
  list(rows = vapply(data, nrow, 1L), stmts = setNames(stmts, names(data)))
}

# Replaces the project's delta rows with the staged ones.
load_legacy <- function(con, id, staged) for (t in names(staged$rows)) {
  jx(con, render(sprintf("DELETE FROM @delta.%s WHERE project_id = @project", t), id))
  if (!is.null(staged$stmts[[t]])) jx(con, staged$stmts[[t]])
  message(sprintf("%-30s read %6d", t, staged$rows[[t]]))
}

import_legacy <- function(con, id, dir = projects()[[id]]$legacy_dir) {
  staged <- stage_legacy(con, id, dir)
  in_txn(con, function() load_legacy(con, id, staged))
}

# Indexes on the core vocabulary tables, which the Athena download comes without. They make the build and the checks much faster.
# Built CONCURRENTLY (readers are not blocked), so this runs outside a transaction and needs the table owner's rights. Safe to repeat.
create_indexes <- function(con) {
  for (st in strsplit(render(read_sql("sql/indexes.sql")), ";\\s*")[[1]]) if (nzchar(trimws(st))) {
    message(format(Sys.time(), "%H:%M:%S"), " ", substr(gsub("\\s+", " ", st), 1, 100))
    jx(con, st, slow = Inf)
  }
  message(format(Sys.time(), "%H:%M:%S"), " done")
}

refresh_views <- function(con, id) {
  run_script(con, paste0(query(con, read_sql("sql/views.sql"), id)$stmt, ";", collapse = "\n"))
}

validate <- function(con, id) {
  refresh_views(con, id)
  run_checks(con, id)
}

# Uses jq so the checks can run inside an open transaction; `out` saves the violating rows of each failed check.
run_checks <- function(con, id, out = NULL) {
  if (!is.null(out)) unlink(file.path(out, c("validation", "validation.csv")), recursive = TRUE)
  # each check has a time limit (CVB_CHECK_TIMEOUT seconds, default 900); a check that fails or runs out of time counts as failed, never as passed
  limit <- as.integer(Sys.getenv("CVB_CHECK_TIMEOUT", "900"))
  in_txn_now <- !rJava::.jcall(con@jConnection, "Z", "getAutoCommit")
  jx(con, sprintf("SET statement_timeout = '%ds'", limit))
  # the effective views put the project's delta rows beside the core tables, and with nested loops the planner scans the delta
  # tables once per row (minutes); hash joins take seconds
  jx(con, "SET enable_nestloop = off")
  on.exit({ jx(con, "RESET statement_timeout"); jx(con, "RESET enable_nestloop") }, add = TRUE)
  files <- sort(Sys.glob("sql/checks/*.sql"))
  files <- files[grepl(Sys.getenv("CVB_CHECKS", "."), basename(files))]   # CVB_CHECKS=regex runs only the matching checks
  res <- lapply(files, function(f) {
    sql <- read_sql(f)
    nm <- sub("\\.sql$", "", basename(f))
    sev <- sub("^-- (\\w+):.*", "\\1", sql)
    message(format(Sys.time(), "%H:%M:%S"), " check ", nm, " ...")
    t0 <- Sys.time()
    if (in_txn_now) jx(con, "SAVEPOINT cvb_check")
    err <- NULL
    d <- tryCatch(jq(con, render(sql, id)), error = function(e) { err <<- conditionMessage(e); NULL })
    if (!is.null(err)) {
      if (in_txn_now) jx(con, "ROLLBACK TO SAVEPOINT cvb_check")
      message("  check ", nm, " could not finish: ", substr(gsub("\\s+", " ", err), 1, 200))
      d <- data.frame(issue = paste("check did not finish:", substr(gsub("\\s+", " ", err), 1, 200)))
      sev <- "error"
    }
    if (in_txn_now) jx(con, "RELEASE SAVEPOINT cvb_check")
    list(row = data.frame(check = nm,
                          severity = sev,
                          violations = nrow(d),
                          seconds = round(as.numeric(Sys.time() - t0, units = "secs"), 1),
                          description = sub("^-- \\w+: ([^\n]*).*", "\\1", sql),
                          rule_id = nm, scope = "project",
                          status = if (!is.null(err)) "did not finish" else if (nrow(d) == 0) "pass" else if (sev == "error") "fail" else "warn",
                          affected_rows = nrow(d),
                          evidence_file = if (nrow(d) > 0) file.path("validation", paste0(nm, ".csv")) else ""),
         rows = d)
  })
  res_summary <- do.call(rbind, lapply(res, `[[`, "row"))
  for (r in res) if (nrow(r$rows) > 0) {
    cat("\n", r$row$check, " (", r$row$severity, "): ", r$row$description, "\n", sep = "")
    print(utils::head(r$rows, 5), row.names = FALSE)
  }
  cat("\n"); print(res_summary[, c("check", "severity", "violations", "seconds")], row.names = FALSE)
  if (!is.null(out)) {
    utils::write.csv(res_summary, file.path(out, "validation.csv"), row.names = FALSE)
    dir.create(file.path(out, "validation"), showWarnings = FALSE)
    for (r in res) if (nrow(r$rows) > 0)
      utils::write.csv(r$rows, file.path(out, "validation", paste0(r$row$check, ".csv")), row.names = FALSE, na = "")
  }
  res_summary
}

failed_checks <- function(res) res$check[res$severity == "error" & res$violations > 0]

export <- function(con, id, out = file.path("release", id)) {
  write_ontology(con, id, out)
  invisible(out)
}

canon <- c("source_code", "source_code_set", "source_domain", "source_vocabulary_id", "source_concept_class_id",
  "source_concept_id", "source_description", "source_description_synonym", "relationship_id", "predicate_id", "target_concept_id",
  "target_concept_code", "target_vocabulary_id",
  "confidence", "author_label", "reviewer_label", "mapping_justification", "mapping_tool", "mapping_tool_version")
alias <- c(source_domain_id = "source_domain", reviewer_name = "reviewer_label", author_name = "author_label",
           source_concept_code = "source_code", subject_id = "source_code", subject_label = "source_description",
           source_system = "source_code_set", source_concept_class = "source_concept_class_id",
           object_id = "target_concept_id", object_label = "target_concept_name")

# Columns that end up with the same name (e.g. `source_domain` and `source_domain_id`) are merged. A blank cell takes the
# other column's value, and two different values stop the build instead of one silently winning.
merge_aliases <- function(d, file = "") {
  for (nm in unique(names(d)[duplicated(names(d))])) {
    cols <- d[names(d) == nm]
    v <- as.matrix(cols); v[trimws(v) == ""] <- NA
    clash <- which(apply(v, 1, function(x) length(unique(x[!is.na(x)])) > 1))
    if (length(clash))
      stop(sprintf("%s: columns %s are both supplied as `%s` and disagree on row%s %s", basename(file),
                   paste(sQuote(unique(names(d)[names(d) == nm]), FALSE), collapse = " and "), nm,
                   if (length(clash) > 1) "s" else "", paste(utils::head(clash + 1L, 5), collapse = ", ")), call. = FALSE)
    d[[which(names(d) == nm)[1]]] <- apply(v, 1, function(x) if (all(is.na(x))) "" else x[!is.na(x)][1])
  }
  d[, !duplicated(names(d)), drop = FALSE]
}

read_mapping <- function(src, track = FALSE) {
  one <- function(f) {
    d <- read.csv(f, colClasses = "character", na.strings = character(0), check.names = FALSE, encoding = "UTF-8")
    n <- tolower(trimws(names(d)))
    n <- ifelse(n %in% names(alias), alias[n], n)
    names(d) <- n
    d <- merge_aliases(d, f)
    d[setdiff(canon, names(d))] <- NA_character_
    if (!track) return(d[canon])
    d$src_file <- basename(f); d$src_row <- seq_len(nrow(d)) + 1L   # spreadsheet row: the header is row 1
    d[c(canon, "src_file", "src_row")]
  }
  do.call(rbind, lapply(unlist(src), one))
}

rename_values <- function(x, map) if (is.null(map)) x else ifelse(x %in% names(map), unlist(map)[x], x)

check_lengths <- function(con, tbl, d) {
  lim <- query(con, sprintf("SELECT column_name, character_maximum_length AS n FROM information_schema.columns
    WHERE table_schema = '@delta' AND table_name = '%s' AND character_maximum_length IS NOT NULL", tbl))
  bad <- unlist(lapply(seq_len(nrow(lim)), function(i) {
    col <- lim$column_name[i]
    if (!col %in% names(d)) return(NULL)
    v <- unique(d[[col]][!is.na(d[[col]]) & nchar(d[[col]]) > lim$n[i]])
    if (length(v)) sprintf("%s.%s (max %s): %s", tbl, col, lim$n[i], paste(sQuote(v, FALSE), collapse = ", "))
  }))
  if (length(bad)) stop("values too long for the core column lengths; add a `rename:` entry in project.yml:\n  ", paste(bad, collapse = "\n  "), call. = FALSE)
}

# Saves an input exactly as received, so the build reads the same bytes that go into the candidate package.
snapshot <- function(src, dest) {
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  old <- options(timeout = max(600, getOption("timeout"))); on.exit(options(old))
  ok <- if (grepl("^https?://", src)) utils::download.file(src, dest, mode = "wb", quiet = TRUE) == 0
        else file.copy(src, dest, overwrite = TRUE)
  if (!ok) stop("could not read ", src, call. = FALSE)
  dest
}

# The project's delta tables as they stand in the open transaction, under the legacy Ontology/ file names.
write_ontology <- function(con, id, dir) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  copier <- rJava::.jcall(con@jConnection, "Lorg/postgresql/copy/CopyManager;", "getCopyAPI")
  for (t in names(legacy_files)) {
    cols <- jq(con, render(sprintf("SELECT string_agg(quote_ident(column_name), ',' ORDER BY ordinal_position) AS cols
      FROM information_schema.columns WHERE table_schema = '@delta' AND table_name = '%s' AND column_name <> 'project_id'", t)))$cols
    sql <- render(sprintf("COPY (SELECT %s FROM @delta.%s WHERE project_id = @project ORDER BY 1, 2, 3) TO STDOUT WITH (FORMAT csv, HEADER)",
                          cols, t), id)
    stream <- rJava::.jnew("java/io/FileOutputStream", path.expand(file.path(dir, legacy_files[[t]])))
    tryCatch(rJava::.jcall(copier, "J", "copyOut", sql, rJava::.jcast(stream, "java/io/OutputStream")),
             finally = rJava::.jcall(stream, "V", "close"))
  }
}

# Source and licence details a project may record on each vocabulary in project.yml (all optional).
license_fields <- c(license = "Licence", license_url = "Licence URL", rights_holder = "Rights holder", attribution = "Attribution",
                    source_url = "Source", source_version = "Source version", constraints = "Constraints on reuse")

vocab_list <- function(p) if (is.null(p$vocabularies)) list(p$vocabulary) else p$vocabularies

# One vocabulary's recorded details as a named list (NA where nothing is recorded).
vocab_license <- function(v) {
  out <- lapply(names(license_fields), function(f) {
    x <- v[[f]]
    if (is.null(x)) return(NA_character_)
    if (!is.character(x) || length(x) != 1) stop("`", f, "` of vocabulary ", v$id, " in project.yml must be a single text value", call. = FALSE)
    if (nzchar(trimws(x))) trimws(x) else NA_character_
  })
  c(list(vocabulary_id = v$id, vocabulary_name = if (is.null(v$name)) NA_character_ else v$name), setNames(out, names(license_fields)))
}

# Vocabularies with no licence recorded.
license_gaps <- function(p) {
  v <- lapply(vocab_list(p), vocab_license)
  vapply(Filter(function(x) is.na(x$license), v), `[[`, "", "vocabulary_id")
}

# Provenance/LICENSES.md: the recorded details of every vocabulary in the package.
write_licenses <- function(p, dir) {
  dir.create(file.path(dir, "Provenance"), recursive = TRUE, showWarnings = FALSE)
  one <- function(v) {
    x <- vocab_license(v)
    c(paste0("## ", x$vocabulary_id, if (!is.na(x$vocabulary_name)) paste0(" (", x$vocabulary_name, ")")), "",
      vapply(names(license_fields), function(f) paste0("- **", license_fields[[f]], ":** ", if (is.na(x[[f]])) "not recorded" else x[[f]]), ""), "")
  }
  writeLines(c(paste0("# Sources and licences: ", p$project_id), "",
               "Recorded in `project.yml`. A value that says \"not recorded\" has not been confirmed; check with the vocabulary's owner before reuse.", "",
               unlist(lapply(vocab_list(p), one))), file.path(dir, "Provenance", "LICENSES.md"))
}

write_manifest <- function(con, id, dir, sources, aborts, candidate = TRUE) {
  p <- projects()[[id]]
  commit <- Sys.getenv("GITHUB_SHA")
  if (!nzchar(commit)) commit <- tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)[1],
                                          error = function(e) NA_character_, warning = function(w) NA_character_)
  files <- function(sub) sort(list.files(file.path(dir, sub)))
  checksums <- function(sub) unname(tools::md5sum(file.path(dir, sub, files(sub))))
  now <- Sys.time()
  jsonlite::write_json(list(
    project = id,
    release = if (candidate) paste0(id, "-candidate-", format(now, "%Y%m%d-%H%M", tz = "UTC"))
              else if (nzchar(Sys.getenv("RELEASE_TAG"))) Sys.getenv("RELEASE_TAG") else paste0(id, "-", format(now, "%Y%m%d-%H%M", tz = "UTC")),
    status = if (candidate) "candidate from a dry run; not applied" else "release",
    created_utc = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    build_commit = commit,
    core_vocabulary_version = jq(con, render("SELECT vocabulary_version FROM @core.vocabulary WHERE vocabulary_id = 'None'"))$vocabulary_version[1],
    would_abort = as.list(aborts),
    vocabularies = lapply(vocab_list(p), vocab_license),
    license_not_recorded = as.list(license_gaps(p)),
    inputs = data.frame(file = file.path("Mappings", names(sources)), source = unname(sources),
                        md5 = unname(tools::md5sum(file.path(dir, "Mappings", names(sources))))),
    outputs = data.frame(file = c(file.path("Ontology", files("Ontology")), file.path("Provenance", files("Provenance"))),
                         md5 = c(checksums("Ontology"), checksums("Provenance")))
  ), file.path(dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, na = "null")
}

# A `concept_classes:` or `domains:` setting is a list of {id, name}, or the URL (or path) of a tab with one row per class or domain.
# A tab is saved to `dest` and read here; its ids go through `rename:` like the sheet's own values, and the columns may be named
# concept_class_id / concept_class_name (or class_id, class, id / name), domain_id / domain_name (or domain, id / name).
# With no name column, the id is the name.
resolve_defs <- function(spec, kind, rename = NULL, dest = NULL) {
  if (is.null(spec) || is.list(spec)) return(spec)
  if (!is.character(spec) || length(spec) != 1) stop("`", kind, "` in project.yml must be a list of {id, name} or one tab URL", call. = FALSE)
  d <- utils::read.csv(snapshot(spec, dest), colClasses = "character", na.strings = character(0), check.names = FALSE)
  names(d) <- tolower(trimws(names(d)))
  want <- if (kind == "concept_classes") c("concept_class_id", "class_id", "concept_class", "class", "id")
          else c("domain_id", "domain", "id")
  nm <- if (kind == "concept_classes") c("concept_class_name", "class_name", "name") else c("domain_name", "name")
  id_col <- intersect(want, names(d))[1]
  if (is.na(id_col)) stop("the ", kind, " tab has no id column (expected one of ", paste(want, collapse = ", "), "); it has: ",
                         paste(names(d), collapse = ", "), call. = FALSE)
  name_col <- intersect(nm, names(d))[1]
  ids <- trimws(d[[id_col]])
  names_ <- if (is.na(name_col)) ids else ifelse(nzchar(trimws(d[[name_col]])), trimws(d[[name_col]]), ids)
  keep <- nzchar(ids)
  ids <- rename_values(ids[keep], rename)
  Map(function(i, n) list(id = i, name = n), ids, names_[keep], USE.NAMES = FALSE)
}

# Concept classes and domains a project declares in project.yml (`concept_classes:` and `domains:`, each a list of {id, name}).
# The build creates the ones that exist neither in the core vocabulary nor in the project's delta, with concept ids from the project's block.
meta_defs <- function(con, p) {
  one <- function(kind, defs) {
    if (!length(defs)) return(NULL)
    ok <- vapply(defs, function(x) is.character(x$id) && nzchar(trimws(x$id)) && is.character(x$name) && nzchar(trimws(x$name)), NA)
    if (!all(ok)) stop("each `", kind, "` entry in project.yml needs a non-empty `id` and `name`", call. = FALSE)
    data.frame(kind = kind, id = trimws(vapply(defs, `[[`, "", "id")), name = trimws(vapply(defs, `[[`, "", "name")))
  }
  d <- rbind(one("class", p$concept_classes), one("domain", p$domains))
  if (is.null(d)) return(data.frame(ord = integer(), kind = character(), id = character(), name = character()))
  d <- d[!duplicated(d[c("kind", "id")]), ]
  d$ord <- seq_len(nrow(d))
  check_lengths(con, "concept_class_delta", data.frame(concept_class_id = d$id[d$kind == "class"], concept_class_name = d$name[d$kind == "class"]))
  check_lengths(con, "domain_delta", data.frame(domain_id = d$id[d$kind == "domain"], domain_name = d$name[d$kind == "domain"]))
  d[c("ord", "kind", "id", "name")]
}

# A prepared source is the files it was read from plus `run`, which changes the delta inside the build transaction.
prepare_sheet <- function(con, id, p, src, out, pkg, max_deprecate) {
  src <- unlist(src)
  sources <- setNames(src, sprintf("mapping_%02d.csv", seq_along(src)))
  if (!is.null(p$relationships)) sources <- c(sources, relationships.csv = p$relationships)
  local <- mapply(snapshot, sources, file.path(pkg, "Mappings", names(sources)))
  d <- read_mapping(local[seq_along(src)], track = TRUE)
  d$source_domain <- rename_values(d$source_domain, p$rename$domain)
  d$source_concept_class_id <- rename_values(d$source_concept_class_id, p$rename$class)
  utils::write.csv(d, file.path(out, "mapping_source.csv"), row.names = FALSE, na = "")
  d$ord <- seq_len(nrow(d))
  check_lengths(con, "concept_delta", data.frame(domain_id = d$source_domain, concept_class_id = d$source_concept_class_id,
                                                  vocabulary_id = d$source_vocabulary_id))
  refresh_views(con, id)
  vocabs <- vocab_list(p)
  vl <- lapply(vocabs, vocab_license)
  cfg <- c(vocabulary = vocabs[[1]]$id, provider = sub("/export.*", "", src[1]), max_deprecate = max_deprecate,
           force_vocabulary = isTRUE(p$force_vocabulary),
           id_split = if (is.null(p$id_split)) p$id_start + (p$id_end - p$id_start) %/% 2L else p$id_split)
  check_lengths(con, "vocabulary_delta", data.frame(vocabulary_reference = vapply(vl, `[[`, "", "source_url"),
                                                     vocabulary_version = vapply(vl, `[[`, "", "source_version")))
  temp_table(con, "vocabs", data.frame(ord = seq_along(vocabs), id = vapply(vocabs, `[[`, "", "id"), name = vapply(vocabs, `[[`, "", "name"),
                                       reference = vapply(vl, `[[`, "", "source_url"), version = vapply(vl, `[[`, "", "source_version")))
  rd <- if (is.null(p$relationships)) NULL else read.csv(local[["relationships.csv"]], colClasses = "character", na.strings = character(0), check.names = FALSE)
  if (is.null(rd)) executeSql(con, "DROP TABLE IF EXISTS rel_defs; CREATE TEMP TABLE rel_defs (relationship_id text, relationship_name text,
    is_hierarchical text, defines_ancestry text, reverse_relationship_id text)", progressBar = FALSE, reportOverallTime = FALSE)
  else temp_table(con, "rel_defs", rd[c("relationship_id", "relationship_name", "is_hierarchical", "defines_ancestry", "reverse_relationship_id")])
  temp_table(con, "cfg", data.frame(ckey = names(cfg), value = as.character(cfg)))
  for (k in c("concept_classes", "domains")) {
    if (is.character(p[[k]])) sources <- c(sources, setNames(p[[k]], paste0(k, ".csv")))
    p[[k]] <- resolve_defs(p[[k]], k, p$rename[[if (k == "domains") "domain" else "class"]], file.path(pkg, "Mappings", paste0(k, ".csv")))
  }
  temp_table(con, "meta_defs", meta_defs(con, p))
  cl <- if (is.null(p$classes)) c(none = "") else unlist(p$classes)
  temp_table(con, "class_map", data.frame(code_set = names(cl), class_id = unname(cl)))
  temp_table(con, "src_raw", d)
  list(sources = sources, run = function() jx(con, render(read_sql("sql/build.sql"), id)))
}

# For a project without a mapping sheet: its legacy_dir CSVs are the source of truth.
prepare_import <- function(con, id, p, pkg) {
  if (is.null(p$legacy_dir)) stop("project ", id, " has neither a sheet nor a legacy_dir", call. = FALSE)
  sources <- setNames(file.path(p$legacy_dir, legacy_files), legacy_files)
  mapply(snapshot, sources, file.path(pkg, "Mappings", names(sources)))
  staged <- stage_legacy(con, id, file.path(pkg, "Mappings"))
  refresh_views(con, id)
  list(sources = sources, run = function() {
    jx(con, render(read_sql("sql/import_before.sql"), id))
    load_legacy(con, id, staged)
    jx(con, render(read_sql("sql/import_after.sql"), id))
    for (t in names(staged$rows)) {
      n <- as.integer(jq(con, render(sprintf("SELECT count(*) AS n FROM @delta.%s WHERE project_id = @project", t), id))$n)
      if (staged$rows[[t]] > 0) jx(con, sprintf("INSERT INTO summary VALUES ('%s loaded', %d)", t, n))
      if (t == "concept_delta" && n < staged$rows[[t]])
        jx(con, sprintf("INSERT INTO abort VALUES ('%d concepts were not loaded: duplicate concept_id, possibly in another project')",
                        staged$rows[[t]] - n))
    }
  })
}

# Every input row with what became of it; the counts add up to the rows read.
write_row_report <- function(con, dir, also = NULL) {
  d <- jq(con, "SELECT ord, src_file, src_row, source_code, disposition, reason, source_concept_id, relationship_id, target_concept_id,
                       author, reviewer, predicate, justification FROM row_report ORDER BY ord")
  utils::write.csv(d, file.path(dir, "input_rows.csv"), row.names = FALSE, na = "")
  if (!is.null(also)) { dir.create(also, showWarnings = FALSE, recursive = TRUE); file.copy(file.path(dir, "input_rows.csv"), also, overwrite = TRUE) }
  n <- as.integer(jq(con, "SELECT count(*) AS n FROM src")$n)
  stopifnot(nrow(d) == n)
  tab <- table(paste0(d$disposition, ifelse(is.na(d$reason), "", paste0(" (", d$reason, ")"))))
  message(sprintf("input rows: %d read, all accounted for in review/input_rows.csv\n%s", n,
                  paste(sprintf("  %6d %s", as.integer(tab), names(tab)), collapse = "\n")))
}

build <- function(con, id, src = projects()[[id]]$sheet, dry_run = FALSE, max_deprecate = 0.1) {
  p <- projects()[[id]]
  if (is.null(p)) stop("unknown project: ", id, call. = FALSE)
  out <- file.path("release", id)
  pkg <- file.path(out, "package")
  unlink(pkg, recursive = TRUE)
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  t_start <- Sys.time()
  lap <- function(what) message(sprintf("[%5.0fs] %s", as.numeric(Sys.time() - t_start, units = "secs"), what))
  # the sheets carry no concept ids, so a sheet build without the published rows would number every concept afresh
  if (!is.null(src) && !is.null(p$legacy_dir) &&
      as.integer(jq(con, render("SELECT count(*) AS n FROM @delta.concept_delta WHERE project_id = @project", id))$n) == 0)
    stop("project ", id, " has a legacy_dir but no concepts in the database: run `bin/cvb import-legacy ", id,
         "` first, so concepts keep their published ids", call. = FALSE)
  prep <- if (is.null(src)) prepare_import(con, id, p, pkg) else prepare_sheet(con, id, p, src, out, pkg, max_deprecate)
  lap("inputs read and staged")
  sources <- prep$sources
  in_txn(con, function() {
    jx(con, render("SELECT pg_advisory_xact_lock(hashtext(@project))", id))
    prep$run()
    lap("build SQL done")
    aborts <- jq(con, "SELECT reason FROM abort")$reason
    if (length(aborts) && !dry_run) stop(paste(aborts, collapse = "; "), call. = FALSE)
    print(jq(con, "SELECT step, n FROM summary ORDER BY step"), row.names = FALSE)
    if (!is.null(src))
      print(utils::head(jq(con, "SELECT reason, ord, code FROM src_reject ORDER BY reason, ord"), 10), row.names = FALSE)
    rv <- file.path(out, "review"); dir.create(rv, showWarnings = FALSE)
    unlink(file.path(rv, "would_abort.txt"))
    for (f in sort(Sys.glob("sql/review/*.sql")))
      utils::write.csv(jq(con, render(read_sql(f), id)), file.path(rv, sub("sql$", "csv", basename(f))), row.names = FALSE, na = "")
    lap("review files written")
    if (!is.null(src)) write_row_report(con, rv, file.path(pkg, "Provenance"))
    prev <- if (file.exists(file.path(rv, "validation.csv"))) utils::read.csv(file.path(rv, "validation.csv"), stringsAsFactors = FALSE)
    res <- run_checks(con, id, rv)
    failed <- failed_checks(res)
    lap("validation checks done")
    if (length(failed)) aborts <- c(aborts, paste("validation failed:", paste(failed, collapse = ", ")))
    write_validation_report(res, rv, id, aborts, prev, dry_run)
    if (length(aborts) && !dry_run) stop(paste(aborts, collapse = "; "), call. = FALSE)
    if (length(aborts)) {
      writeLines(aborts, file.path(rv, "would_abort.txt"))
      message(paste("would abort:", aborts, collapse = "\n"))
    }
    gaps <- license_gaps(p)
    if (length(gaps)) message("warning: no licence recorded in project.yml for: ", paste(gaps, collapse = ", "))
    write_licenses(p, pkg)
    # the package is written from the open transaction, so a release holds exactly what is committed
    write_ontology(con, id, file.path(pkg, "Ontology"))
    # local file paths are reduced to their names so they are not published
    write_manifest(con, id, pkg, ifelse(grepl("^https?://", sources), sources, basename(sources)) |> setNames(names(sources)), aborts,
                   candidate = dry_run)
    if (dry_run) message("dry run: rolling back")
  }, commit = !dry_run)
}
