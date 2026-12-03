#!/bin/bash
# =====================================================================================================
# env: docker build context 준비 (network 없음) — pinned forks + Vulkan ICD json 을 env/_context/ 로 복사
#   Run:     bash env/prepare_context.sh [ROOT]      (build.sh 가 먼저 부름; ROOT = code 폴더 ori_rb_0, 기본 env 옆에서 찾음)
#   Dry-run: DRY_RUN=1 bash env/prepare_context.sh
#   만드는 것: env/_context/third_party/{maniskill,curobo}/  (.git, build/, dist/, *.egg-info, __pycache__, *.so, maniskill docs/figures 뺌)
#              env/_context/vulkan/{nvidia_icd,nvidia_layers,10_nvidia}.json   (maniskill fork 의 docker/)
#              env/_context/FORKS.txt   (fork 이름, commit (.git 있으면 git, 없으면 '?'), manifest commit)
#   fork commit 이 third_party/manifest.yaml 과 다르면 멈춤 (FORCE=1 로 무시)
# =====================================================================================================
set -o pipefail
_code_root() {   # _code_root <폴더>: 그 폴더가 code ROOT (utils_local/ + shells/) 이면 그것, 아니면 그 아래 code 폴더가 하나일 때 그것
  local p="$1" c r="" n=0
  [[ -d "${p}/utils_local" && -d "${p}/shells" ]] && { echo "${p}"; return 0; }
  for c in "${p}"/*/; do c="${c%/}"; [[ -d "${c}/utils_local" && -d "${c}/shells" ]] && { r="${c}"; n=$((n + 1)); }; done
  (( n == 1 )) && echo "${r}"
}
ENVD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"; ROOT="${1:-${ROOT:-$(_code_root "$(dirname "${ENVD}")")}}"
[[ -n "${ROOT}" && -d "${ROOT}" ]] || { echo "Error: code ROOT 를 못 정함 → bash env/prepare_context.sh <ROOT>" >&2; exit 2; }
SRC="${ROOT}/baselines/EmbodiSteer/third_party/src"; MAN="${ROOT}/baselines/EmbodiSteer/third_party/manifest.yaml"
CTX="${ENVD}/_context"; DRY_RUN="${DRY_RUN:-0}"; FORCE="${FORCE:-0}"
run() { echo "+ $*"; [[ "${DRY_RUN}" == 1 ]] || "$@"; }
for f in maniskill curobo; do [[ -f "${SRC}/${f}/setup.py" ]] || { echo "Error: fork 없음 ${SRC}/${f} (python scripts/bootstrap_third_party.py --profile simulation 로 받기)" >&2; exit 2; }; done
want() { awk -v k="  $1:" '$0==k{f=1;next} f&&/^    commit:/{print $2; exit}' "${MAN}"; }
have() { git -C "${SRC}/$1" rev-parse HEAD 2>/dev/null || echo "?"; }
echo "[prepare_context] ROOT=${ROOT} → ${CTX}"
for f in maniskill curobo; do
    w="$(want "${f}")"; h="$(have "${f}")"; echo "  ${f}: have ${h} manifest ${w}"
    if [[ "${h}" != "?" && "${h}" != "${w}" && "${FORCE}" != 1 ]]; then echo "Error: ${f} commit ${h} ≠ manifest ${w} (FORCE=1 로 무시)" >&2; exit 3; fi
done
EXCL=(--exclude=.git --exclude=.github --exclude=/build/ --exclude=/dist/ --exclude='*.egg-info' --exclude=__pycache__ --exclude='*.pyc' --exclude='*.so' --exclude=.ipynb_checkpoints)
run mkdir -p "${CTX}/third_party" "${CTX}/vulkan" || exit 1
run rsync -a --delete "${EXCL[@]}" --exclude=/docs/ --exclude=/figures/ "${SRC}/maniskill/" "${CTX}/third_party/maniskill/" || exit 1
run rsync -a --delete "${EXCL[@]}" "${SRC}/curobo/" "${CTX}/third_party/curobo/" || exit 1
for j in nvidia_icd.json nvidia_layers.json 10_nvidia.json; do run cp -f "${SRC}/maniskill/docker/${j}" "${CTX}/vulkan/${j}" || exit 1; done
if [[ "${DRY_RUN}" != 1 ]]; then
    { echo "# made $(date '+%F %T') from ${SRC}"; for f in maniskill curobo; do echo "${f} have=$(have "${f}") manifest=$(want "${f}")"; done; } > "${CTX}/FORKS.txt"
    du -sh "${CTX}/third_party/"* 2>/dev/null
fi
echo "[Done] prepare_context → ${CTX}"
