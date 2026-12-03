#!/bin/bash
# embodisteer_beats_ee_with_obstacles
# =====================================================================================================
# Exp:        Obstacle setting (harder=True scenes), 9 wrist-camera robots x 100 episodes per robot, one shared EE policy.
# Purpose:    Main claim: training-free joint-space CBF steering (EmbodiSteer) beats the Cartesian EE policy and
#             inference-time baselines in success while colliding less, across embodiments.
# Methods:    paper name        -> official profile key (policy yaml; task-specific copy under configs/policy/<task>/ if present)
#             EE                -> ee                (configs/policy/ee.yaml)
#             EE w/ Sampling    -> batch_sampling    (configs/policy/<task>/batch_sampling.yaml)
#             EE w/ CBF         -> post_hoc_cbf      (configs/policy/<task>/post_hoc_cbf.yaml)
#             Joint w/ CG       -> joint_gd          (configs/policy/<task>/joint_gd.yaml)
#             EmbodiSteer       -> embodisteer       (configs/policy/<task>/embodisteer.yaml)
# Pass:       per task, EmbodiSteer robot-macro success > EE success and EmbodiSteer collision (Fail@All) < EE, on most of
#             the 9 robots; ordering vs the three baselines as in the paper table (compare with research_log/embodisteer/paper_table*).
# Prereq:     cartesian_policy_learns_each_task.sh done (checkpoint), cuRobo built in the env (all joint/CBF/IK methods).
# Run:        GPU=2 TASK=place_toast bash shells/online/exp_main/embodisteer_sim/embodisteer_beats_ee_with_obstacles.sh   (from ROOT)
#             TASK=ALL (default). Subset: METHODS="ee embodisteer". Interrupted -> same command (official --resume).
#             Split robots over GPUs: GPU=2 ROBOTS="ur5_robotiq_wristcam ..." / GPU=3 ROBOTS="..." (default RUN_ID encodes the subset).
# DETACH:     DETACH=1 ...   -> log workdir/online/exp_main/embodisteer_sim/_logs/embodisteer_beats_ee_with_obstacles.<TASK>.<RUN_ID>.log
# DRY_RUN:    DRY_RUN=1 ...  -> run_sim_workflow.py --stage eval --dry-run (CPU, prints the per-robot eval commands)
# Env:        TASK METHODS N_DEMO(200) SEED(42) COLLECT_ROBOTS DATA_TAG CKPT ROBOTS(9 paper robots) N_EPS(100) NUM_ENV
#             EVAL_SEED(0; label only, no seed knob exists) RUN_ID GPU(2; only 2|3) — see shells/others/embodisteer/eval_methods_body.sh
# Output:     workdir/online/exp_main/embodisteer_sim/<task>/<method>/obstacle/n_demo-<N>/seed-<S>/<RUN_ID>/results.{json,md}
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
export METHODS="${METHODS:-ee batch_sampling post_hoc_cbf joint_gd embodisteer}" OBSTACLE=true
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/embodisteer_beats_ee_with_obstacles.${TASK// /+}.${RUN_ID:-eval-${EVAL_SEED:-0}}${ROBOTS:+.subset}.log"
detach_if_requested embodisteer_beats_ee_with_obstacles "${LOG}"
echo "[embodisteer_beats_ee_with_obstacles] $(date '+%F %T') tasks='${TASKS}' methods='${METHODS}' GPU=${GPU}"
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  TASK="${t}" bash "${ROOT}/shells/others/embodisteer/eval_methods_body.sh" || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}:${rc}"); }
done
(( ${#FAILED[@]} == 0 )) || { echo "[embodisteer_beats_ee_with_obstacles] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] embodisteer_beats_ee_with_obstacles"
