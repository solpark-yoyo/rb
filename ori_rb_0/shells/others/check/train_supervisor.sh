#!/usr/bin/env bash
# Relaunch cartesian_policy_learns_each_task per task when its pipeline died before .train_done (max 5 tries each).
# Usage: TASK_GPUS="turn_faucet:2 place_toast:2 make_iced_coffee:3" bash shells/others/check/train_supervisor.sh
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"; cd "$ROOT"
TASK_GPUS="${TASK_GPUS:-turn_faucet:2 place_toast:2 make_iced_coffee:3}"
declare -A tries
while :; do
  alive=0
  for tg in $TASK_GPUS; do
    t=${tg%%:*}; g=${tg##*:}
    ls ckpt/trained_ckpt/embodisteer/$t/n_demo-200*/seed-42/.train_done >/dev/null 2>&1 && continue
    alive=1
    pid=$(grep "cartesian_policy_learns_each_task\.$t\.log" workdir/run.pid | tail -1 | awk '{print $1}')
    log="workdir/online/exp_main/embodisteer_sim/_logs/cartesian_policy_learns_each_task.$t.log"
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && [[ -f "$log" ]] && (( $(date +%s) - $(stat -c %Y "$log") > ${HANG_SEC:-2700} )); then
      echo "$(date '+%F %T') $t log silent > ${HANG_SEC:-2700}s (hung collector?) -> kill pgid $pid"
      kill -TERM -"$pid" 2>/dev/null; sleep 10
    fi
    if [[ -z "$pid" ]] || ! kill -0 "$pid" 2>/dev/null; then
      n=${tries[$t]:-0}; (( n >= 5 )) && continue
      tries[$t]=$((n+1))
      echo "$(date '+%F %T') relaunch $t on GPU$g (try $((n+1)))"
      DETACH=1 TASK=$t GPU=$g NUM_PROCS=12 bash shells/online/exp_main/embodisteer_sim/cartesian_policy_learns_each_task.sh
    fi
  done
  (( alive )) || { echo "$(date '+%F %T') all trained"; exit 0; }
  sleep 300
done
