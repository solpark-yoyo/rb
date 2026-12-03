#!/bin/bash
# smoke_pipeline_runs
# =====================================================================================================
# Exp:        Tiny end-to-end smoke of the whole sim pipeline (not a result): collect 4 demos -> convert -> validate ->
#             train 1 epoch -> eval EE + EmbodiSteer, 1 robot (panda), 2 episodes, with obstacles.
# Purpose:    Prove env (ManiSkill, SAPIEN render, DP training, cuRobo, CBF guidance) and our shells/paths work before
#             the long runs. Everything goes to the separate smoke bucket (ES_EXP=exp_smoke):
#               data/ckpt  workdir/online/exp_smoke/embodisteer_sim/<task>/{_data,_ckpt}/n_demo-4/seed-42
#               eval       workdir/online/exp_smoke/embodisteer_sim/<task>/<method>/obstacle/n_demo-4/seed-42/<RUN_ID>/
#               yamls      examples/workflows/_smoke/<task>/...
# Pass:       exit 0; results.md exists for ee and embodisteer with 2 episodes on panda (success values are meaningless).
# Prereq:     cuRobo built in ../envs/embodisteer-sim (EmbodiSteer eval needs it; EE eval does not).
# Run:        GPU=2 bash shells/online/exp_main/embodisteer_sim/smoke_pipeline_runs.sh     (from ROOT; ~minutes)
#             Rerun = resume (done stages skipped). Fresh: rm -rf workdir/online/exp_smoke/embodisteer_sim/<task>
# DETACH:     DETACH=1 ...   -> log workdir/online/exp_smoke/embodisteer_sim/_logs/smoke_pipeline_runs.<TASK>.log
# DRY_RUN:    DRY_RUN=1 ...
# Env:        TASK(turn_faucet: official collection = floating gripper only, so N_DEMO=4 divides) N_DEMO(4) EPOCHS(1)
#             NUM_PROCS(4) ROBOTS(panda_robotiq_wristcam) N_EPS(2) METHODS("ee embodisteer") GPU(2)
# =====================================================================================================
set -o pipefail
export ES_EXP=exp_smoke
source "$(dirname "${BASH_SOURCE[0]}")/../../../others/_common.sh" || exit 2
# 1. [Parser]
export TASK="${TASK:-turn_faucet}"; es_tasks "${TASK}" > /dev/null || exit 2
export N_DEMO="${N_DEMO:-4}" SEED="${SEED:-42}" EPOCHS="${EPOCHS:-1}" NUM_PROCS="${NUM_PROCS:-4}" COLLECT_ROBOTS="${COLLECT_ROBOTS:-official}"
export ROBOTS="${ROBOTS:-panda_robotiq_wristcam}" N_EPS="${N_EPS:-2}" METHODS="${METHODS:-ee embodisteer}" OBSTACLE=true
export RUN_ID="${RUN_ID:-smoke}"
LOG="${ROOT}/workdir/online/exp_smoke/embodisteer_sim/_logs/smoke_pipeline_runs.${TASK}.log"
detach_if_requested smoke_pipeline_runs "${LOG}"
echo "[smoke_pipeline_runs] $(date '+%F %T') task=${TASK} n_demo=${N_DEMO} epochs=${EPOCHS} robots=${ROBOTS} n_eps=${N_EPS} methods='${METHODS}' GPU=${GPU}"
# 2. [Run]
bash "${ROOT}/shells/others/embodisteer/train_policy_body.sh" || exit $?
bash "${ROOT}/shells/others/embodisteer/eval_methods_body.sh" || exit $?
echo "[Done] smoke_pipeline_runs"
