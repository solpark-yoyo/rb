#!/bin/bash
# ===================================================================
#  Common (sourced by every shell under shells/): ROOT, PY, GPU, DRY_RUN, DETACH, EmbodiSteer paths.
#
#  Env-var interface (all optional):
#    ROOT        repo root; default = first dir above this file that has both utils_local/ and shells/
#    ES_PY       python to use; default ${ROOT}/../envs/embodisteer-sim/bin/python (prefix env, NOT `conda run`);
#                if that env is absent but the docker image python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python exists
#                (image parksol/rb:embody_v0, ../env/README.md), that one
#    GPU         physical GPU id(s) -> CUDA_VISIBLE_DEVICES. Default 2. Only 2 or 3 allowed on this server (never 0/1).
#    ES_EXP      result bucket: exp_main (default) | exp_smoke. exp_smoke moves data/ckpt/eval under workdir/online/exp_smoke/.
#    DRY_RUN=1   print commands only (run_cmd); bodies also pass --dry-run to run_sim_workflow.py
#    DETACH=1    detach_if_requested <name> <log>: re-run the calling shell under setsid nohup, append pid to workdir/run.pid
#
#  Exported after sourcing:
#    ROOT PY ES_REPO (official code, read-only) PYTHONPATH(+ROOT,+ES_REPO) MS_ASSET_DIR PYTHONNOUSERSITE=1 TORCHDYNAMO_DISABLE=1 WANDB_MODE=offline
#    PATH (env bin first: the ManiSkill collector shells out to bare `python`) CUDA_VISIBLE_DEVICES
#
#  Path rule: data/ckpt dirs use "n_demo-<N>/seed-<S>" (not "="): run_sim_workflow.py passes task.dataset_path=<path> and
#  hydra.run.dir=<path> to Hydra unquoted, and Hydra rejects "=" inside an override value. Keep "=" out of DATA_TAG too.
#
#  Helpers:
#    run_cmd CMD...                    print (and unless DRY_RUN=1, run)
#    detach_if_requested NAME LOG [ARGS...]
#    es_tasks "<TASK|ALL>"             -> "place_toast turn_faucet make_iced_coffee" or the single task (validated)
#    es_env_id TASK                    -> ManiSkill env id
#    es_robots_all                     -> the 9 paper evaluation robots (official order)
#    es_data_dir TASK N_DEMO [TAG]     -> raw demos + zarr dir   (exp_main: datasets/maniskill/<task>/n_demo-<N>[_<TAG>])
#    es_ckpt_dir TASK N_DEMO SEED [TAG]-> training output dir    (exp_main: ckpt/trained_ckpt/embodisteer/<task>/n_demo-<N>[_<TAG>]/seed-<S>)
#    es_work_dir TASK                  -> results dir for TASK   (workdir/online/<ES_EXP>/embodisteer_sim/<task>)
#    es_yaml_dir TASK                  -> generated workflow yamls (examples/workflows/<task>, or examples/workflows/_smoke/<task>)
# ===================================================================
find_root() {
    local d; d="$(cd -P "$1" 2>/dev/null && pwd)" || return 1
    while [[ -n "${d}" && "${d}" != / ]]; do
        [[ -d "${d}/utils_local" && -d "${d}/shells" ]] && { echo "${d}"; return 0; }
        d="$(dirname "${d}")"
    done
    return 1
}
ROOT="${ROOT:-$(find_root "$(dirname "${BASH_SOURCE[0]}")")}" || { echo "Error: cannot find ROOT (utils_local/ + shells/) above ${BASH_SOURCE[0]}" >&2; exit 2; }
ROOT="$(cd -P "${ROOT}" && pwd)"
ES_REPO="${ROOT}/baselines/EmbodiSteer"
_es_conda_py="$(cd -P "${ROOT}/.." && pwd)/envs/embodisteer-sim/bin/python"; _es_image_py=/ddiff-base/py3.10-torch2.9.0/.venv/bin/python
if [[ -n "${ES_PY:-}" ]]; then PY="${ES_PY}"; elif [[ ! -x "${_es_conda_py}" && -x "${_es_image_py}" ]]; then PY="${_es_image_py}"; else PY="${_es_conda_py}"; fi
[[ -x "${PY}" ]] || { echo "Error: python not found: ${PY} (set ES_PY)" >&2; exit 2; }
export ROOT ES_REPO PY
export PATH="$(dirname "${PY}"):${PATH}"
export MS_ASSET_DIR="${MS_ASSET_DIR:-${ROOT}/datasets/maniskill_assets}"
export PYTHONNOUSERSITE=1 TORCHDYNAMO_DISABLE=1 PYTHONUNBUFFERED=1 WANDB_MODE=offline
# ES_REPO on PYTHONPATH: the repo is not pip-installed in the env, and scripts_maniskill/validate_umi_dataset.py
# (run as a script) imports diffusion_policy; ROOT for utils_local.*
export PYTHONPATH="${ROOT}:${ES_REPO}${PYTHONPATH:+:${PYTHONPATH}}"

GPU="${GPU:-2}"
IFS=',' read -r -a _es_gl <<< "${GPU}"
for _g in "${_es_gl[@]}"; do
    [[ "${_g}" == 2 || "${_g}" == 3 ]] || { echo "Error: only physical GPU 2 or 3 on this server (GPU=${GPU})" >&2; exit 2; }
done
export GPU CUDA_VISIBLE_DEVICES="${GPU}"
DRY_RUN="${DRY_RUN:-0}"
ES_EXP="${ES_EXP:-exp_main}"
[[ "${ES_EXP}" == exp_main || "${ES_EXP}" == exp_smoke ]] || { echo "Error: ES_EXP must be exp_main or exp_smoke" >&2; exit 2; }
export DRY_RUN ES_EXP

run_cmd() {
    local x s=""; for x in "$@"; do s+="$(printf '%q' "${x}") "; done; echo "+ ${s% }"
    [[ "${DRY_RUN}" == 1 ]] && return 0; "$@"
}
detach_if_requested() {   # DETACH=1: re-launch the calling entry shell in the background and exit 0
    [[ "${DETACH:-0}" == 1 && "${DRY_RUN:-0}" != 1 ]] || return 0
    local name="$1" log="$2"; shift 2
    mkdir -p "$(dirname "${log}")" "${ROOT}/workdir"
    DETACH=0 setsid nohup bash "$0" "$@" >> "${log}" 2>&1 < /dev/null &
    echo "$! ${name} $(date '+%F %T') GPU=${GPU} ${log}" >> "${ROOT}/workdir/run.pid"
    echo "[detach] ${name} pid $! -> ${log}"; exit 0
}

ES_ALL_TASKS="place_toast turn_faucet make_iced_coffee"
es_tasks() {
    local t="${1:-ALL}"
    if [[ "${t}" == ALL ]]; then echo "${ES_ALL_TASKS}"; return 0; fi
    for x in ${t}; do [[ " ${ES_ALL_TASKS} " == *" ${x} "* ]] || { echo "Error: TASK must be one of ${ES_ALL_TASKS} or ALL (got ${x})" >&2; return 2; }; done
    echo "${t}"
}
es_env_id() {
    case "$1" in
        place_toast) echo PickPlaceToasterToCounter-v1 ;;
        turn_faucet) echo TurnOnSinkFaucet-v1 ;;
        make_iced_coffee) echo MakeIcedCoffee-v1 ;;
        *) echo "Error: unknown task $1" >&2; return 2 ;;
    esac
}
es_robots_all() {
    echo "ur5_robotiq_wristcam panda_robotiq_wristcam xarm6_robotiq_wristcam xarm7_robotiq_wristcam iiwa7_robotiq_wristcam gen3_6dof_robotiq_wristcam gen3_7dof_robotiq_wristcam rizon4_robotiq_wristcam sawyer_robotiq_wristcam"
}
_es_nd() { echo "n_demo-$1${2:+_$2}"; }
es_work_dir() { echo "${ROOT}/workdir/online/${ES_EXP}/embodisteer_sim/$1"; }
es_data_dir() {
    if [[ "${ES_EXP}" == exp_smoke ]]; then echo "$(es_work_dir "$1")/_data/$(_es_nd "$2" "${3:-}")"
    else echo "${ROOT}/datasets/maniskill/$1/$(_es_nd "$2" "${3:-}")"; fi
}
es_ckpt_dir() {
    if [[ "${ES_EXP}" == exp_smoke ]]; then echo "$(es_work_dir "$1")/_ckpt/$(_es_nd "$2" "${4:-}")/seed-$3"
    else echo "${ROOT}/ckpt/trained_ckpt/embodisteer/$1/$(_es_nd "$2" "${4:-}")/seed-$3"; fi
}
es_yaml_dir() {
    if [[ "${ES_EXP}" == exp_smoke ]]; then echo "${ROOT}/examples/workflows/_smoke/$1"; else echo "${ROOT}/examples/workflows/$1"; fi
}
