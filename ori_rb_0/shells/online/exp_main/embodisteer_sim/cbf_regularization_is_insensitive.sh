#!/bin/bash
# cbf_regularization_is_insensitive
# =====================================================================================================
# Exp:        CBF-QP regularization weight λ_cbf ∈ {0, .001, .005, .01, .05, .1, .5, 1} on all 3 tasks x 9 robots (paper Table 7).
# Purpose:    EmbodiSteer is insensitive to λ_cbf over a broad range; the default 0.01 is a balanced choice.
# Knob:       policy.guidance.cbf_lambda (runtime_config.py:37) -> regularization of the QP metric J^T W J + λI (ee2joint.py:510, cbf.py:32). λ=0 is rejected by the loader (runtime_config.py:290) -> run as 1e-6 (dir name stays cbf_lambda-0.000).
# Pass:       per task, TSR spread over λ ∈ [0.001, 1] within ~3 pts (paper PlaceToast/TurnOnFaucet), COR spread within ~3 pts.
# Prereq:     cartesian_policy_learns_each_task.sh (ckpt n_demo-200/seed-42), embodisteer_beats_ee_with_obstacles.sh (main
#             run = the default level, reused, not rerun), cuRobo built.
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/cbf_regularization_is_insensitive.sh   (from ROOT)
#             Split: GPU=2 LEVELS="..." / GPU=3 LEVELS="...", or ROBOTS="...". Interrupted -> same command (resume).
# DETACH:     DETACH=1 ...  -> log workdir/online/exp_main/embodisteer_sim/_logs/cbf_regularization_is_insensitive.<TASK>.<LEVELS>.log
# DRY_RUN:    DRY_RUN=1 ... -> writes the variant YAMLs, run_sim_workflow.py --stage eval --dry-run (CPU)
# Env:        TASK(ALL) LEVELS("0.000 0.001 0.005 0.010 0.050 0.100 0.500 1.000") ROBOTS N_EPS(100) NUM_ENV EVAL_SEED(0) N_DEMO(200) SEED(42) GPU(2; only 2|3)
#             — see shells/others/embodisteer/eval_policy_variant_body.sh
# Compute:    7 non-default levels x 3 tasks x 9 robots = 189 eval jobs x 100 episodes.
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/embodisteer/obstacle/n_demo-200/seed-42/ablation/cbf_lambda-<level>/eval-0/
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
LEVELS="${LEVELS:-0.000 0.001 0.005 0.010 0.050 0.100 0.500 1.000}"
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/cbf_regularization_is_insensitive.${TASK// /+}.${LEVELS// /+}${ROBOTS:+.subset}.log"
detach_if_requested cbf_regularization_is_insensitive "${LOG}"
echo "[cbf_regularization_is_insensitive] $(date '+%F %T') tasks='${TASKS}' levels='${LEVELS}' GPU=${GPU}"
is_main_level() { "${PY}" -c "import sys; sys.exit(0 if abs(float(sys.argv[1])-0.01)<1e-12 else 1)" "$2"; }  # official cbf_lambda 0.01 (all tasks)
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  for lv in ${LEVELS}; do
    if is_main_level "${t}" "${lv}"; then echo "[cbf_regularization_is_insensitive] ${t} cbf_lambda=${lv} = official default -> main run (embodisteer_beats_ee_with_obstacles), skipped"; continue; fi
    TASK="${t}" VARIANT="cbf_lambda=${lv}" bash "${ROOT}/shells/others/embodisteer/eval_policy_variant_body.sh" \
      || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}/cbf_lambda=${lv}:${rc}"); }
  done
done
(( ${#FAILED[@]} == 0 )) || { echo "[cbf_regularization_is_insensitive] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] cbf_regularization_is_insensitive  (tables: bash shells/online/exp_main/embodisteer_sim/make_table.sh)"
