#!/bin/bash
# ===================================================================
#  Body: evaluate one trained checkpoint with several inference-time methods on the 9 robots,
#  through the official run_sim_workflow.py --stage eval (one invocation per method, always --resume).
#  Called by entry shells as `bash eval_methods_body.sh` with env vars (sources ../_common.sh itself).
#
#  Env-var interface:
#    TASK         place_toast | turn_faucet | make_iced_coffee  (required, single task)
#    METHODS      space list of official profile keys (required):
#                 ee batch_sampling post_hoc_cbf joint_no_guidance joint_gd embodisteer [ee_gd jm2d]
#                 policy yaml = configs/policy/<task>/<key>.yaml if it exists, else configs/policy/<key>.yaml
#    OBSTACLE     true (default) | false. false is only valid for ee and joint_no_guidance (official validator).
#    N_DEMO SEED DATA_TAG COLLECT_ROBOTS   select the checkpoint exactly like train_policy_body.sh
#    CKPT         explicit checkpoint file (overrides the N_DEMO/SEED lookup); label dir then = CKPT_LABEL (default "external")
#    ROBOTS       space list of robot UIDs (default: the 9 paper robots)
#    N_EPS        episodes per robot (default 100);  NUM_ENV parallel CPU envs (default min(10, N_EPS); must divide N_EPS)
#    EVAL_SEED    repetition label (default 0). NOTE: the official evaluator has NO seed argument (paper protocol =
#                 unseeded env.reset()); EVAL_SEED only names the run dir so repeated runs do not collide.
#    RUN_ID       explicit run dir name (default eval-<EVAL_SEED>[.eps-<N_EPS>][.robots-<a>-<b>]); [A-Za-z0-9._-]
#    GPU / ES_EXP / DRY_RUN / ES_PY   see ../_common.sh
#
#  Output (per method):
#    ROOT/workdir/online/<ES_EXP>/embodisteer_sim/<task>/<method>/<obstacle|no_obstacle>/n_demo-<N>[_<tag>]/seed-<S>/<RUN_ID>/
#       run_manifest.yaml results.{json,md} profiles/<method>/<robot>/{metrics.json,episode_metrics.npz,eval_results.txt,videos/}
#  YAML: ROOT/examples/workflows/<task>/eval/<method>/obstacle=<bool>_eps=<N>_env=<E>.yaml
#  Resume: rerun the same command (completed <robot>/metrics.json are skipped). Changing ROBOTS/N_EPS needs a new
#  RUN_ID (the default RUN_ID already encodes them); the official launcher refuses to resume a changed spec.
#  Exit: 0 ok, 1 some eval job failed (others still ran), 2 bad input, 3 checkpoint missing.
# ===================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_common.sh" || exit 2
TASK="${TASK:?TASK required}"; es_tasks "${TASK}" > /dev/null || exit 2
[[ "${TASK}" != *" "* && "${TASK}" != ALL ]] || { echo "[eval_body] TASK must be a single task" >&2; exit 2; }
METHODS="${METHODS:?METHODS required}"; OBSTACLE="${OBSTACLE:-true}"
N_DEMO="${N_DEMO:-200}"; SEED="${SEED:-42}"; DATA_TAG="${DATA_TAG:-}"; COLLECT_ROBOTS="${COLLECT_ROBOTS:-official}"
ROBOTS="${ROBOTS:-$(es_robots_all)}"; N_EPS="${N_EPS:-100}"; NUM_ENV="${NUM_ENV:-$(( N_EPS < 10 ? N_EPS : 10 ))}"
EVAL_SEED="${EVAL_SEED:-0}"
for v in N_EPS NUM_ENV N_DEMO; do [[ "${!v}" =~ ^[1-9][0-9]*$ ]] || { echo "[eval_body] ${v} must be a positive integer" >&2; exit 2; }; done
(( N_EPS % NUM_ENV == 0 )) || { echo "[eval_body] N_EPS=${N_EPS} not divisible by NUM_ENV=${NUM_ENV}" >&2; exit 2; }
[[ "${OBSTACLE}" == true || "${OBSTACLE}" == false ]] || { echo "[eval_body] OBSTACLE must be true|false" >&2; exit 2; }
SETTING=$([[ "${OBSTACLE}" == true ]] && echo obstacle || echo no_obstacle)
if [[ "${OBSTACLE}" == false ]]; then
  for m in ${METHODS}; do [[ "${m}" == ee || "${m}" == joint_no_guidance ]] || { echo "[eval_body] ${m} needs obstacles (official validator); OBSTACLE=false allows ee, joint_no_guidance" >&2; exit 2; }; done
fi

if [[ -n "${CKPT:-}" ]]; then
  ND="${CKPT_LABEL:-external}"; SD=""
else
  ROBOT_INFO="$("${PY}" -m utils_local.embodisteer_repro.workflow_yaml collect-robots --task "${TASK}" --collect-robots ${COLLECT_ROBOTS})" || exit 2
  RTAG="${ROBOT_INFO%%$'\t'*}"; TAG="${RTAG}${RTAG:+${DATA_TAG:+_}}${DATA_TAG}"
  CKPT="$(es_ckpt_dir "${TASK}" "${N_DEMO}" "${SEED}" "${TAG}")/checkpoints/latest.ckpt"
  ND="n_demo-${N_DEMO}${TAG:+_${TAG}}"; SD="seed-${SEED}"
fi
if [[ -z "${RUN_ID:-}" ]]; then
  RUN_ID="eval-${EVAL_SEED}"
  [[ "${N_EPS}" == 100 ]] || RUN_ID+=".eps-${N_EPS}"
  if [[ "$(echo ${ROBOTS})" != "$(es_robots_all)" ]]; then
    RUN_ID+=".robots"; for r in ${ROBOTS}; do RUN_ID+="-${r%%_robotiq*}"; done
  fi
fi
[[ "${RUN_ID}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "[eval_body] bad RUN_ID ${RUN_ID}" >&2; exit 2; }
if [[ "${DRY_RUN}" != 1 && ! -f "${CKPT}" ]]; then echo "[eval_body] checkpoint missing: ${CKPT} (run cartesian_policy_learns_each_task.sh first)" >&2; exit 3; fi
echo "[eval_body] $(date '+%F %T') task=${TASK} setting=${SETTING} methods='${METHODS}' ckpt=${CKPT} run_id=${RUN_ID} n_eps=${N_EPS} num_env=${NUM_ENV} GPU=${GPU}"

FAILED=()
for m in ${METHODS}; do
  echo "=== [eval_body] ${TASK} / ${m} / ${SETTING}"
  YAML="$(es_yaml_dir "${TASK}")/eval/${m}/obstacle=${OBSTACLE}_eps=${N_EPS}_env=${NUM_ENV}.yaml"
  "${PY}" -m utils_local.embodisteer_repro.workflow_yaml eval --task "${TASK}" --out "${YAML}" --method "${m}" \
      --obstacle "${OBSTACLE}" --n-eps "${N_EPS}" --num-env "${NUM_ENV}" > /dev/null || exit 2
  OUT="$(es_work_dir "${TASK}")/${m}/${SETTING}/${ND}${SD:+/${SD}}"
  dr=(); [[ "${DRY_RUN}" == 1 ]] && dr=(--dry-run)
  # shellcheck disable=SC2086
  cmd=("${PY}" "${ES_REPO}/run_sim_workflow.py" --config "${YAML}" --stage eval --checkpoint "${CKPT}"
       --output-dir "${OUT}" --run-id "${RUN_ID}" --robots ${ROBOTS} --resume "${dr[@]}")
  echo "+ ${cmd[*]}"
  (cd "${ROOT}" && "${cmd[@]}") || { rc=$?; [[ ${rc} == 130 ]] && exit 130; FAILED+=("${m}"); }
done
(( ${#FAILED[@]} == 0 )) || { echo "[eval_body] failed methods: ${FAILED[*]} (rerun the same command to resume)" >&2; exit 1; }
echo "[eval_body] [Done] ${TASK} ${SETTING} ${METHODS} -> $(es_work_dir "${TASK}")/<method>/${SETTING}/${ND}${SD:+/${SD}}/${RUN_ID}"
