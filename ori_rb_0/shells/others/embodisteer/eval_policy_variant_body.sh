#!/bin/bash
# ===================================================================
#  Body: evaluate ONE EmbodiSteer policy-YAML / runtime variant (γ, λ_cbf, schedule, obstacle-estimation noise)
#  of one trained checkpoint on the 9 robots, through the official run_sim_workflow.py --stage eval --resume.
#  Companion of eval_methods_body.sh (which only takes the official profiles); same checkpoint lookup and run-id rules.
#
#  Env-var interface:
#    TASK         place_toast | turn_faucet | make_iced_coffee  (required, single task)
#    VARIANT      gamma=<g> | cbf_lambda=<l> | schedule=constant | noise_mm=<mm>   (required, one)
#                 -> utils_local/embodisteer_repro/ablation_yaml.py (policy copy under examples/policy/<task>/embodisteer/)
#    N_DEMO SEED DATA_TAG COLLECT_ROBOTS   checkpoint lookup, as train_policy_body.sh   CKPT/CKPT_LABEL explicit ckpt
#    ROBOTS N_EPS NUM_ENV EVAL_SEED RUN_ID  as eval_methods_body.sh (EVAL_SEED only names the run dir: unseeded reset)
#    GPU / ES_EXP / DRY_RUN / ES_PY   see ../_common.sh
#  Output: ROOT/workdir/online/<ES_EXP>/embodisteer_sim/<task>/embodisteer/obstacle/n_demo-<N>[_tag]/seed-<S>/
#            ablation/<key>-<value>/<RUN_ID>/profiles/embodisteer/<robot>/metrics.json
#  Resume: rerun (completed robots skipped). Exit: 0 ok, 1 eval failed, 2 bad input, 3 checkpoint missing.
# ===================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_common.sh" || exit 2
TASK="${TASK:?TASK required}"; es_tasks "${TASK}" > /dev/null || exit 2
[[ "${TASK}" != *" "* && "${TASK}" != ALL ]] || { echo "[variant_body] TASK must be a single task" >&2; exit 2; }
VARIANT="${VARIANT:?VARIANT required (gamma=<g>|cbf_lambda=<l>|schedule=constant|noise_mm=<mm>)}"
[[ "${VARIANT}" =~ ^(gamma|cbf_lambda|schedule|noise_mm)=[A-Za-z0-9.]+$ ]] || { echo "[variant_body] bad VARIANT ${VARIANT}" >&2; exit 2; }
N_DEMO="${N_DEMO:-200}"; SEED="${SEED:-42}"; DATA_TAG="${DATA_TAG:-}"; COLLECT_ROBOTS="${COLLECT_ROBOTS:-official}"
ROBOTS="${ROBOTS:-$(es_robots_all)}"; N_EPS="${N_EPS:-100}"; NUM_ENV="${NUM_ENV:-$(( N_EPS < 10 ? N_EPS : 10 ))}"
EVAL_SEED="${EVAL_SEED:-0}"
for v in N_EPS NUM_ENV N_DEMO; do [[ "${!v}" =~ ^[1-9][0-9]*$ ]] || { echo "[variant_body] ${v} must be a positive integer" >&2; exit 2; }; done
(( N_EPS % NUM_ENV == 0 )) || { echo "[variant_body] N_EPS=${N_EPS} not divisible by NUM_ENV=${NUM_ENV}" >&2; exit 2; }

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
  if [[ "$(echo ${ROBOTS})" != "$(es_robots_all)" ]]; then RUN_ID+=".robots"; for r in ${ROBOTS}; do RUN_ID+="-${r%%_robotiq*}"; done; fi
fi
[[ "${RUN_ID}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "[variant_body] bad RUN_ID ${RUN_ID}" >&2; exit 2; }
if [[ "${DRY_RUN}" != 1 && ! -f "${CKPT}" ]]; then echo "[variant_body] checkpoint missing: ${CKPT} (run cartesian_policy_learns_each_task.sh first)" >&2; exit 3; fi

VDIR="${VARIANT/=/-}"   # dir names use key-value (no '=' in paths, same rule as _common.sh n_demo-<N>/seed-<S>)
YAML="$(es_yaml_dir "${TASK}")/eval/embodisteer_variant/${VDIR}_eps-${N_EPS}_env-${NUM_ENV}.yaml"
"${PY}" -m utils_local.embodisteer_repro.ablation_yaml --task "${TASK}" --variant "${VARIANT}" \
    --n-eps "${N_EPS}" --num-env "${NUM_ENV}" --out-workflow "${YAML}" > /dev/null || exit 2
OUT="$(es_work_dir "${TASK}")/embodisteer/obstacle/${ND}${SD:+/${SD}}/ablation/${VDIR}"
echo "[variant_body] $(date '+%F %T') task=${TASK} variant=${VARIANT} ckpt=${CKPT} run_id=${RUN_ID} n_eps=${N_EPS} GPU=${GPU}"
echo "[variant_body] yaml=${YAML}"
dr=(); [[ "${DRY_RUN}" == 1 ]] && dr=(--dry-run)
# shellcheck disable=SC2086
cmd=("${PY}" "${ES_REPO}/run_sim_workflow.py" --config "${YAML}" --stage eval --checkpoint "${CKPT}"
     --output-dir "${OUT}" --run-id "${RUN_ID}" --robots ${ROBOTS} --resume "${dr[@]}")
echo "+ ${cmd[*]}"
(cd "${ROOT}" && "${cmd[@]}") || { rc=$?; [[ ${rc} == 130 ]] && exit 130; echo "[variant_body] eval failed (rerun to resume)" >&2; exit 1; }
echo "[variant_body] [Done] ${TASK} ${VARIANT} -> ${OUT}/${RUN_ID}"
