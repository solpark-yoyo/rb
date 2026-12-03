#!/bin/bash
# obstacle_noise_degrades_success
# =====================================================================================================
# Exp:        Obstacle-estimation noise on MakeCoffee: per-episode Gaussian noise on the obstacle geometry given to guidance only (scene unchanged): translation & extent std 5 / 10 mm, rotation std 3° (paper Table 9).
# Purpose:    EmbodiSteer degrades gracefully with imperfect obstacle estimates (TSR down, COR up with noise).
# Knob:       official CLI --obstacle-observation-noise POS_STD_M SIZE_STD_M ROT_STD_RAD (eval_sim_single_robot.py:109-120; workflow profile field obstacle_observation_noise, run_sim_workflow.py:80,497-501) = [mm/1000, mm/1000, 0.05236].
# Pass:       TSR(0) > TSR(5 mm) > TSR(10 mm) and COR increasing (paper 57.2/50.4/44.6, 2.8/4.4/6.8).
# Prereq:     cartesian_policy_learns_each_task.sh (ckpt n_demo-200/seed-42), embodisteer_beats_ee_with_obstacles.sh (main
#             run = the default level, reused, not rerun), cuRobo built.
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/obstacle_noise_degrades_success.sh   (from ROOT)
#             Split: GPU=2 LEVELS="..." / GPU=3 LEVELS="...", or ROBOTS="...". Interrupted -> same command (resume).
# DETACH:     DETACH=1 ...  -> log workdir/online/exp_main/embodisteer_sim/_logs/obstacle_noise_degrades_success.<TASK>.<LEVELS>.log
# DRY_RUN:    DRY_RUN=1 ... -> writes the variant YAMLs, run_sim_workflow.py --stage eval --dry-run (CPU)
# Env:        TASK(make_iced_coffee) LEVELS("5 10") ROBOTS N_EPS(100) NUM_ENV EVAL_SEED(0) N_DEMO(200) SEED(42) GPU(2; only 2|3)
#             — see shells/others/embodisteer/eval_policy_variant_body.sh
# Compute:    2 levels x 9 robots = 18 eval jobs x 100 episodes (MakeCoffee only).
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/embodisteer/obstacle/n_demo-200/seed-42/ablation/noise_mm-<level>/eval-0/
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-make_iced_coffee}"; TASKS="$(es_tasks "${TASK}")" || exit 2
LEVELS="${LEVELS:-5 10}"
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/obstacle_noise_degrades_success.${TASK// /+}.${LEVELS// /+}${ROBOTS:+.subset}.log"
detach_if_requested obstacle_noise_degrades_success "${LOG}"
echo "[obstacle_noise_degrades_success] $(date '+%F %T') tasks='${TASKS}' levels='${LEVELS}' GPU=${GPU}"
is_main_level() { [[ "$2" == 0 ]]; }  # no perturbation = the main run
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  for lv in ${LEVELS}; do
    if is_main_level "${t}" "${lv}"; then echo "[obstacle_noise_degrades_success] ${t} noise_mm=${lv} = official default -> main run (embodisteer_beats_ee_with_obstacles), skipped"; continue; fi
    TASK="${t}" VARIANT="noise_mm=${lv}" bash "${ROOT}/shells/others/embodisteer/eval_policy_variant_body.sh" \
      || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}/noise_mm=${lv}:${rc}"); }
  done
done
(( ${#FAILED[@]} == 0 )) || { echo "[obstacle_noise_degrades_success] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] obstacle_noise_degrades_success  (tables: bash shells/online/exp_main/embodisteer_sim/make_table.sh)"
