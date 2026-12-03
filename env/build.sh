#!/bin/bash
# =====================================================================================================
# env: Dockerfile → image ${TAG} → ddiff tar (base 대비 바뀐 layer 만) → env/ddiff/   (바깥망 서버에서, 사람이 실행)
#   Run:     bash env/build.sh               (TAG=…, DDIFF_BIN=<DockerDiff 의 ddiff>, DDIFF_PORT=5000)
#   Dry-run: DRY_RUN=1 bash env/build.sh
#   순서:    env/prepare_context.sh ROOT (forks → env/_context/) → docker build -t ${TAG} env/ → ddiff diff ${BASE} ${TAG} → env/ddiff/<tar> + .sha256
#   ddiff 는 local registry (registry:2.8.3, :${DDIFF_PORT}) 가 필요하다: 없으면 `ddiff server` 로 띄운다.
#   base image ID 가 오프라인 서버와 같아야 load 된다 (env/README.md).
# =====================================================================================================
set -o pipefail
_code_root() {   # _code_root <폴더>: 그 폴더가 code ROOT (utils_local/ + shells/) 이면 그것, 아니면 그 아래 code 폴더가 하나일 때 그것 (rb/env 옆 rb/ori_rb_0)
  local p="$1" c r="" n=0
  [[ -d "${p}/utils_local" && -d "${p}/shells" ]] && { echo "${p}"; return 0; }
  for c in "${p}"/*/; do c="${c%/}"; [[ -d "${c}/utils_local" && -d "${c}/shells" ]] && { r="${c}"; n=$((n + 1)); }; done
  (( n == 1 )) && echo "${r}"
}
ENVD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"; ROOT="${ROOT:-$(_code_root "$(dirname "${ENVD}")")}"   # env 는 ROOT 옆 (rb/env, rb/ori_rb_0)
[[ -n "${ROOT}" ]] || { echo "Error: env 위 폴더에서 code ROOT (utils_local/ + shells/) 를 하나로 못 정함 → ROOT=<code 폴더> 를 주세요" >&2; exit 2; }
j() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "${ENVD}/IMAGE.json" "$1"; }
TAG="${TAG:-$(j tag)}"; BASE="$(j base)"; DDIFF_BIN="${DDIFF_BIN:-ddiff}"; DRY_RUN="${DRY_RUN:-0}"
run() { echo "+ $*"; [[ "${DRY_RUN}" == 1 ]] || "$@"; }
echo "[build] base=${BASE} tag=${TAG} context=${ENVD}"
if [[ -f "${ENVD}/prepare_context.sh" ]]; then run bash "${ENVD}/prepare_context.sh" "${ROOT}" || exit 1; fi
run docker build -t "${TAG}" "${ENVD}" || exit 1
mkdir -p "${ENVD}/ddiff"
run bash -c "cd '${ENVD}/ddiff' && '${DDIFF_BIN}' diff '${BASE}' '${TAG}'" || exit 1
made="${ENVD}/ddiff/$(echo "${TAG}" | sed 's#/#--#g; s#:#-#g').tar.gz"
want="${ENVD}/ddiff/$(echo "${TAG}" | tr ':' '-').ddiff.tar.gz"
[[ "${DRY_RUN}" == 1 ]] || { [[ -f "${made}" ]] && mv -f "${made}" "${want}"; (cd "${ENVD}/ddiff" && sha256sum "$(basename "${want}")" > "$(basename "${want}").sha256"); }
[[ "${DRY_RUN}" == 1 ]] || python3 - "${ENVD}/IMAGE.json" "$(basename "${want}")" "$(stat -c %s "${want}" 2>/dev/null || echo 0)" <<'PY'
import json, sys
p, name, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
d = json.load(open(p)); d["ddiff_tar"] = name; d["ddiff_tar_bytes"] = size
json.dump(d, open(p, "w"), indent=1, ensure_ascii=False)
PY
echo "[Done] ${want} (+ .sha256); env/IMAGE.json 의 ddiff_tar·ddiff_tar_bytes 갱신. 옮기기·HF 올리기는 따로 (사용자 확인 뒤)"
