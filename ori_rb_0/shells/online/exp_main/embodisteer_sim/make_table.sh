#!/bin/bash
# make_table
# =====================================================================================================
# Exp:        Collect every official per-robot metrics.json under workdir/online/<ES_EXP>/embodisteer_sim/ into paper-layout
#             markdown tables: main benchmark (9-robot avg per task), PlaceToast per robot, 3-seed mean±std, full per-robot,
#             repeated runs, γ sweep, λ_cbf sweep, schedule, demo coverage, obstacle noise.
# Purpose:    One place to compare reproduced vs paper values (cell = repro (paper, Δ)); missing results = ⏳.
# Pass:       always 0 if the tables were written (judgement is per experiment shell).
# Prereq:     none (works on an empty workdir). Paper values: research_log/embodisteer/paper_table5.json, paper_ablation_tables.json.
# Run:        bash shells/online/exp_main/embodisteer_sim/make_table.sh   (from ROOT; CPU, seconds)   PRINT=1 also prints
# DETACH:     not needed (CPU, seconds); DETACH=1 is accepted.
# DRY_RUN:    DRY_RUN=1 ... -> prints the command only
# Env:        ES_EXP(exp_main) PRINT(0)  — code: utils_local/embodisteer_repro/make_tables.py
# Output:     workdir/online/<ES_EXP>/embodisteer_sim/_tables/{all_tables,main_benchmark_avg,...}.md
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
WD="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim"
detach_if_requested make_table "${WD}/_logs/make_table.log"
args=(--root "${WD}" --out "${WD}/_tables"); [[ "${PRINT:-0}" == 1 ]] && args+=(--print)
# 2. [Run]
cd "${ROOT}" && run_cmd env CUDA_VISIBLE_DEVICES= "${PY}" -m utils_local.embodisteer_repro.make_tables "${args[@]}" || exit $?
echo "[Done] make_table -> ${WD}/_tables/all_tables.md"
