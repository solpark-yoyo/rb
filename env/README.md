# env — 실행 image parksol/rb:embody_v0 (EmbodiSteer 재현)

자리: code ROOT 옆 `rb/env/` (vd_jepa/env 와 같은 틀). 아래 `bash env/…` 는 `rb/` 에서 (ROOT 에서는 `bash ../env/…`); script 가 code ROOT (`ori_rb_0`) 를 스스로 찾음 (ROOT= 로 덮어씀).
build 완료 (2026-12-03, geonsoo RTX 4090): image `parksol/rb:embody_v0`, image ID `sha256:3e7c8aaa…6541`, base ID `sha256:6247c6ff…b5e9`, ddiff tar `ddiff/parksol-rb-embody_v0.ddiff.tar.gz` 1,092,336,763 B (sha256 `e7773dc9…59855`). 대상 = H100·A100 (폐쇄망). aigpu07102 는 docker 권한 없음.
TARGET 고침: DockerDiff 의 `_prepare_tag` 가 tag 의 '/' 를 '-' 로 바꿔 tar 안 `.ddiff-image/TARGET` 에 적으므로, `build.sh` 가 ddiff diff 뒤 tar 를 풀어 TARGET 을 진짜 tag (`parksol/rb:embody_v0`) 로 고치고 다시 묶는다 → `ddiff load` 가 그 이름 그대로 복원 (geonsoo 에서 round-trip 으로 이름·ID 같음 확인). 그래서 `load.sh` 의 retag 는 필요 없음.
GPU 점검 주의: geonsoo host driver 535 (CUDA 12.2) 에서는 image 의 cu126 torch 가 GPU 를 못 봄 (Error 804; GeForce 는 forward compatibility 미지원). 그래서 `image_smoke.sh` 의 GPU 부분 (cuRobo FK, Vulkan render) 은 H100·A100 에 load 한 뒤 돌린다. CPU 부분은 geonsoo 에서 통과, cuobjdump 로 cuRobo .so 에 sm_80/sm_89/sm_90 SASS + sm_90 PTX 확인.

| 항목 | 값 |
|---|---|
| base image | `junwha/ddiff-base:cu12.4.1-py3.10-torch-251214` (대상 서버에 **같은 image ID** 로 있어야 ddiff load 가 됨) |
| python · torch | `/ddiff-base/py3.10-torch2.9.0/.venv/bin/python` · torch 2.9.0+cu126 + torchvision 0.24.0+cu126 (base CUDA 12.4.1) |
| 더한 것 | `requirements.txt` (공식 base+simulation pin, torch 줄 뺌) + `constraints-sim.txt` (돌던 conda env 의 pip freeze), apt (Vulkan·EGL·GL·ffmpeg·git·g++·ninja), Vulkan ICD json |
| forks (image 안 고정 자리) | `/opt/embodisteer/third_party/maniskill` (856cebe6, `-e --no-deps`), `/opt/embodisteer/third_party/curobo` (dc5840e7, `-e --no-build-isolation`, `TORCH_CUDA_ARCH_LIST="8.0;8.9;9.0+PTX"`) |
| code ROOT | image 에 **넣지 않음** (run 때 mount; vd_jepa 와 같음) |
| tar | `ddiff/parksol-rb-embody_v0.ddiff.tar.gz` (+ `.sha256`) = `ddiff diff <base> parksol/rb:embody_v0`. 예상 1.2–2 GB (압축 전 layer ~3.5 GB: pip ~2.4 GB 중 warp 356M·ray 162M·opencv 166M·scipy 109M, forks ~0.7 GB, apt ~0.3 GB) |

## torch 결정 (공식 pin 과 다름)
- 공식 `environment/base-requirements.txt` 는 `torch==2.7.1+cu128`, `torchvision==0.22.1+cu128`. 로컬 conda env (`../envs/embodisteer-sim`) 도 이것.
- **cu128 은 H100 서버에서 못 씀**: H100 driver 565.57.01 = CUDA ≤ 12.7 (cu128 은 driver ≥ 570 필요). A100 (570.133.07) 은 되지만 image 하나로 두 서버를 쓰므로 버림.
- 그래서 base 의 **torch 2.9.0+cu126** 을 그대로 쓴다 (`constraints-base.txt` 로 고정 → torch·nvidia-* 를 다시 깔지 않아 ddiff 가 작음). torchvision 은 torch 2.9.0 짝인 **0.24.0+cu126** (base 에 없을 때만 cu126 index 에서 `--no-deps`).
- 영향 확인: EmbodiSteer 코드의 `torch.load(..., pickle_module=dill)` 동작 (weights_only 기본값) 은 2.6 부터 같아 2.7.1 ↔ 2.9.0 차이 없음. `torch.compile` 은 `_common.sh` 가 `TORCHDYNAMO_DISABLE=1`. cuRobo 는 image 안에서 torch 2.9.0 에 맞춰 새로 compile (nvcc 12.4 ↔ torch cu126: major 만 맞으면 됨). 2.7.1 로 학습한 ckpt 는 2.9.0 에서 load 됨.
- 수치가 공식과 bit-단위로 같지는 않음 (cuDNN·kernel 버전). 논문 재현 판단은 seed 여러 개 평균으로.
- 대안 (Dockerfile 끝 주석): `torch==2.7.1+cu126 torchvision==0.22.1+cu126` — 공식 버전 번호를 지키며 driver 565 에서 돎. 대가: torch+nvidia 전체를 다시 깔아 tar 가 3–4 GB 커짐. 공식 cu128 그대로는 H100 에서 **불가**.
- numpy·Pillow 는 vd_jepa 와 달리 base 에서 고정하지 않음: EmbodiSteer 가 `numpy==1.26.4` (zarr 2.16/numcodecs 0.11/numba), `Pillow==11.0.0` 을 요구.

## 파일
- `Dockerfile` : 위 표. ENV 없음, layer 에 cache 없음 (`uv --no-cache`, apt lists·build/·/tmp 지움). cuRobo 는 `.git` 이 없어서 `SETUPTOOLS_SCM_PRETEND_VERSION_FOR_NVIDIA_CUROBO=0.0.post1.dev68` (로컬 env 와 같은 version) 을 RUN 줄에.
- `prepare_context.sh [ROOT]` : `ROOT/baselines/EmbodiSteer/third_party/src/{maniskill,curobo}` → `env/_context/third_party/` (rsync; `.git`, `build/`, `dist/`, `*.egg-info`, `__pycache__`, `*.so` (로컬 torch 2.7.1 로 만든 cuRobo kernel — 반드시 빼야 함), ManiSkill `docs/`·`figures/` 뺌; ~0.7 GB), Vulkan json 3개 → `env/_context/vulkan/`. fork commit 이 `third_party/manifest.yaml` 과 다르면 멈춤 (FORCE=1). network 안 씀.
- `build.sh` : prepare_context → `docker build -t parksol/rb:embody_v0 env/` → `ddiff diff <base> <tag>` → `env/ddiff/parksol-rb-embody_v0.ddiff.tar.gz` (tag 의 `/`·`:` → `-`; TARGET 을 진짜 tag 로 고침) + `.sha256`, `IMAGE.json` 의 `ddiff_tar_bytes` 채움. `DRY_RUN=1` 은 명령만.
- `load.sh` : sha256 확인 → `ddiff load` → (이름 다르면) `docker tag` → docker run 예 출력. `DRY_RUN=1`.
- `requirements.txt` (top-level pin + 이유 주석), `constraints-sim.txt` (돌던 env 의 freeze, torch stack·fork·torch 의 자체 deps 뺌), `.dockerignore` (ddiff tar 를 context 로 안 보냄).
- 점검: `bash shells/others/check/image_smoke.sh` (ROOT 에서; image 안에서 import → SAPIEN CPU physics → GPU 있으면 cuRobo FK kernel·ManiSkill Vulkan render → workflow yaml 생성 + `run_sim_workflow.py --stage all --dry-run`). `--inside` 는 container 안에서 직접. 이 서버 conda env 로 `--inside` 전 단계 PASS 확인 (2026-12-03).

## build 서버 (geonsoo) 에서 할 일
```bash
# 0. (이 서버에서) rb 를 옮김 — env, ori_rb_0 code 만; envs/cache/datasets·ckpt·workdir 는 빼도 됨 (fork 는 ori_rb_0 안에 있어야 함)
rsync -a --exclude envs --exclude cache --exclude env_logs --exclude 'ori_rb_0/datasets' --exclude 'ori_rb_0/ckpt' --exclude 'ori_rb_0/workdir' \
  /mnt/aix25201/parksol/rb/ geonsoo:~/Desktop/Datasets/Parksol/rb/
# 1. build + ddiff (geonsoo, rb/ 에서; ddiff = DockerDiff, local registry registry:2.8.3 필요 → 없으면 `ddiff server`)
cd ~/Desktop/Datasets/Parksol/rb
docker image inspect junwha/ddiff-base:cu12.4.1-py3.10-torch-251214 --format '{{.Id}}'   # 대상 서버와 같은 ID 인지 적어 두기
DRY_RUN=1 bash env/build.sh && bash env/build.sh          # DDIFF_BIN=<ddiff 경로> 필요하면
# 2. build 서버에서 바로 확인 (RTX 4090 = sm_89 → arch list 에 8.9 넣어 둠)
bash ori_rb_0/shells/others/check/image_smoke.sh          # GPUS=all 기본 (nvidia-smi 있으면)
# 3. 대상 서버로: env/ddiff/parksol-rb-embody_v0.ddiff.tar.gz{,.sha256} + env/ + ori_rb_0 (+ datasets/maniskill_assets ~8 GB)
#    대상 서버 rb/ 에서:  bash env/load.sh   → 출력된 docker run 으로 들어가서  bash shells/others/check/image_smoke.sh --inside
```
- cuRobo build 는 base 의 `/usr/local/cuda/bin/nvcc` 를 씀. 없으면 RUN 이 바로 멈춤 → 그때는 그 RUN 앞에 `apt-get install cuda-nvcc-12-4 cuda-cudart-dev-12-4 libcublas-dev-12-4 libcusparse-dev-12-4 libcusolver-dev-12-4 libcurand-dev-12-4` (+ `rm -rf /var/lib/apt/lists/*`) 를 넣는다 (CUDA apt repo 가 base 에 있어야 함).
- `vulkan-tools` 는 있으면 깔고 (vulkaninfo 로 확인용) 없으면 넘어감.
- SAPIEN PhysX **GPU** 라이브러리 (`~/.sapien/physx/.../libPhysXGpu_64.so`, 첫 `physx.enable_gpu()` 때 github 에서 받음) 는 넣지 않음: EmbodiSteer workflow·eval 은 전부 `physx_cpu`. `physx_cuda` 를 쓰려면 이 서버의 `~/.sapien/physx/105.1-physx-5.3.1.patch0/` (237 MB) 를 container 의 `$HOME/.sapien/physx/` 에 mount.

## 실행 (대상 서버)
- `docker run --gpus all -e NVIDIA_DRIVER_CAPABILITIES=all ...` — `all` (= graphics 포함) 이어야 Vulkan (SAPIEN 카메라 render) 이 됨. `compute,utility` 만이면 render 에서 죽음.
- mount: code ROOT → `/workspace/root` (`-w /workspace/root`), ManiSkill asset (`ROOT/datasets/maniskill_assets`, 지금 8.3 GB) — ROOT 안이면 ROOT mount 로 충분, 밖이면 `-v <dir>:/workspace/ms_assets:ro -e MS_ASSET_DIR=/workspace/ms_assets` (load.sh 가 알아서 붙임). image 에 ENV 없음.
- driver: cu12.x → driver ≥ 525 (cu126 은 ≥ 560 권장; H100 565 / A100 570 모두 OK). Docker 20.10 (A100) 은 `--gpus` 지원 (nvidia-container-toolkit 필요).
- `_common.sh` 의 python: `ES_PY` > `../envs/embodisteer-sim/bin/python` (있으면) > image python `/ddiff-base/py3.10-torch2.9.0/.venv/bin/python` (container 안은 conda env 가 없으니 자동으로 이것). 2026-12-03 에 바꿈 (conda env 가 있는 이 서버에서는 동작 그대로).
- **주의 GPU 규칙**: `_common.sh` 는 `GPU` 가 2 또는 3 이 아니면 멈춤 (이 서버 규칙). container 안에서는 보이는 GPU 번호가 0 부터라, `--gpus all` 로 넣고 `GPU=2` (또는 3) 를 주면 그 서버의 물리 2·3 번을 씀. 다른 번호를 쓰려면 `_common.sh` 의 이 검사를 서버별로 풀어야 함 (아직 안 고침).
