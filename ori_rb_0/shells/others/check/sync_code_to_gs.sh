#!/usr/bin/env bash
# Code update flow (user rule 2026-12-03): edit on aigpu07102 (A6000 server) -> commit -> push GitHub -> mirror to geonsoo.
# Flow: A6000 edit -> commit -> push GitHub -> geonsoo fetches from GitHub (read-only deploy key).
# Run (from anywhere): bash ori_rb_0/shells/others/check/sync_code_to_gs.sh ["commit message"]
#   no message: only push + mirror what is already committed (refuses if the tree is dirty).
# Env: GS_HOST (geonsoo@116.122.255.90) GS_PORT (11134) GS_DIR (Desktop/Datasets/Parksol/rb)
#      GS_ASKPASS: optional askpass script for password login (kept outside the repo); key login is used if it works.
#      DRY_RUN=1 prints commands only.
set -euo pipefail
RB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"; cd "$RB"
GS_HOST="${GS_HOST:-geonsoo@116.122.255.90}"; GS_PORT="${GS_PORT:-11134}"; GS_DIR="${GS_DIR:-Desktop/Datasets/Parksol/rb}"
run() { echo "+ $*"; [[ "${DRY_RUN:-0}" == 1 ]] || "$@"; }
if [[ $# -ge 1 ]]; then run git add -A; git diff --cached --quiet || run git commit -qm "$1"; fi
[[ -z "$(git status --porcelain)" ]] || { echo "Error: uncommitted changes; pass a commit message" >&2; exit 2; }
run git push -q origin HEAD
SSH=(ssh -p "${GS_PORT}" -o ConnectTimeout=15)
if [[ -n "${GS_ASKPASS:-}" ]]; then export SSH_ASKPASS="${GS_ASKPASS}" SSH_ASKPASS_REQUIRE=force DISPLAY="${DISPLAY:-:0}"; SSH+=(-o PubkeyAuthentication=no); fi
# geonsoo rb is a git clone (remotes: ewha = this server over ssh, origin = GitHub). Update it by git, not rsync:
# stash any local edits (kept, not lost), fetch main from GitHub (origin; this server = ewha only as fallback), hard-reset to it.
REMOTE_CMD="cd ${GS_DIR} && { git diff --quiet && git diff --cached --quiet || git stash push -m \"pre-sync \$(date +%F_%T)\"; } \
 && { git fetch -q origin main || git fetch -q ewha main; } && git reset -q --hard FETCH_HEAD && git log --oneline -1"
run "${SSH[@]}" "${GS_HOST}" "${REMOTE_CMD}" < /dev/null
echo "[Done] $(git log --oneline -1) -> GitHub + ${GS_HOST}:${GS_DIR}"
