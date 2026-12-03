#!/bin/bash
# cartesian_policy_learns_each_task
# =====================================================================================================
# Exp:        Train the shared Cartesian (EE-space) diffusion policy per task (EmbodiSteer sim protocol):
#             200 obstacle-free motion-planning demos -> UMI zarr -> validate -> 120-epoch DP training.
# Purpose:    Produces the single checkpoint that EVERY method (EE, sampling, CBF, joint CG, EmbodiSteer) is evaluated
#             with; EmbodiSteer is training-free, so all method rows share this policy.
# Pass:       Each task ends with ckpt/trained_ckpt/embodisteer/<task>/n_demo-<N>/seed-<S>/checkpoints/latest.ckpt + .train_done;
#             validate stage exits 0. (Task competence is checked by joint_matches_ee_without_obstacles.sh.)
# Params:     from baselines/EmbodiSteer/configs/workflows/<task>/full_pipeline.yaml: obs rgb, pd_ee_pose, physx_cpu,
#             hand_camera 224, train_diffusion_unet_timm_maniskill_workspace, training.seed 42.
#             Collection robots: official yaml (place_toast = panda,xarm6,xarm7,ur5,floating x40 each; turn_faucet and
#             make_iced_coffee = floating gripper only). Paper text says floating gripper only -> COLLECT_ROBOTS=floating.
# Prereq:     env ../envs/embodisteer-sim, ManiSkill assets in datasets/maniskill_assets. Collection is CPU (+SAPIEN
#             rendering for rgb replay on the visible GPU); training uses 1 GPU.
# Run:        GPU=2 TASK=place_toast bash shells/online/exp_main/embodisteer_sim/cartesian_policy_learns_each_task.sh   (from ROOT)
#             TASK=ALL (default) runs the three tasks in sequence. Interrupted -> same command (finished stages skipped).
# DETACH:     DETACH=1 ...   -> setsid nohup, log workdir/online/exp_main/embodisteer_sim/_logs/cartesian_policy_learns_each_task.<TASK>.log
# DRY_RUN:    DRY_RUN=1 ...  -> generates the YAML and runs run_sim_workflow.py --dry-run (CPU, prints commands only)
# Env:        TASK N_DEMO(200) SEED(42) EPOCHS(120) NUM_PROCS(32) COLLECT_ROBOTS(official|floating|"uid ...") DATA_TAG
#             STAGES("collect convert validate train") TRAIN_OVERRIDES GPU(2; only 2|3) — see shells/others/embodisteer/train_policy_body.sh
# =====================================================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
TASK="${TASK:-ALL}"; TASKS="$(es_tasks "${TASK}")" || exit 2
export N_DEMO="${N_DEMO:-200}" SEED="${SEED:-42}" EPOCHS="${EPOCHS:-120}" NUM_PROCS="${NUM_PROCS:-32}"
export COLLECT_ROBOTS="${COLLECT_ROBOTS:-official}" DATA_TAG="${DATA_TAG:-}" STAGES="${STAGES:-collect convert validate train}" TRAIN_OVERRIDES="${TRAIN_OVERRIDES:-}"
LOG="${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/_logs/cartesian_policy_learns_each_task.${TASK// /+}.log"
detach_if_requested cartesian_policy_learns_each_task "${LOG}"
echo "[cartesian_policy_learns_each_task] $(date '+%F %T') tasks='${TASKS}' n_demo-${N_DEMO} seed-${SEED} epochs=${EPOCHS} GPU=${GPU}"
# 2. [Run]
FAILED=()
for t in ${TASKS}; do
  TASK="${t}" bash "${ROOT}/shells/others/embodisteer/train_policy_body.sh" || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${t}"); }
done
(( ${#FAILED[@]} == 0 )) || { echo "[cartesian_policy_learns_each_task] failed: ${FAILED[*]} (same command resumes)" >&2; exit 1; }
echo "[Done] cartesian_policy_learns_each_task"
