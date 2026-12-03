#!/bin/bash
# cbf_strength_trades_success_collision
# =====================================================================================================
# Exp:        EmbodiSteer CBF-QP constraint strength γ ∈ {0, 0.5, 1, 1.5, 2} on all 3 tasks x 9 robots (paper Fig. 5 = TurnOnFaucet, Fig. 11 = all).
# Purpose:    γ trades safety against task preservation: γ=0 = joint denoising without guidance (dq=0 exactly), rising γ cuts collisions, too large γ lowers success.
# Knob:       policy.guidance.scale (runtime_config.py:29; schedule.py:22-45 multiplies it by the logistic schedule; cbf.py:56 rhs=(margin-h)*γ).
# Pass:       per task COR(γ=0) > COR(default γ) and TSR peaks at an interior γ (0.5..1.5), i.e. TSR(2.0) < max TSR (paper Fig. 5/11 shape).
# Prereq:     cartesian_policy_learns_each_task.sh (ckpt n_demo-200/seed-42), embodisteer_beats_ee_with_obstacles.sh (main
#             run = the default level, reused, not rerun), cuRobo built.
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/cbf_strength_trades_success_collision.sh   (from ROOT)
#             Split: GPU=2 LEVELS="..." / GPU=3 LEVELS="...", or ROBOTS="...". Interrupted -> same command (resume).
# DETACH:     DETACH=1 ...  -> log workdir/online/exp_main/embodisteer_sim/_logs/cbf_strength_trades_success_collision.<TASK>.<LEVELS>.log
# DRY_RUN:    DRY_RUN=1 ... -> writes the variant YAMLs, run_sim_workflow.py --stage eval --dry-run (CPU)
# Env:        TASK(ALL) LEVELS("0.0 0.5 1.0 1.5 2.0") ROBOTS N_EPS(100) NUM_ENV EVAL_SEED(0) N_DEMO(200) SEED(42) GPU(2; only 2|3)
#             — see shells/others/embodisteer/eval_policy_variant_body.sh
# Compute:    4 non-default levels x 3 tasks x 9 robots = 108 eval jobs x 100 episodes (EmbodiSteer profile only).
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/embodisteer/obstacle/n_demo-200/seed-42/ablation/gamma-<level>/eval-0/
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
LEVELS="${LEVELS:-0.0 0.5 1.0 1.5 2.0}"
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/cbf_strength_trades_success_collision.${TASK// /+}.${LEVELS// /+}${ROBOTS:+.subset}.log"
detach_if_requested cbf_strength_trades_success_collision "${LOG}"
echo "[cbf_strength_trades_success_collision] $(date '+%F %T') tasks='${TASKS}' levels='${LEVELS}' GPU=${GPU}"
is_main_level() { # official per-task guidance.scale (place_toast ships 1.5, the others 1.0) = the main run
  local d; d="$("${PY}" -c "import yaml,sys; print(float(yaml.safe_load(open(sys.argv[1]))[\"policy\"][\"guidance\"][\"scale\"]))" "${ES_REPO}/configs/policy/$1/embodisteer.yaml")" || return 1
  "${PY}" -c "import sys; sys.exit(0 if abs(float(sys.argv[1])-float(sys.argv[2]))<1e-9 else 1)" "$2" "${d}"; }
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  for lv in ${LEVELS}; do
    if is_main_level "${t}" "${lv}"; then echo "[cbf_strength_trades_success_collision] ${t} gamma=${lv} = official default -> main run (embodisteer_beats_ee_with_obstacles), skipped"; continue; fi
    TASK="${t}" VARIANT="gamma=${lv}" bash "${ROOT}/shells/others/embodisteer/eval_policy_variant_body.sh" \
      || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}/gamma=${lv}:${rc}"); }
  done
done
(( ${#FAILED[@]} == 0 )) || { echo "[cbf_strength_trades_success_collision] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] cbf_strength_trades_success_collision  (tables: bash shells/online/exp_main/embodisteer_sim/make_table.sh)"
