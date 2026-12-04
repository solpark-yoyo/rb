#!/usr/bin/env bash
# rerun_after.sh <pid> <entry shell> : wait for <pid> to exit, then rerun the entry shell once (same env; official --resume
# skips finished robot jobs and retries failed ones, e.g. a robot that hit a transient GPU OOM at start-up).
P="$1"; shift
while kill -0 "$P" 2>/dev/null; do sleep 120; done
echo "$(date '+%F %T') pid $P done -> rerun $*"; DETACH=0 bash "$@"
