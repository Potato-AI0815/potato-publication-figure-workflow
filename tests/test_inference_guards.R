#!/usr/bin/env Rscript
## test_inference_guards.R — 推断护栏回归测试（独立 source、真实文件解析、自测）
## 覆盖:
##   G0  被测库独立 source 成功
##   G1  n_by_group 逐项具名有限正整数（1.25/Inf/0/负数/非数值/空列表/标量/缺名/重名）
##   G2  flat YAML 重复 key 不得静默覆盖（顶层/父键下/标量-父键冲突/无名行/列表语法）
##   G3  paired ↔ test 显式矛盾（unpaired t-test 不误杀、非标准模型名兼容、中英文标记）
##   G4  伪重复精确词表扩展（pixel/nucleus/像素/视野/细胞/核/ROI；合法单元不误杀）
##   G5  既有行为回归（合法 descriptive、LOCKED/DRAFT mission、spine、provider contracts）
## 所有文件级用例落真实临时文件并走 validate_artifact 完整链
## （FILE EXISTS -> PARSE -> SCHEMA -> SEMANTIC -> ACCEPT），不依赖任何外部仓库。
## 退出码: 0 = 全部通过, 1 = 有失败。
## 用法: Rscript tests/test_inference_guards.R [workflow_root]

args <- commandArgs(trailingOnly = TRUE)
file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
root <- if (length(args)) {
  normalizePath(args[1], mustWork = TRUE)
} else if (length(file_arg)) {
  normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE)
} else {
  normalizePath(getwd(), mustWork = TRUE)
}
source(file.path(root, "scripts", "lib", "orchestrator_core.R"), encoding = "UTF-8")

pass <- 0L; fail <- 0L; failures <- character()
check <- function(name, cond, detail = "") {
  if (isTRUE(cond)) { pass <<- pass + 1L; cat(sprintf("  [PASS] %s\n", name)) }
  else { fail <<- fail + 1L; failures <<- c(failures, sprintf("%s: %s", name, detail)); cat(sprintf("  [FAIL] %s  %s\n", name, detail)) }
}

## 真实临时文件 -> 完整验证链
validate_yaml <- function(lines, kind) {
  tf <- tempfile(fileext = ".yaml")
  on.exit(unlink(tf), add = TRUE)
  writeLines(lines, tf, useBytes = TRUE)
  validate_artifact(tf, kind)
}
expect_status <- function(name, lines, kind, status, detail_grepl = NULL) {
  r <- validate_yaml(lines, kind)
  ok <- identical(r$status, status) &&
    (is.null(detail_grepl) || isTRUE(grepl(detail_grepl, r$detail %||% "")))
  check(name, ok, sprintf("got %s | %s", r$status, r$detail %||% ""))
}

## statistics_contract 行构造器
stats_lines <- function(paired = "false", test = "log-rank", dvi = "inferential",
                        nbg = c("n_by_group:", "  A: 30", "  B: 30"),
                        unit = "patient", status = "PASS") {
  c("biological_unit: patient",
    sprintf("statistical_unit: %s", unit),
    "group_definition: A vs B",
    sprintf("paired: %s", paired),
    sprintf("test: %s", test),
    sprintf("descriptive_vs_inferential: %s", dvi),
    sprintf("status: %s", status),
    nbg)
}
## figure_mission 行构造器
mission_lines <- function(unit = "patient", status = "LOCKED") {
  c("figure_id: f1",
    "central_claim: X alters Y.",
    "evidence_role: primary",
    "biological_unit: mouse",
    sprintf("statistical_unit: %s", unit),
    "primary_contrast: A vs B",
    sprintf("status: %s", status))
}

## ---------- G0: 独立 source ----------
cat("=== G0: independent source ===\n")
check("G0 被测库函数就位",
      all(vapply(c("validate_artifact", "schema_check", "semantic_check",
                   "read_flat_yaml", "validate_n_by_group", "test_pairing_signal"),
                 exists, logical(1))))

## ---------- G1: n_by_group 逐项具名有限正整数 ----------
cat("=== G1: n_by_group named finite positive integers ===\n")
expect_status("G1a 合法 n_by_group -> ACCEPT",
              stats_lines(), "statistics_contract", "ACCEPT")
expect_status("G1b 1.25 -> SEMANTIC_FAIL（非整数）",
              stats_lines(nbg = c("n_by_group:", "  A: 1.25", "  B: 30")),
              "statistics_contract", "SEMANTIC_FAIL", "positive integer")
expect_status("G1c Inf -> SEMANTIC_FAIL（非有限）",
              stats_lines(nbg = c("n_by_group:", "  A: Inf", "  B: 30")),
              "statistics_contract", "SEMANTIC_FAIL", "not finite")
expect_status("G1d 0 -> SEMANTIC_FAIL",
              stats_lines(nbg = c("n_by_group:", "  A: 0", "  B: 30")),
              "statistics_contract", "SEMANTIC_FAIL", "must be >= 1")
expect_status("G1e 负数 -> SEMANTIC_FAIL",
              stats_lines(nbg = c("n_by_group:", "  A: -3", "  B: 30")),
              "statistics_contract", "SEMANTIC_FAIL", "must be >= 1")
expect_status("G1f 非数值 -> SEMANTIC_FAIL",
              stats_lines(nbg = c("n_by_group:", "  A: abc", "  B: 30")),
              "statistics_contract", "SEMANTIC_FAIL", "not numeric")
expect_status("G1g 空列表（只有父键无子项）-> SEMANTIC_FAIL",
              stats_lines(nbg = "n_by_group:"),
              "statistics_contract", "SEMANTIC_FAIL", "n_by_group")
expect_status("G1h 标量而非列表 -> SEMANTIC_FAIL",
              stats_lines(nbg = "n_by_group: 30"),
              "statistics_contract", "SEMANTIC_FAIL", "n_by_group")
expect_status("G1i descriptive 无 n_by_group -> ACCEPT（合法描述性兼容）",
              stats_lines(dvi = "descriptive", nbg = character()),
              "statistics_contract", "ACCEPT")
## 防御层：绕过解析器直接构造时，缺名/重名同样被 semantic 挡住
mk_direct <- function(nbg) {
  semantic_check(list(biological_unit = "patient", statistical_unit = "patient",
                      group_definition = "A vs B", paired = "false", test = "log-rank",
                      descriptive_vs_inferential = "inferential", status = "PASS",
                      n_by_group = nbg), "statistics_contract")
}
r_dup <- mk_direct(list(A = "30", A = "40"))
check("G1j 直接构造重名 -> SEMANTIC_FAIL",
      !is.null(r_dup) && grepl("duplicate", r_dup), r_dup %||% "NULL")
r_noname <- mk_direct(list("30", "40"))
check("G1k 直接构造缺名 -> SEMANTIC_FAIL",
      !is.null(r_noname) && grepl("named", r_noname), r_noname %||% "NULL")

check("reject nested n_by_group", !is.null(validate_n_by_group(list(A = list(2, 3)))))
check("reject duplicate trimmed group names", !is.null(validate_n_by_group(list(A = 2, " A" = 3))))
check("signed rank uses pairs", isTRUE(test_pairing_signal("Wilcoxon signed-rank")))
check("rank sum uses separate groups", identical(FALSE, test_pairing_signal("Wilcoxon rank-sum")))
## ---------- G2: flat YAML 重复 key 不得静默覆盖 ----------
cat("=== G2: flat YAML duplicate keys ===\n")
expect_status("G2a 顶层重复 key -> PARSE_FAIL",
              c("biological_unit: patient",
                "statistical_unit: patient",
                "statistical_unit: cell",
                "group_definition: A vs B", "paired: false", "test: log-rank",
                "descriptive_vs_inferential: descriptive", "status: PASS"),
              "statistics_contract", "PARSE_FAIL", "duplicate key")
expect_status("G2b 父键下重复子键 -> PARSE_FAIL",
              stats_lines(nbg = c("n_by_group:", "  A: 30", "  A: 40")),
              "statistics_contract", "PARSE_FAIL", "duplicate key")
expect_status("G2c 标量后又作父键 -> PARSE_FAIL",
              c(stats_lines(nbg = character()), "n_by_group: 30", "n_by_group:", "  A: 30"),
              "statistics_contract", "PARSE_FAIL", "duplicate key")
expect_status("G2d 父键后又作标量 -> PARSE_FAIL",
              c(stats_lines(nbg = c("n_by_group:", "  A: 30")), "n_by_group: 5"),
              "statistics_contract", "PARSE_FAIL", "duplicate key")
expect_status("G2e 无名行（缺名）-> PARSE_FAIL",
              stats_lines(nbg = c("n_by_group:", "  A: 30", "  25")),
              "statistics_contract", "PARSE_FAIL", "unparseable line")
expect_status("G2f YAML 列表语法 -> PARSE_FAIL",
              stats_lines(nbg = c("n_by_group:", "  - 30", "  - 40")),
              "statistics_contract", "PARSE_FAIL", "unparseable line")

## ---------- G3: paired ↔ test 显式矛盾 ----------
cat("=== G3: paired/test explicit contradiction ===\n")
expect_status("G3a paired=true + unpaired t-test -> SEMANTIC_FAIL",
              stats_lines(paired = "true", test = "unpaired t-test"),
              "statistics_contract", "SEMANTIC_FAIL", "contradicts")
expect_status("G3b paired=false + paired t-test -> SEMANTIC_FAIL",
              stats_lines(paired = "false", test = "paired t-test"),
              "statistics_contract", "SEMANTIC_FAIL", "contradicts")
expect_status("G3c paired=false + unpaired t-test -> ACCEPT（不误杀）",
              stats_lines(paired = "false", test = "unpaired t-test"),
              "statistics_contract", "ACCEPT")
expect_status("G3d paired=true + paired t-test -> ACCEPT",
              stats_lines(paired = "true", test = "paired t-test"),
              "statistics_contract", "ACCEPT")
expect_status("G3e paired=true + Student's unpaired t-test -> SEMANTIC_FAIL",
              stats_lines(paired = "true", test = "Student's unpaired t-test"),
              "statistics_contract", "SEMANTIC_FAIL", "contradicts")
expect_status("G3f paired=true + independent samples t-test -> SEMANTIC_FAIL",
              stats_lines(paired = "true", test = "independent samples t-test"),
              "statistics_contract", "SEMANTIC_FAIL", "contradicts")
expect_status("G3g paired=false + independent samples t-test -> ACCEPT（不误杀）",
              stats_lines(paired = "false", test = "independent samples t-test"),
              "statistics_contract", "ACCEPT")
expect_status("G3h paired=true + 非配对t检验 -> SEMANTIC_FAIL",
              stats_lines(paired = "true", test = "非配对t检验"),
              "statistics_contract", "SEMANTIC_FAIL", "contradicts")
expect_status("G3i paired=false + 配对t检验 -> SEMANTIC_FAIL",
              stats_lines(paired = "false", test = "配对t检验"),
              "statistics_contract", "SEMANTIC_FAIL", "contradicts")
expect_status("G3j paired=true + 配对t检验 -> ACCEPT",
              stats_lines(paired = "true", test = "配对t检验"),
              "statistics_contract", "ACCEPT")
expect_status("G3k paired=false + 非配对t检验 -> ACCEPT（不误杀）",
              stats_lines(paired = "false", test = "非配对t检验"),
              "statistics_contract", "ACCEPT")
expect_status("G3l 标记同时出现 -> 不自动判定（ACCEPT）",
              stats_lines(paired = "true", test = "paired vs unpaired comparison"),
              "statistics_contract", "ACCEPT")
for (tm in c("log-rank", "Cox proportional hazards", "GEE with exchangeable correlation",
             "lab_in_house_test_v2")) {
  expect_status(sprintf("G3m 非标准模型名 '%s' -> ACCEPT（兼容）", tm),
                stats_lines(paired = "true", test = tm),
                "statistics_contract", "ACCEPT")
}
expect_status("G3n descriptive + 非标准名 -> ACCEPT（合法描述性兼容）",
              stats_lines(paired = "false", test = "mean +/- SD", dvi = "descriptive",
                          nbg = character()),
              "statistics_contract", "ACCEPT")

## ---------- G4: 伪重复精确词表（中英文扩展）----------
cat("=== G4: pseudoreplication exact word list ===\n")
for (u in c("pixel", "pixels", "nucleus", "nuclei", "ROI", "roi",
            "像素", "视野", "细胞", "核", "细胞核")) {
  expect_status(sprintf("G4a mission unit=%s -> SEMANTIC_FAIL", u),
                mission_lines(u), "figure_mission", "SEMANTIC_FAIL", "pseudoreplication")
  expect_status(sprintf("G4b statistics unit=%s -> SEMANTIC_FAIL", u),
                stats_lines(unit = u, dvi = "descriptive", nbg = character()),
                "statistics_contract", "SEMANTIC_FAIL", "pseudoreplication")
}
for (u in c("patient", "mouse", "biological replicate", "细胞系", "cell line", "field of study")) {
  expect_status(sprintf("G4c 合法单元 '%s' -> ACCEPT（精确匹配不误杀）", u),
                mission_lines(u), "figure_mission", "ACCEPT")
}

## ---------- G5: 既有行为回归 ----------
cat("=== G5: pre-existing behavior regression ===\n")
expect_status("G5a LOCKED mission 合法 -> ACCEPT",
              mission_lines("patient"), "figure_mission", "ACCEPT")
expect_status("G5b DRAFT mission -> SEMANTIC_FAIL",
              mission_lines("patient", status = "DRAFT"),
              "figure_mission", "SEMANTIC_FAIL", "LOCKED")
expect_status("G5c statistics status=FAIL -> SEMANTIC_FAIL",
              stats_lines(status = "FAIL"), "statistics_contract", "SEMANTIC_FAIL", "never become")
## spine frontmatter 仍正常解析（解析器加固不误伤合法文件）
tf <- tempfile(fileext = ".md")
writeLines(c("---", "figure_id: f1", "central_claim: X alters Y.", "alignment: CONFIRMED",
             "date: 2026-08-14", "---", "", "Body text."), tf, useBytes = TRUE)
r5d <- validate_artifact(tf, "paper_spine_final"); unlink(tf)
check("G5d 合法 spine -> ACCEPT", identical(r5d$status, "ACCEPT"), r5d$detail)
tf2 <- tempfile(fileext = ".md")
writeLines(c("---", "figure_id: f1", "figure_id: f2", "central_claim: X.",
             "alignment: CONFIRMED", "---", "", "Body."), tf2, useBytes = TRUE)
r5e <- validate_artifact(tf2, "paper_spine_final"); unlink(tf2)
check("G5e spine frontmatter 重复 key -> PARSE_FAIL",
      identical(r5e$status, "PARSE_FAIL") && grepl("duplicate key", r5e$detail %||% ""),
      sprintf("%s | %s", r5e$status, r5e$detail %||% ""))
## figure_audit R6.1 schema 不变
r5f <- schema_check(list(contract_version = "R6.1",
                         figure_integrity = list(status = "PASS"),
                         publication_package = list(status = "PASS"),
                         publication_ready = TRUE,
                         repair_routes = list(NEXT_ACTION = "NONE"),
                         audited_artifacts = list(a = list(sha256 = "aa", bytes = 1))),
                    "figure_audit")
check("G5f figure_audit R6.1 schema 不变", is.null(r5f), r5f %||% "NULL")
## provider contracts 解析不变（read_flat_yaml 的另一消费者）
tf3 <- tempfile(fileext = ".yaml")
writeLines(c("STAT.preferred_name: stats-skill",
             "STAT.required_tokens: anova;regression",
             "STAT.reject_tokens: suite",
             "STAT.entrypoint: run.R"), tf3, useBytes = TRUE)
pc <- load_provider_contracts(tf3); unlink(tf3)
check("G5g provider contracts 解析不变",
      identical(pc$STAT$preferred_name, "stats-skill") &&
        identical(pc$STAT$required_tokens, c("anova", "regression")),
      paste(capture.output(str(pc)), collapse = " "))

cat("\n=== RESULTS ===\n")
cat(sprintf("PASS: %d  FAIL: %d\n", pass, fail))
if (length(failures)) { cat("FAILURES:\n"); for (x in failures) cat(" -", x, "\n") }
quit(status = if (fail == 0L) 0 else 1)
