# Pass/fail picture of a build's validation checks: review/validation.svg (one row per check) and review/validation.md
# (counts, the picture and a table of the checks that need attention). `prev` is the validation.csv of the previous run in the
# same folder, if there was one, so each row also shows how its count moved.

status_style <- list(
  pass = list(fill = "#009E73", letter = "", label = "pass"),
  fail = list(fill = "#D55E00", letter = "F", label = "fail (F)"),
  warn = list(fill = "#E69F00", letter = "W", label = "warning (W)"),
  `did not finish` = list(fill = "#BBBBBB", letter = "X", label = "did not finish (X)"))

xml_escape <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE); x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE); gsub("\"", "&quot;", x, fixed = TRUE)
}

fmt_n <- function(n) formatC(n, format = "d", big.mark = ",")

# "+12", "-734", "new" or "" for each check, against the previous run
count_change <- function(res, prev) {
  if (is.null(prev) || !nrow(prev)) return(rep("", nrow(res)))
  old <- unname(setNames(as.integer(prev$violations), prev$check)[res$check])
  ifelse(is.na(old), "new", ifelse(res$violations == old, "", sprintf("%+d", res$violations - old)))
}

validation_svg <- function(res, title, change) {
  row_h <- 22; top <- 44; w <- 800
  bar_x <- 300; bar_w <- 260
  h <- top + nrow(res) * row_h + 44
  # rows on a log scale, so 3 and 3,000 are both visible
  scale <- log10(max(c(res$violations, 10)) + 1)
  out <- c(
    sprintf('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="sans-serif" font-size="11" role="img" aria-label="%s">',
            w, h, w, h, xml_escape(title)),
    sprintf('<rect width="%d" height="%d" fill="#ffffff"/>', w, h),
    sprintf('<text x="10" y="18" font-size="13" font-weight="bold" fill="#222222">%s</text>', xml_escape(title)),
    sprintf('<text x="34" y="%d" fill="#555555">check</text>', top - 8),
    sprintf('<text x="%d" y="%d" fill="#555555">rows found (log scale)</text>', bar_x, top - 8),
    sprintf('<text x="%d" y="%d" text-anchor="end" fill="#555555">since last run</text>', 700, top - 8),
    sprintf('<text x="%d" y="%d" text-anchor="end" fill="#555555">seconds</text>', w - 10, top - 8))
  for (i in seq_len(nrow(res))) {
    r <- res[i, ]; st <- status_style[[r$status]]; y <- top + (i - 1) * row_h
    tip <- sprintf("%s: %s, %s rows (%s). %s", r$check, toupper(r$status), fmt_n(r$violations), r$severity, r$description)
    bw <- if (r$violations > 0) max(2, bar_w * log10(r$violations + 1) / scale) else 0
    ch <- change[i]
    ch_col <- if (ch %in% c("", "new")) "#555555" else if (startsWith(ch, "-")) "#009E73" else "#D55E00"
    out <- c(out,
      if (i %% 2 == 0) sprintf('<rect x="4" y="%d" width="%d" height="%d" fill="#F4F4F4"/>', y, w - 8, row_h),
      sprintf('<g><title>%s</title>', xml_escape(tip)),
      sprintf('<rect x="10" y="%d" width="16" height="16" rx="2" fill="%s"/>', y + 3, st$fill),
      if (nzchar(st$letter)) sprintf('<text x="18" y="%d" text-anchor="middle" font-weight="bold" fill="#000000">%s</text>', y + 15, st$letter),
      sprintf('<text x="34" y="%d" fill="#222222">%s</text>', y + 15, xml_escape(r$check)),
      if (bw > 0) sprintf('<rect x="%d" y="%d" width="%.1f" height="12" rx="2" fill="%s"/>', bar_x, y + 5, bw, st$fill),
      sprintf('<text x="%.1f" y="%d" fill="#222222">%s</text>', bar_x + bw + 6, y + 15, if (r$violations > 0) fmt_n(r$violations) else ""),
      sprintf('<text x="700" y="%d" text-anchor="end" fill="%s">%s</text>', y + 15, ch_col, xml_escape(ch)),
      sprintf('<text x="%d" y="%d" text-anchor="end" fill="#555555">%s</text>', w - 10, y + 15, format(r$seconds, nsmall = 1)),
      '</g>')
  }
  ly <- top + nrow(res) * row_h + 18; lx <- 10
  for (s in status_style) {
    out <- c(out, sprintf('<rect x="%d" y="%d" width="12" height="12" rx="2" fill="%s"/><text x="%d" y="%d" fill="#222222">%s</text>',
                          lx, ly, s$fill, lx + 17, ly + 10, s$label))
    lx <- lx + 150
  }
  c(out, "</svg>")
}

write_validation_report <- function(res, dir, id, aborts = character(0), prev = NULL, dry_run = TRUE) {
  n <- table(factor(res$status, levels = names(status_style)))
  when <- format(Sys.time(), "%Y-%m-%d %H:%M UTC", tz = "UTC")
  title <- sprintf("%s %s, %s: %d of %d checks pass (fail %d, warning %d%s)", id, if (dry_run) "dry run" else "build", when,
                   n[["pass"]], nrow(res), n[["fail"]], n[["warn"]],
                   if (n[["did not finish"]] > 0) sprintf(", did not finish %d", n[["did not finish"]]) else "")
  change <- count_change(res, prev)
  writeLines(validation_svg(res, title, change), file.path(dir, "validation.svg"))

  todo <- res[res$status != "pass", ]
  todo <- todo[order(match(todo$status, c("did not finish", "fail", "warn")), -todo$violations), ]
  md <- c(sprintf("**%s**", title), "",
    if (length(aborts)) c("An apply would be refused:", "", paste0("- ", aborts), ""),
    "![Validation checks](validation.svg)", "",
    "| Status | Check | Rows | Since last run | Description | Rows found |",
    "|--------|-------|-----:|----------------|-------------|------------|",
    sprintf("| %s | %s | %s | %s | %s | %s |", toupper(todo$status), todo$check, fmt_n(todo$violations),
            change[match(todo$check, res$check)], gsub("|", "\\|", todo$description, fixed = TRUE),
            ifelse(nzchar(todo$evidence_file), sprintf("[%s](%s)", basename(todo$evidence_file), todo$evidence_file), "")),
    "", sprintf("<details><summary>%d checks pass</summary>", n[["pass"]]), "",
    paste(res$check[res$status == "pass"], collapse = ", "), "", "</details>")
  writeLines(md, file.path(dir, "validation.md"))
  writeLines(validation_summary_md(res, title, change, aborts, todo), file.path(dir, "validation_summary.md"))
  invisible(file.path(dir, c("validation.svg", "validation.md", "validation_summary.md")))
}

status_icon <- c(pass = "\U0001F7E2", fail = "\U0001F534", warn = "\U0001F7E0", `did not finish` = "\u26AA")

# a bar of block characters on the same log scale as the picture, in eighths of a character
text_bar <- function(n, scale, width = 20) {
  eighths <- ifelse(n > 0, pmax(1, round(8 * width * log10(n + 1) / scale)), 0)
  part <- c("", "\u258F", "\u258E", "\u258D", "\u258C", "\u258B", "\u258A", "\u2589")
  paste0(strrep("\u2588", eighths %/% 8), part[eighths %% 8 + 1])
}

# The same picture drawn in text, for the GitHub run page, which cannot show the SVG
validation_summary_md <- function(res, title, change, aborts, todo) {
  scale <- log10(max(c(res$violations, 10)) + 1)
  bar <- text_bar(res$violations, scale)
  c(sprintf("### %s", title), "",
    if (length(aborts)) c("An apply would be refused:", "", paste0("- ", aborts), ""),
    "| | Check | Rows found (log scale) | Rows | Since last run | Seconds |",
    "|---|-------|------------------------|-----:|---------------:|--------:|",
    sprintf("| %s | %s | %s | %s | %s | %s |", status_icon[res$status], res$check, ifelse(nzchar(bar), paste0("`", bar, "`"), ""),
            ifelse(res$violations > 0, fmt_n(res$violations), ""), change, format(res$seconds, nsmall = 1)),
    "", "\U0001F7E2 pass \u00B7 \U0001F534 fail \u00B7 \U0001F7E0 warning \u00B7 \u26AA did not finish", "",
    if (nrow(todo)) c(sprintf("<details><summary>What the %d failing and warning checks look for</summary>", nrow(todo)), "",
      "| Check | Description |", "|-------|-------------|",
      sprintf("| %s | %s |", todo$check, gsub("|", "\\|", todo$description, fixed = TRUE)), "",
      "The rows each check found are in the review download, under `validation/`.", "", "</details>"))
}
