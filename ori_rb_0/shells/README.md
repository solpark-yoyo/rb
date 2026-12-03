# shells — entry shells, bodies, checks (run from ROOT)

Common: `DRY_RUN=1` print only (bodies still run `run_sim_workflow.py --dry-run`, CPU), `DETACH=1` background (setsid nohup, pid in `workdir/run.pid`, log under `workdir/online/<exp>/embodisteer_sim/_logs/`), `GPU=2` (default) or `GPU=3` only — 0/1 are refused.
Interrupted runs resume with the same command: train stages are skipped by done-markers; eval uses the official `--resume` (finished `<robot>/metrics.json` skipped).
Exit codes: 0 ok, 1 some job failed (rest still ran), 2 bad input, 3 missing prerequisite (checkpoint), 130 signal.
Entry shell names state the claim; table numbers appear only in the mapping table below.

## Tree

```
shells/
  online/exp_main/embodisteer_sim/          entry shells (online = aigpu07102)
    cartesian_policy_learns_each_task.sh      collect 200 demos -> convert -> validate -> train 120 ep (per task)
    embodisteer_beats_ee_with_obstacles.sh    eval EE / EE w/ Sampling / EE w/ CBF / Joint w/ CG / EmbodiSteer, obstacles, 9 robots x 100 eps
    joint_matches_ee_without_obstacles.sh     eval EE / Joint (no guidance), obstacle-free, 9 robots x 100 eps
    smoke_pipeline_runs.sh                    tiny end-to-end (4 demos, 1 epoch, panda, 2 eps, EE + EmbodiSteer) -> workdir/online/exp_smoke
  online/exp_add/ · offline/{exp_main,exp_add}/   (same layout; ablations are added here by their own shells)
  others/
    _common.sh                              ROOT, PY (env prefix python, no conda run), GPU guard, MS_ASSET_DIR, PYTHONPATH, path helpers
    embodisteer/train_policy_body.sh        body: one task -> generated workflow YAML -> run_sim_workflow.py collect|convert|validate|train
    embodisteer/eval_methods_body.sh        body: one task x METHODS -> generated eval YAML -> run_sim_workflow.py --stage eval --resume
    check/                                  checks
```

Env-var interfaces are documented at the top of `others/_common.sh` and each body.

## Where things go (exp_main; smoke = same under `workdir/online/exp_smoke/embodisteer_sim/<task>/{_data,_ckpt}`)

| what | path |
|---|---|
| raw demos (h5) | `datasets/maniskill/<task>/n_demo-<N>[_<tag>]/collect_root/demos/<EnvId>/motionplanning/merged_data_<task>_<N>.h5` |
| UMI dataset | `datasets/maniskill/<task>/n_demo-<N>[_<tag>]/ManiSkill_<Env>_<N>.zarr.zip` (+ `_state/<stage>.done`) |
| checkpoint | `ckpt/trained_ckpt/embodisteer/<task>/n_demo-<N>[_<tag>]/seed-<S>/checkpoints/latest.ckpt` (+ `.train_done`) |
| eval results | `workdir/online/exp_main/embodisteer_sim/<task>/<method>/<obstacle\|no_obstacle>/n_demo-<N>[_<tag>]/seed-<S>/<RUN_ID>/{results.json,results.md,run_manifest.yaml,profiles/<method>/<robot>/metrics.json}` |
| generated YAMLs | `examples/workflows/<task>/n_demo-<N>[_<tag>]/seed-<S>/train_pipeline.yaml`, `examples/workflows/<task>/eval/<method>/obstacle=<bool>_eps=<N>_env=<E>.yaml` |

`-` not `=` in data/ckpt dirs: the official launcher passes `task.dataset_path=<path>` / `hydra.run.dir=<path>` to Hydra unquoted and Hydra rejects `=` inside a value.
`<tag>` = `robots-<a>+<b>` when the collection robots differ from the official YAML (e.g. `robots-floating` for place_toast), plus optional `DATA_TAG`.
`RUN_ID` default = `eval-<EVAL_SEED>` (+ `.eps-<N>` if N_EPS != 100, + `.robots-<a>-<b>` for a robot subset).

## Shell <-> paper mapping (table numbers only here)

| shell | paper | rows / what |
|---|---|---|
| `online/exp_main/embodisteer_sim/cartesian_policy_learns_each_task.sh` | prerequisite of Table 1, Table 5 (and all sim ablations) | the one EE diffusion policy per task (200 demos, 120 epochs) |
| `online/exp_main/embodisteer_sim/embodisteer_beats_ee_with_obstacles.sh` | Table 1 "w/" rows; Table 5 per-robot "w/" rows | EE, EE w/ Sampling, EE w/ CBF (post-hoc), Joint w/ CG, EmbodiSteer: TSR / RWD / COR |
| `online/exp_main/embodisteer_sim/joint_matches_ee_without_obstacles.sh` | Table 1 "w/o" rows; Table 5 per-robot "w/o" rows | EE, Joint |
| `online/exp_main/embodisteer_sim/smoke_pipeline_runs.sh` | — | pipeline smoke only |

Paper method name -> official profile key: EE = `ee`, Joint = `joint_no_guidance`, EE w/ Sampling = `batch_sampling`, EE w/ CBF = `post_hoc_cbf`, Joint w/ CG = `joint_gd`, EmbodiSteer = `embodisteer` (task-specific `configs/policy/<task>/<key>.yaml` when present).
Metrics (TSR / RWD / COR) come from `results.json` / per-robot `metrics.json` (`success_once_rate`, normalized dense reward, collision occurrence = Fail@All per `configs/experiments/paper.yaml`); the table script owns the exact key mapping.

## Protocol notes / known deviations

- Collection robots follow the official `full_pipeline.yaml`: place_toast uses 5 robots x 40 (panda, xarm6, xarm7, ur5, floating; the authors' comment says it works better), turn_faucet and make_iced_coffee use the floating gripper x 200. The paper text says floating gripper only; `COLLECT_ROBOTS=floating` gives that (separate `robots-floating` dirs).
- Demos are deterministic (motion planning seeds start at 0); `SEED` only changes `training.seed` (default 42 = official).
- Eval randomness: the official evaluator has no seed option; the paper protocol is unseeded `env.reset()`. With `physx_cpu`, each of the `num_env` sub-envs is a 1-env ManiSkill instance whose main RNG is fixed at construction (seed 2022), so (from code reading) the scene layouts are the same across runs and likely repeated across the parallel sub-envs; run-to-run differences come from the diffusion sampling noise. `EVAL_SEED` therefore only labels the run directory.
- DP training "resume" in the official workspace restarts the epoch loop from 0, so an interrupted training is moved aside (`seed-<S>.partial_<time>`) and restarted from scratch. `latest.ckpt` is written every 10 epochs (epochs 0,10,...,110 for 120 epochs) — upstream behaviour, unchanged.
