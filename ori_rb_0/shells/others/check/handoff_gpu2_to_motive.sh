#!/usr/bin/env bash
# User 2026-12-03 04:07Z: when rb's TurnOnFaucet training on GPU2 finishes, hand GPU2 to vd_jepa data curation (MOTIVE).
# Waits for the .train_done marker and for the training process to leave GPU2, then resumes the MOTIVE chain on GPU2
# with the same command it was stopped with (only GPU 3 -> 2). rb's TurnOnFaucet evaluation runs on GPU3 instead.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
until ls "${ROOT}"/ckpt/trained_ckpt/embodisteer/turn_faucet/n_demo-200*/seed-42/.train_done >/dev/null 2>&1; do sleep 300; done
# wait until no rb *training* process remains on GPU2 (rb evaluations may stay there; user 12-04: evals share GPU2 with MOTIVE)
while nvidia-smi --query-compute-apps=pid --format=csv,noheader -i 2 | xargs -r ps -o args= -p | grep -q "baselines/EmbodiSteer/train.py"; do sleep 60; done
echo "$(date '+%F %T') GPU2 free of rb training -> resume MOTIVE on GPU2"
cd /mnt/aix25201/parksol/vd_jepa/ori_vd_jepa_0 && ARMS='voe_ftwin wmreward_ftwin vjepa_feat_ftwin' STAGES='voe_ft wmr_ft select' \
  CONFIG=a6000_12h MOTIVE_MODE=online WD_MODE=online WD_EXP=exp_main GPU=2 NUM_GPUS=1 GPU_WAIT=0 YIELD_GPU=0 \
  OPENVID_ROOT=datasets/openvid/motive_root DETACH=1 bash shells/others/data_curation/motive_body.sh
echo "$(date '+%F %T') MOTIVE launched"
