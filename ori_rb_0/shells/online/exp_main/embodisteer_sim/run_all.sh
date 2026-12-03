#!/bin/bash
# run_all
# =====================================================================================================
# Exp:        All kept evaluations for ONE task, started as soon as its policy is trained (user 2026-12-03: seeds and
#             demo-count/diversity ablations dropped). Order: main obstacle table (5 methods) -> no-obstacle (EE, Joint)
#             -> γ sweep -> λ_cbf -> constant schedule -> obstacle noise (make_iced_coffee only) -> make_table.
# Prereq:     cartesian_policy_learns_each_task.sh for TASK (waits for its .train_done, polling every 10 min).
# Run:        TASK=make_iced_coffee GPU=3 DETACH=1 bash shells/online/exp_main/embodisteer_sim/run_all.sh   (from ROOT)
#             Interrupted -> same command (each step resumes; finished robot/profile jobs are skipped).
# DRY_RUN:    DRY_RUN=1 ... prints the steps.
# Env:        TASK (required) GPU(2|3) N_DEMO(200) SEED(42) STEPS (default all, e.g. STEPS="main noobs")
# =====================================================================================================
# 1. [Parser]
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../../others/_common.sh"
: "${TASK:?TASK required}"; N_DEMO="${N_DEMO:-200}"; SEED="${SEED:-42}"
STEPS="${STEPS:-main noobs gamma lambda schedule noise table}"
NAME="run_all.${TASK}"
LOG="${ROOT}/workdir/online/${ES_EXP:-exp_main}/embodisteer_sim/_logs/${NAME}.log"
detach_if_requested "${NAME}" "${LOG}"
D="${ROOT}/shells/online/exp_main/embodisteer_sim"
# 2. [Run]
echo "[run_all] $(date '+%F %T') task=${TASK} GPU=${GPU} steps='${STEPS}'"
if [[ "${DRY_RUN}" != 1 ]]; then
  until ls "${ROOT}"/ckpt/trained_ckpt/embodisteer/"${TASK}"/n_demo-"${N_DEMO}"*/seed-"${SEED}"/.train_done >/dev/null 2>&1; do
    echo "[run_all] $(date '+%F %T') waiting for ${TASK} training"; sleep 600; done
fi
export TASK N_DEMO SEED GPU DETACH=0
for s in ${STEPS}; do
  echo "=== [run_all] ${s} $(date '+%F %T')"
  case "${s}" in
    main)     bash "${D}/embodisteer_beats_ee_with_obstacles.sh" ;;
    noobs)    bash "${D}/joint_matches_ee_without_obstacles.sh" ;;
    gamma)    bash "${D}/cbf_strength_trades_success_collision.sh" ;;
    lambda)   bash "${D}/cbf_regularization_is_insensitive.sh" ;;
    schedule) bash "${D}/scheduled_guidance_preserves_success.sh" ;;
    noise)    [[ "${TASK}" == make_iced_coffee ]] && bash "${D}/obstacle_noise_degrades_success.sh" || echo "[run_all] noise: make_iced_coffee only, skip" ;;
    table)    bash "${D}/make_table.sh" ;;
    *) echo "[run_all] unknown step ${s}" >&2; exit 2 ;;
  esac || echo "[run_all] step ${s} failed (rc=$?), continuing"
done
echo "[run_all] [Done] ${TASK} $(date '+%F %T')"
