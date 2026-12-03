#!/bin/bash
# ===================================================================
#  Body: collect -> convert -> validate -> train ONE Cartesian (EE) diffusion policy for ONE task,
#  through the official run_sim_workflow.py (never modified) with a generated workflow YAML.
#  Called by entry shells as `bash train_policy_body.sh` with env vars (sources ../_common.sh itself).
#
#  Env-var interface:
#    TASK            place_toast | turn_faucet | make_iced_coffee  (required, single task)
#    N_DEMO          number of demos (default 200; must be a multiple of the number of collection robots)
#    SEED            training seed -> hydra training.seed (default 42 = official config). Does NOT change the demos.
#    EPOCHS          training.num_epochs (default 120)
#    NUM_PROCS       CPU processes for motion-planning collection + replay (default 32; server has 128 cores)
#    COLLECT_ROBOTS  official (default, user 12-03: follow EmbodiSteer repo config; place_toast = 5 robots x 40) | floating (paper text) | "<uid> <uid> ..."
#                    Non-official lists get a data tag "robots-<short>+<short>" in data/ckpt dir names automatically.
#    DATA_TAG        extra free tag appended to the n_demo dir (e.g. for a diversity ablation); [A-Za-z0-9.+-] only
#    STAGES          subset of "collect convert validate train" (default all four, in that order)
#    TRAIN_OVERRIDES extra hydra overrides "key=value key=value" (e.g. "training.max_train_steps=10")
#    GPU / ES_EXP / DRY_RUN / ES_PY   see ../_common.sh
#
#  Paths (exp_main):
#    data  ROOT/datasets/maniskill/<task>/n_demo-<N>[_<tag>]/
#            collect_root/  (cwd of the ManiSkill collector: symlinks to the official collector + mani_skill pkg,
#                            raw h5 at collect_root/demos/<env_id>/motionplanning/merged_data_<task>_<N>.h5)
#            ManiSkill_<Env>_<N>.zarr.zip, _state/<stage>.done
#    ckpt  ROOT/ckpt/trained_ckpt/embodisteer/<task>/n_demo-<N>[_<tag>]/seed-<S>/checkpoints/latest.ckpt (+ .train_done)
#    yaml  ROOT/examples/workflows/<task>/n_demo-<N>[_<tag>]/seed-<S>/train_pipeline.yaml
#  Resume: rerun. A stage with its done-marker is skipped. An interrupted collect/convert is moved aside
#  (<artifact>.partial_<time>) and restarted (the official collector/converter refuse to overwrite).
#  train runs through utils_local/embodisteer_repro/train_resumable.py (official workspace + hydra config unchanged):
#  it saves <ckpt>/checkpoints/resume.ckpt (model, EMA, AdamW, counters, RNG) after every epoch and a rerun continues
#  from it with the remaining epochs and the same LR schedule. A ckpt dir from an older run (official latest.ckpt only,
#  no optimizer) is warm-started from latest.ckpt (fresh AdamW moments; TRAIN_RESUME_APPROX=0 -> move aside + restart).
#  Every (re)start is logged in <ckpt>/resume_history.txt; resume.ckpt is deleted once .train_done is written.
# ===================================================================
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../_common.sh" || exit 2
TASK="${TASK:?TASK required}"; es_tasks "${TASK}" > /dev/null || exit 2
[[ "${TASK}" != *" "* && "${TASK}" != ALL ]] || { echo "[train_body] TASK must be a single task" >&2; exit 2; }
N_DEMO="${N_DEMO:-200}"; SEED="${SEED:-42}"; EPOCHS="${EPOCHS:-120}"; NUM_PROCS="${NUM_PROCS:-32}"
COLLECT_ROBOTS="${COLLECT_ROBOTS:-official}"; DATA_TAG="${DATA_TAG:-}"
STAGES="${STAGES:-collect convert validate train}"; TRAIN_OVERRIDES="${TRAIN_OVERRIDES:-}"
for v in N_DEMO EPOCHS NUM_PROCS; do [[ "${!v}" =~ ^[1-9][0-9]*$ ]] || { echo "[train_body] ${v} must be a positive integer" >&2; exit 2; }; done
[[ "${SEED}" =~ ^[0-9]+$ ]] || { echo "[train_body] SEED must be a non-negative integer" >&2; exit 2; }
[[ -z "${DATA_TAG}" || "${DATA_TAG}" =~ ^[A-Za-z0-9.+-]+$ ]] || { echo "[train_body] bad DATA_TAG" >&2; exit 2; }
for st in ${STAGES}; do [[ " collect convert validate train " == *" ${st} "* ]] || { echo "[train_body] unknown stage ${st}" >&2; exit 2; }; done

ROBOT_INFO="$("${PY}" -m utils_local.embodisteer_repro.workflow_yaml collect-robots --task "${TASK}" --collect-robots ${COLLECT_ROBOTS})" || exit 2
RTAG="${ROBOT_INFO%%$'\t'*}"; RUIDS="${ROBOT_INFO#*$'\t'}"
TAG="${RTAG}${RTAG:+${DATA_TAG:+_}}${DATA_TAG}"
ENV_ID="$(es_env_id "${TASK}")"
DATA="$(es_data_dir "${TASK}" "${N_DEMO}" "${TAG}")"; CR="${DATA}/collect_root"
CKPT="$(es_ckpt_dir "${TASK}" "${N_DEMO}" "${SEED}" "${TAG}")"
ND="n_demo-${N_DEMO}${TAG:+_${TAG}}"
YAML="$(es_yaml_dir "${TASK}")/${ND}/seed-${SEED}/train_pipeline.yaml"
EVOUT="$(es_work_dir "${TASK}")/embodisteer/obstacle/${ND}/seed-${SEED}"
STATE="${DATA}/_state"
export WANDB_DIR="$(es_work_dir "${TASK}")/_train_logs/${ND}/seed-${SEED}"
echo "[train_body] $(date '+%F %T') task=${TASK} n_demo=${N_DEMO} seed=${SEED} epochs=${EPOCHS} robots='${RUIDS}' stages='${STAGES}' GPU=${GPU} exp=${ES_EXP}"
echo "[train_body] data=${DATA}"; echo "[train_body] ckpt=${CKPT}"

# shellcheck disable=SC2086
"${PY}" -m utils_local.embodisteer_repro.workflow_yaml train --task "${TASK}" --out "${YAML}" \
    --maniskill-root "${CR}" --data-root "${DATA}" --train-output "${CKPT}" --eval-output "${EVOUT}" \
    --n-demo "${N_DEMO}" --seed "${SEED}" --epochs "${EPOCHS}" --num-procs "${NUM_PROCS}" \
    --collect-robots ${RUIDS} ${TRAIN_OVERRIDES:+--override ${TRAIN_OVERRIDES}} > /dev/null || exit 2
echo "[train_body] yaml=${YAML}"

ENV_DATASET="$(sed -n 's/^  dataset_filename: //p' "${YAML}")"; ENV_H5="$(sed -n 's/^  h5_filename: //p' "${YAML}")"
H5="${CR}/demos/${ENV_ID}/motionplanning/${ENV_H5}"; ZARR="${DATA}/${ENV_DATASET}"
TS="$(date +%y%m%d_%H%M%S)"
wf() { # wf <stage>: run one official workflow stage (DRY_RUN -> --dry-run, still executed: CPU only, prints commands)
    local dr=(); [[ "${DRY_RUN}" == 1 ]] && dr=(--dry-run)
    echo "+ ${PY} ${ES_REPO}/run_sim_workflow.py --config ${YAML} --stage $1 ${dr[*]}"
    (cd "${ROOT}" && "${PY}" "${ES_REPO}/run_sim_workflow.py" --config "${YAML}" --stage "$1" "${dr[@]}")
}
done_mark() { [[ "${DRY_RUN}" == 1 ]] || { mkdir -p "${STATE}"; date '+%F %T' > "${STATE}/$1.done"; }; }
move_aside() { [[ -e "$1" ]] || return 0; echo "[train_body] partial artifact -> $1.partial_${TS}"; run_cmd mv "$1" "$1.partial_${TS}"; }

for st in ${STAGES}; do
  echo "=== [train_body] ${st}"
  case "${st}" in
    collect)
      if [[ -f "${STATE}/collect.done" && -f "${H5}" ]]; then echo "[train_body] skip (done): ${H5}"; continue; fi
      move_aside "${CR}/demos"; [[ "${DRY_RUN}" == 1 ]] || rm -f "${STATE}/convert.done" "${STATE}/validate.done"   # new demos -> stale zarr
      if [[ "${DRY_RUN}" != 1 ]]; then
        mkdir -p "${CR}"
        ln -sfn "${ES_REPO}/third_party/src/maniskill/multi_robot_data_collection.py" "${CR}/multi_robot_data_collection.py"
        ln -sfn "${ES_REPO}/third_party/src/maniskill/mani_skill" "${CR}/mani_skill"   # collector calls `python mani_skill/examples/...` relative to cwd
      fi
      wf collect || exit $?
      [[ "${DRY_RUN}" == 1 || -f "${H5}" ]] || { echo "[train_body] collector finished but no ${H5}" >&2; exit 1; }
      done_mark collect ;;
    convert)
      if [[ -f "${STATE}/convert.done" && -f "${ZARR}" ]]; then echo "[train_body] skip (done): ${ZARR}"; continue; fi
      move_aside "${ZARR}"; [[ "${DRY_RUN}" == 1 ]] || rm -f "${STATE}/validate.done"; wf convert || exit $?; done_mark convert ;;
    validate)
      if [[ -f "${STATE}/validate.done" ]]; then echo "[train_body] skip (done)"; continue; fi
      wf validate || exit $?; done_mark validate ;;
    train)
      if [[ -f "${CKPT}/.train_done" && -f "${CKPT}/checkpoints/latest.ckpt" ]]; then echo "[train_body] skip (done): ${CKPT}/checkpoints/latest.ckpt"; continue; fi
      RES=()
      if [[ -f "${CKPT}/checkpoints/resume.ckpt" ]]; then
        echo "[train_body] resume.ckpt found -> continue training (exact resume)"
      elif [[ "${TRAIN_RESUME_APPROX:-1}" == 1 && -f "${CKPT}/checkpoints/latest.ckpt" ]]; then
        echo "[train_body] only official latest.ckpt found -> warm start from it (approx: fresh AdamW moments)"; RES=(--approx)
      else
        move_aside "${CKPT}"
      fi
      [[ "${DRY_RUN}" == 1 ]] || mkdir -p "$(dirname "${CKPT}")" "${WANDB_DIR}"
      # One training per physical GPU (~31 GB at batch 128): per-GPU lock, then wait for free memory.
      if [[ "${DRY_RUN}" != 1 ]]; then
        mkdir -p "${ROOT}/workdir/_locks"
        exec 9>"${ROOT}/workdir/_locks/train_gpu${GPU}.lock"
        echo "[train_body] $(date '+%F %T') waiting for train lock GPU${GPU}"; flock 9
        _need="${TRAIN_MIN_FREE_MIB:-34000}"
        while :; do
          _free=$(nvidia-smi -i "${GPU}" --query-gpu=memory.free --format=csv,noheader,nounits | tr -d ' ')
          [[ "${_free}" -ge "${_need}" ]] && break
          echo "[train_body] $(date '+%F %T') GPU${GPU} free ${_free} MiB < ${_need}; waiting"; sleep 120
        done
      fi
      dr=(); [[ "${DRY_RUN}" == 1 ]] && dr=(--dry-run)
      echo "+ ${PY} -m utils_local.embodisteer_repro.train_resumable --config ${YAML} ${RES[*]} ${dr[*]}"
      (cd "${ROOT}" && "${PY}" -m utils_local.embodisteer_repro.train_resumable --config "${YAML}" "${RES[@]}" "${dr[@]}") || exit $?
      [[ "${DRY_RUN}" == 1 ]] || flock -u 9
      if [[ "${DRY_RUN}" != 1 ]]; then
        [[ -f "${CKPT}/checkpoints/latest.ckpt" ]] || { echo "[train_body] training ended without checkpoints/latest.ckpt" >&2; exit 1; }
        printf 'finished %s\nepochs %s seed %s n_demo %s robots %s\nyaml %s\n' "$(date '+%F %T')" "${EPOCHS}" "${SEED}" "${N_DEMO}" "${RUIDS}" "${YAML}" > "${CKPT}/.train_done"
        [[ -f "${CKPT}/resume_history.txt" ]] && sed 's/^/start /' "${CKPT}/resume_history.txt" >> "${CKPT}/.train_done"
        rm -f "${CKPT}/checkpoints/resume.ckpt"   # 2-3 GB, only needed while training is unfinished
      fi ;;
  esac
done
echo "[train_body] [Done] ${TASK} ${ND} seed-${SEED} -> ${CKPT}/checkpoints/latest.ckpt"
