#!/bin/bash
# scheduled_guidance_preserves_success
# =====================================================================================================
# Exp:        Guidance schedule: scheduled γ_t (Eq. 16, official) vs constant γ_t = γ for all 16 denoising steps (paper Table 8).
# Purpose:    Scheduling avoids strong corrections in early noisy steps and preserves task success at similar collision rate.
# Knob:       policy.guidance.use_schedule: false (runtime_config.py:30; schedule.py:35-36 returns the constant scale). NB: constant uses the task's official scale (place_toast 1.5).
# Pass:       per task TSR(scheduled) >= TSR(constant) and |COR difference| <= ~2 pts (paper: +1.6/+2.8/+11.0 TSR).
# Prereq:     cartesian_policy_learns_each_task.sh (ckpt n_demo-200/seed-42), embodisteer_beats_ee_with_obstacles.sh (main
#             run = the default level, reused, not rerun), cuRobo built.
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/scheduled_guidance_preserves_success.sh   (from ROOT)
#             Split: GPU=2 LEVELS="..." / GPU=3 LEVELS="...", or ROBOTS="...". Interrupted -> same command (resume).
# DETACH:     DETACH=1 ...  -> log workdir/online/exp_main/embodisteer_sim/_logs/scheduled_guidance_preserves_success.<TASK>.<LEVELS>.log
# DRY_RUN:    DRY_RUN=1 ... -> writes the variant YAMLs, run_sim_workflow.py --stage eval --dry-run (CPU)
# Env:        TASK(ALL) LEVELS("constant") ROBOTS N_EPS(100) NUM_ENV EVAL_SEED(0) N_DEMO(200) SEED(42) GPU(2; only 2|3)
#             — see shells/others/embodisteer/eval_policy_variant_body.sh
# Compute:    1 level x 3 tasks x 9 robots = 27 eval jobs x 100 episodes.
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/embodisteer/obstacle/n_demo-200/seed-42/ablation/schedule-<level>/eval-0/
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
LEVELS="${LEVELS:-constant}"
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/scheduled_guidance_preserves_success.${TASK// /+}.${LEVELS// /+}${ROBOTS:+.subset}.log"
detach_if_requested scheduled_guidance_preserves_success "${LOG}"
echo "[scheduled_guidance_preserves_success] $(date '+%F %T') tasks='${TASKS}' levels='${LEVELS}' GPU=${GPU}"
is_main_level() { [[ "$2" == scheduled ]]; }  # official use_schedule: true = the main run
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  for lv in ${LEVELS}; do
    if is_main_level "${t}" "${lv}"; then echo "[scheduled_guidance_preserves_success] ${t} schedule=${lv} = official default -> main run (embodisteer_beats_ee_with_obstacles), skipped"; continue; fi
    TASK="${t}" VARIANT="schedule=${lv}" bash "${ROOT}/shells/others/embodisteer/eval_policy_variant_body.sh" \
      || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}/schedule=${lv}:${rc}"); }
  done
done
(( ${#FAILED[@]} == 0 )) || { echo "[scheduled_guidance_preserves_success] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] scheduled_guidance_preserves_success  (tables: bash shells/online/exp_main/embodisteer_sim/make_table.sh)"
