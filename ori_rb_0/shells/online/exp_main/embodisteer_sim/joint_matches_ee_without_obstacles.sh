#!/bin/bash
# joint_matches_ee_without_obstacles
# =====================================================================================================
# Exp:        Obstacle-free setting, 9 wrist-camera robots x 100 episodes per robot, one shared EE policy.
# Purpose:    Sanity claim: lifting the EE policy to joint space without guidance (Joint) keeps task performance of the
#             Cartesian policy (EE) when nothing is in the way, i.e. the joint-space inference itself costs nothing.
# Methods:    paper name -> official profile key:  EE -> ee (configs/policy/ee.yaml);  Joint -> joint_no_guidance
#             (configs/policy/joint_no_guidance.yaml). Guided methods are rejected by the official validator without obstacles.
# Pass:       per task, |success(Joint) - success(EE)| small (within episode-level 95% CI) on robot-macro average.
# Prereq:     cartesian_policy_learns_each_task.sh done; cuRobo (joint_no_guidance uses IK/Jacobian lifting).
# Run:        GPU=2 TASK=place_toast bash shells/online/exp_main/embodisteer_sim/joint_matches_ee_without_obstacles.sh   (from ROOT)
#             Interrupted -> same command (official --resume).
# DETACH:     DETACH=1 ...   -> log workdir/online/exp_main/embodisteer_sim/_logs/joint_matches_ee_without_obstacles.<TASK>.<RUN_ID>.log
# DRY_RUN:    DRY_RUN=1 ...  -> run_sim_workflow.py --stage eval --dry-run
# Env:        TASK METHODS("ee joint_no_guidance") N_DEMO SEED COLLECT_ROBOTS DATA_TAG CKPT ROBOTS N_EPS(100) NUM_ENV EVAL_SEED RUN_ID GPU
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/<method>/no_obstacle/n_demo-<N>/seed-<S>/<RUN_ID>/results.{json,md}
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
export METHODS="${METHODS:-ee joint_no_guidance}" OBSTACLE=false
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/joint_matches_ee_without_obstacles.${TASK// /+}.${RUN_ID:-eval-${EVAL_SEED:-0}}${ROBOTS:+.subset}.log"
detach_if_requested joint_matches_ee_without_obstacles "${LOG}"
echo "[joint_matches_ee_without_obstacles] $(date '+%F %T') tasks='${TASKS}' methods='${METHODS}' GPU=${GPU}"
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  TASK="${t}" bash "${ROOT}/shells/others/embodisteer/eval_methods_body.sh" || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}:${rc}"); }
done
(( ${#FAILED[@]} == 0 )) || { echo "[joint_matches_ee_without_obstacles] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] joint_matches_ee_without_obstacles"
