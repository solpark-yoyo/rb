#!/bin/bash
# embodisteer_stable_over_eval_seeds
# =====================================================================================================
# Exp:        Repeat the obstacle-present evaluation of the SAME trained policy 2 more times (paper: 3 runs; Table 6 =
#             EmbodiSteer per task, Table 2 = 5 methods, mean ± std of the 3-task x 9-robot average).
# Purpose:    Show the EmbodiSteer gain is not an evaluation-noise artefact (run-to-run std << gap to baselines).
# Seeds:      The official evaluator has NO seed argument (eval_sim_single_robot.py:85-120; reset is unseeded,
#             :359, labelled reset_protocol: unseeded_env_reset). Each process draws fresh torch/numpy entropy, so a rerun
#             = a new random evaluation. EVAL_SEED k only names the run dir eval-<k>; eval-0 is the main run from
#             embodisteer_beats_ee_with_obstacles.sh. Not bit-reproducible (see research_log/embodisteer/ablation_knobs.md §1).
# Pass:       EmbodiSteer 3-run std of the task-averaged TSR <= ~2 pts (paper 1.4) and its mean beats every baseline's
#             mean by more than 2 std (paper: 63.3±1.4 vs best baseline EE w/ CBF 57.2±0.6).
# Prereq:     cartesian_policy_learns_each_task.sh (ckpt), embodisteer_beats_ee_with_obstacles.sh (eval-0), cuRobo built.
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/embodisteer_stable_over_eval_seeds.sh   (from ROOT)
#             Table 6 only: METHODS=embodisteer. Split: GPU=2 EVAL_SEEDS=1 ... / GPU=3 EVAL_SEEDS=2 ...
#             Interrupted -> same command (official --resume skips finished robots).
# DETACH:     DETACH=1 ...  -> log workdir/online/exp_main/embodisteer_sim/_logs/embodisteer_stable_over_eval_seeds.<TASK>.<EVAL_SEEDS>.log
# DRY_RUN:    DRY_RUN=1 ... -> run_sim_workflow.py --stage eval --dry-run (CPU, prints the eval commands)
# Env:        TASK(ALL) EVAL_SEEDS("1 2") METHODS("ee batch_sampling post_hoc_cbf joint_gd embodisteer") ROBOTS N_EPS(100)
#             NUM_ENV N_DEMO(200) SEED(42) GPU(2; only 2|3) — see shells/others/embodisteer/eval_methods_body.sh
# Compute:    per extra seed 5 methods x 3 tasks x 9 robots = 135 eval jobs x 100 episodes (EmbodiSteer only: 27 jobs)
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/<method>/obstacle/n_demo-200/seed-42/eval-<k>/  -> make_table.sh
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
EVAL_SEEDS="${EVAL_SEEDS:-1 2}"
for k in ${EVAL_SEEDS}; do [[ "${k}" =~ ^[0-9]+$ ]] || { echo "EVAL_SEEDS must be integers" >&2; exit 2; }; done
export METHODS="${METHODS:-ee batch_sampling post_hoc_cbf joint_gd embodisteer}" OBSTACLE=true
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/embodisteer_stable_over_eval_seeds.${TASK// /+}.${EVAL_SEEDS// /+}${ROBOTS:+.subset}.log"
detach_if_requested embodisteer_stable_over_eval_seeds "${LOG}"
echo "[embodisteer_stable_over_eval_seeds] $(date '+%F %T') tasks='${TASKS}' eval_seeds='${EVAL_SEEDS}' methods='${METHODS}' GPU=${GPU}"
# 2. [Run]
FAILED=()
for k in ${EVAL_SEEDS}; do
  for t in ${TASKS}; do
    TASK="${t}" EVAL_SEED="${k}" bash "${ROOT}/shells/others/embodisteer/eval_methods_body.sh" \
      || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}/eval-${k}:${rc}"); }
  done
done
(( ${#FAILED[@]} == 0 )) || { echo "[embodisteer_stable_over_eval_seeds] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] embodisteer_stable_over_eval_seeds  (tables: bash shells/online/exp_main/embodisteer_sim/make_table.sh)"
