#!/bin/bash
# demo_coverage_drives_success
# =====================================================================================================
# Exp:        MakeCoffee demonstration coverage (paper Fig. 6): retrain the Cartesian policy with
#             (a) quantity  N ∈ {20, 50, 100, 200} demos, and (b) diversity: 200 demos with the motion-planning waypoint
#             randomization scaled to {10, 33, 67, 100} %; evaluate each policy with EE, EE w/ CBF, Joint w/ CG, EmbodiSteer.
# Purpose:    Guided deployment needs broad motion coverage: success rises with both demo quantity and waypoint diversity.
# Knobs:      quantity  -> train_policy_body.sh N_DEMO=<N>: a fresh collection with total_trajectories=N (collector seeds
#                          start at 0, multi_robot_data_collection.py:82,108 -> ~ the first N seeds of the 200-demo run).
#             diversity -> no official knob. EMBODISTEER_WAYPOINT_SCALE=<s> + PYTHONPATH=utils_local/embodisteer_repro/
#                          waypoint_scale_hook (sitecustomize post-import hook) rescales the module constants of
#                          panda/solutions/make_iced_coffee.py:39-49,72-73 in every collector process (official file untouched):
#                          jitter amplitudes x s, (lo,hi) ranges shrunk to mid ± s·(hi-lo)/2; detour probabilities kept
#                          (WAYPOINT_SCALE_PROBS=1 scales them too). Data/ckpt tag wpdiv-<pct>. 100 % = the main n_demo-200 data.
# Pass:       for EmbodiSteer (and EE w/ CBF) TSR(20) < TSR(50) < TSR(100) <= TSR(200) and TSR(10 %) < TSR(100 %).
# Prereq:     cartesian_policy_learns_each_task.sh TASK=make_iced_coffee (n_demo-200 = the 200 / 100 % point, reused),
#             embodisteer_beats_ee_with_obstacles.sh for that main point, cuRobo built.
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/demo_coverage_drives_success.sh   (from ROOT)
#             SWEEP=quantity|diversity|both (default both). PHASES="train eval" (default both). Interrupted -> same command.
# DETACH:     DETACH=1 ...  -> log workdir/online/exp_main/embodisteer_sim/_logs/demo_coverage_drives_success.<SWEEP>.log
# DRY_RUN:    DRY_RUN=1 ... -> YAMLs + run_sim_workflow.py --dry-run for every stage (CPU)
# Env:        SWEEP N_DEMOS("20 50 100") DIV_PCTS("10 33 67") WAYPOINT_SCALE_PROBS(0) PHASES METHODS("ee post_hoc_cbf joint_gd
#             embodisteer") SEED(42) EPOCHS(120) NUM_PROCS(32) COLLECT_ROBOTS ROBOTS N_EPS(100) GPU(2; only 2|3)
#             — see shells/others/embodisteer/{train_policy_body,eval_methods_body}.sh
# Compute:    quantity: 3 collections (170 demos) + 3 trainings + 3 x 4 methods x 9 robots = 108 eval jobs;
#             diversity: 3 collections (600 demos) + 3 trainings + 108 eval jobs. Total 6 trainings, 216 eval jobs x 100 eps.
# Output:     ckpt/trained_ckpt/embodisteer/make_iced_coffee/n_demo-<N>[_wpdiv-<pct>]/seed-42/
#             workdir/online/exp_main/embodisteer_sim/make_iced_coffee/<method>/obstacle/n_demo-<N>[_wpdiv-<pct>]/seed-42/eval-0/
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
SWEEP="${SWEEP:-both}"; [[ "${SWEEP}" =~ ^(quantity|diversity|both)$ ]] || { echo "SWEEP must be quantity|diversity|both" >&2; exit 2; }
N_DEMOS="${N_DEMOS:-20 50 100}"; DIV_PCTS="${DIV_PCTS:-10 33 67}"; PHASES="${PHASES:-train eval}"
for x in ${N_DEMOS} ${DIV_PCTS}; do [[ "${x}" =~ ^[1-9][0-9]*$ ]] || { echo "N_DEMOS / DIV_PCTS must be positive integers" >&2; exit 2; }; done
for x in ${DIV_PCTS}; do (( x <= 100 )) || { echo "DIV_PCTS must be <= 100" >&2; exit 2; }; done
export METHODS="${METHODS:-ee post_hoc_cbf joint_gd embodisteer}" OBSTACLE=true TASK=make_iced_coffee
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/demo_coverage_drives_success.${SWEEP}${ROBOTS:+.subset}.log"
detach_if_requested demo_coverage_drives_success "${LOG}"
HOOK="${ROOT}/utils_local/embodisteer_repro/waypoint_scale_hook"
echo "[demo_coverage_drives_success] $(date '+%F %T') sweep=${SWEEP} n_demos='${N_DEMOS}' div='${DIV_PCTS}' phases='${PHASES}' GPU=${GPU}"
CONDS=()   # "<n_demo> <pct>"
[[ "${SWEEP}" == diversity ]] || for n in ${N_DEMOS}; do CONDS+=("${n} 100"); done
[[ "${SWEEP}" == quantity ]] || for p in ${DIV_PCTS}; do CONDS+=("200 ${p}"); done
# 2. [Run]
FAILED=()
for c in "${CONDS[@]}"; do
  read -r n p <<< "${c}"
  if (( p == 100 )); then tag=""; scale=""; else tag="wpdiv-${p}"; scale="$(awk -v p="${p}" 'BEGIN{printf "%.4f", p/100}')"; fi
  echo "=== [demo_coverage_drives_success] n_demo=${n} waypoint=${p}% ${tag:+tag=${tag} scale=${scale}}"
  if [[ " ${PHASES} " == *" train "* ]]; then
    if [[ -n "${scale}" ]]; then
      ( export EMBODISTEER_WAYPOINT_SCALE="${scale}" EMBODISTEER_WAYPOINT_SCALE_PROBS="${WAYPOINT_SCALE_PROBS:-0}"
        export PYTHONPATH="${HOOK}${PYTHONPATH:+:${PYTHONPATH}}"
        N_DEMO="${n}" DATA_TAG="${tag}" bash "${ROOT}/shells/others/embodisteer/train_policy_body.sh" ) \
        || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("train:${n}:${p}:${rc}"); continue; }
    else
      N_DEMO="${n}" DATA_TAG="" bash "${ROOT}/shells/others/embodisteer/train_policy_body.sh" \
        || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("train:${n}:${p}:${rc}"); continue; }
    fi
  fi
  if [[ " ${PHASES} " == *" eval "* ]]; then
    N_DEMO="${n}" DATA_TAG="${tag}" bash "${ROOT}/shells/others/embodisteer/eval_methods_body.sh" \
      || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("eval:${n}:${p}:${rc}"); }
  fi
done
(( ${#FAILED[@]} == 0 )) || { echo "[demo_coverage_drives_success] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] demo_coverage_drives_success  (tables: bash shells/online/exp_main/embodisteer_sim/make_table.sh)"
