#!/usr/bin/env bash
# Recreate ori_rb_0/baselines/EmbodiSteer (official code, not tracked in git) at the pinned commit,
# plus the ManiSkill / cuRobo forks at the commits in its third_party/manifest.yaml. Idempotent.
# Run: bash shells/others/check/fetch_baselines.sh   (from ori_rb_0)   DRY_RUN=1 prints only.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ES_URL=https://github.com/frankWang67/EmbodiSteer.git
ES_COMMIT=8a0515865b7614de57664435c3c9d15bab3777a4
declare -A FORK_URL=([maniskill]=https://github.com/frankWang67/ManiSkill.git [curobo]=https://github.com/frankWang67/curobo.git)
declare -A FORK_COMMIT=([maniskill]=856cebe6dabedb58032e82796c09d8a5acc49c68 [curobo]=dc5840e7552a8ba9fa210237b554cb6d3bbf4bf2)
run() { echo "+ $*"; [[ "${DRY_RUN:-0}" == 1 ]] || "$@"; }
pin() {  # pin <dir> <url> <commit>
  local d="$1" u="$2" c="$3"
  if [[ -d "$d/.git" ]]; then
    [[ "$(git -C "$d" rev-parse HEAD)" == "$c" ]] && { echo "ok  $d @ ${c:0:8}"; return; }
    run git -C "$d" fetch -q origin && run git -C "$d" checkout -q --detach "$c"
  else
    run git clone -q --no-checkout "$u" "$d" && run git -C "$d" checkout -q --detach "$c"
  fi
}
ES="${ROOT}/baselines/EmbodiSteer"
pin "$ES" "$ES_URL" "$ES_COMMIT"
for n in maniskill curobo; do pin "$ES/third_party/src/$n" "${FORK_URL[$n]}" "${FORK_COMMIT[$n]}"; done
echo "[Done] baselines ready. Install: see env/README.md (Docker) or EmbodiSteer docs/installation.md (conda)."
