#!/bin/bash
# =====================================================================================================
# Check: 실행 image (parksol/rb:embody_v0, ../env/) 안에서 import·cuRobo kernel·workflow dry-run — image 가 있을 때만 (없으면 exit 3)
#   Run (host):   bash shells/others/check/image_smoke.sh             (ROOT 에서; IMAGE=<tag> IMAGE_PY=<python>, 기본 env/IMAGE.json)
#                   → docker run --rm [--gpus all -e NVIDIA_DRIVER_CAPABILITIES=all] -v ROOT:/workspace/root <image> bash <this> --inside
#                 GPUS=all|none|'"device=2"' (기본: host 에 nvidia-smi 가 있으면 all, 없으면 none = CPU 만)
#   Run (inside): bash shells/others/check/image_smoke.sh --inside    (container 안, 또는 ES_PY=<python> 로 아무 env 에서)
#   Dry-run:      DRY_RUN=1 bash shells/others/check/image_smoke.sh   (docker 명령만 찍음)
#   하는 것 (inside):
#     1. import torch/torchvision/sapien/mani_skill/curobo + 버전·CUDA arch 출력
#     2. SAPIEN CPU physics scene (physx_cpu, render 없음) 100 step
#     3. GPU 있으면: cuRobo FK kernel (panda_robotiq_wristcam, batch 64) + ManiSkill PickCube-v1 env.render() 1 frame (Vulkan)
#     4. workflow yaml 생성 (utils_local.embodisteer_repro.workflow_yaml train, /tmp 에) → run_sim_workflow.py --stage all --dry-run
#   결과는 /tmp 에만 씀 (ROOT 에 아무것도 안 남김). _common.sh 를 source 하지 않음 (host 에 conda env 가 없어도, GPU 2/3 규칙 없이 돌게).
# =====================================================================================================
set -o pipefail
find_root() { local d; d="$(cd -P "$1" 2>/dev/null && pwd)" || return 1
    while [[ -n "${d}" && "${d}" != / ]]; do [[ -d "${d}/utils_local" && -d "${d}/shells" ]] && { echo "${d}"; return 0; }; d="$(dirname "${d}")"; done; return 1; }
ROOT="${ROOT:-$(find_root "$(dirname "${BASH_SOURCE[0]}")")}" || { echo "Error: cannot find ROOT" >&2; exit 2; }
ROOT="$(cd -P "${ROOT}" && pwd)"; DRY_RUN="${DRY_RUN:-0}"
IMAGE_PY_DEFAULT=/ddiff-base/py3.10-torch2.9.0/.venv/bin/python

if [[ "${1:-}" != --inside ]]; then
    # ---------------- host: docker run this script --inside ----------------
    ENVD=""; for d in "${ROOT}/env" "$(dirname "${ROOT}")/env"; do [[ -f "${d}/IMAGE.json" ]] && { ENVD="${d}"; break; }; done
    j() { [[ -n "${ENVD}" ]] && python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "${ENVD}/IMAGE.json" "$1" 2>/dev/null; }
    IMAGE="${IMAGE:-$(j tag)}"; IMAGE_PY="${IMAGE_PY:-$(j python)}"; IMAGE_PY="${IMAGE_PY:-${IMAGE_PY_DEFAULT}}"
    [[ -n "${IMAGE}" ]] || { echo "Error: IMAGE.json (ROOT/env 또는 ROOT 옆 env) 에 tag 가 없음 → IMAGE=<tag>" >&2; exit 2; }
    if [[ "${DRY_RUN}" != 1 ]] && ! docker image inspect "${IMAGE}" > /dev/null 2>&1; then
        echo "[image_smoke] image ${IMAGE} 없음 → 건너뜀 (bash ${ENVD:-../env}/load.sh 또는 build.sh 뒤 다시)"; exit 3
    fi
    if [[ -z "${GPUS:-}" ]]; then command -v nvidia-smi > /dev/null 2>&1 && GPUS=all || GPUS=none; fi
    GARGS=(); [[ "${GPUS}" != none ]] && GARGS=(--gpus "${GPUS}" -e NVIDIA_DRIVER_CAPABILITIES=all)
    MARGS=(); [[ -n "${MS_ASSET_DIR:-}" && -d "${MS_ASSET_DIR}" ]] && MARGS=(-v "${MS_ASSET_DIR}:/workspace/ms_assets:ro" -e MS_ASSET_DIR=/workspace/ms_assets)
    cmd=(docker run --rm -e PYTHONDONTWRITEBYTECODE=1 -e HOME=/root -e "ES_PY=${IMAGE_PY}" "${GARGS[@]}" "${MARGS[@]}"
         -v "${ROOT}:/workspace/root" -w /workspace/root "${IMAGE}" bash shells/others/check/image_smoke.sh --inside)
    echo "+ ${cmd[*]}"; [[ "${DRY_RUN}" == 1 ]] && exit 0
    "${cmd[@]}"; rc=$?; echo "[Done] image_smoke ${IMAGE} (GPUS=${GPUS}) exit ${rc}"; exit ${rc}
fi

# ---------------- inside: checks ----------------
PY="${ES_PY:-${IMAGE_PY_DEFAULT}}"; [[ -x "${PY}" ]] || { echo "Error: python not found: ${PY} (ES_PY=)" >&2; exit 2; }
ES_REPO="${ROOT}/baselines/EmbodiSteer"
export PYTHONPATH="${ROOT}:${ES_REPO}${PYTHONPATH:+:${PYTHONPATH}}" PYTHONNOUSERSITE=1 TORCHDYNAMO_DISABLE=1 PYTHONUNBUFFERED=1 WANDB_MODE=offline PYTHONDONTWRITEBYTECODE=1
export MS_ASSET_DIR="${MS_ASSET_DIR:-${ROOT}/datasets/maniskill_assets}" PATH="$(dirname "${PY}"):${PATH}"
TMP="$(mktemp -d /tmp/rb_image_smoke.XXXXXX)"; trap 'rm -rf "${TMP}"' EXIT
fail=0; step() { echo; echo "=== [image_smoke] $*"; }

step "1. imports (${PY})"
"${PY}" - <<'PY' || fail=1
import torch, torchvision, numpy, sapien, mani_skill, curobo
from curobo.curobolib import geom_cu, kinematics_fused_cu, lbfgs_step_cu, line_search_cu, tensor_step_cu  # compiled kernels
print("torch", torch.__version__, "cuda", torch.version.cuda, "| torchvision", torchvision.__version__, "| numpy", numpy.__version__)
print("sapien", sapien.__version__, "| mani_skill", mani_skill.__version__, mani_skill.__file__, "| curobo", curobo.__version__, curobo.__file__)
print("cuda available", torch.cuda.is_available(), "| torch arch list", torch.cuda.get_arch_list() if torch.cuda.is_available() else "-")
if torch.cuda.is_available():
    print("device", torch.cuda.get_device_name(0), "cap", torch.cuda.get_device_capability(0))
PY

step "2. SAPIEN CPU physics scene (physx_cpu, no render)"
"${PY}" - <<'PY' || fail=1
import sapien
scene = sapien.Scene([sapien.physx.PhysxCpuSystem()])  # physics only: no render system (no GPU/Vulkan needed here)
scene.add_ground(0, render=False)
b = scene.create_actor_builder(); b.add_sphere_collision(radius=0.05)
a = b.build(name="ball"); a.set_pose(sapien.Pose([0, 0, 0.5]))
for _ in range(100): scene.step()
print("ball z after 100 steps", round(float(a.get_pose().p[2]), 4))
PY

if "${PY}" -c "import torch,sys; sys.exit(0 if torch.cuda.is_available() else 1)" 2>/dev/null; then
    step "3a. cuRobo FK kernel on GPU"
    "${PY}" - <<'PY' || fail=1
import torch
from curobo.types.base import TensorDeviceType
from curobo.types.robot import RobotConfig
from curobo.cuda_robot_model.cuda_robot_model import CudaRobotModel
from curobo.util_file import get_robot_configs_path, join_path, load_yaml
t = TensorDeviceType()
cfg = RobotConfig.from_dict(load_yaml(join_path(get_robot_configs_path(), "panda_robotiq_wristcam.yml")), t)
kin = CudaRobotModel(cfg.kinematics)
q = torch.rand((64, kin.get_dof()), **t.as_torch_dict())
out = kin.get_state(q); torch.cuda.synchronize()
print("dof", kin.get_dof(), "ee_pos", tuple(out.ee_position.shape), "finite", bool(torch.isfinite(out.ee_position).all()))
PY
    step "3b. ManiSkill rgb render (Vulkan; needs NVIDIA_DRIVER_CAPABILITIES=all)"
    "${PY}" - <<'PY' || fail=1
import gymnasium as gym, mani_skill.envs  # noqa: F401
env = gym.make("PickCube-v1", obs_mode="state", render_mode="rgb_array", num_envs=1, sim_backend="physx_cpu", render_backend="gpu")
env.reset(seed=0)
rgb = env.render()  # human render camera (the fork's PickCube has no sensor cameras)
print("rgb", tuple(rgb.shape), rgb.dtype, "mean", float(rgb.float().mean()))
env.close()
PY
else
    step "3. GPU 없음 → cuRobo kernel·Vulkan render 건너뜀 (GPUS=all 로 다시)"
fi

step "4. workflow yaml → run_sim_workflow.py --stage all --dry-run"
( cd "${ROOT}" && "${PY}" -m utils_local.embodisteer_repro.workflow_yaml train --task turn_faucet --out "${TMP}/smoke_train.yaml" \
      --maniskill-root "${TMP}/collect" --data-root "${TMP}/data" --train-output "${TMP}/ckpt" --eval-output "${TMP}/eval" \
      --n-demo 4 --seed 42 --epochs 1 --num-procs 1 \
  && "${PY}" "${ES_REPO}/run_sim_workflow.py" --config "${TMP}/smoke_train.yaml" --stage all --dry-run | tail -n 5 ) || fail=1

echo; echo "[image_smoke --inside] $([[ ${fail} == 0 ]] && echo PASS || echo FAIL) (python ${PY})"; exit ${fail}
