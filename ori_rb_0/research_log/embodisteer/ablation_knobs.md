# EmbodiSteer 시뮬레이션 ablation — 공식 code 로 어떻게 돌리나 (2026-12-03)

경로는 ROOT 기준. `ES/` = `baselines/EmbodiSteer/` (공식 code, 고치지 않음), `MS/` = `ES/third_party/src/maniskill/mani_skill/`.
논문 줄 번호는 `research_log/embodisteer/paper/embodisteer.txt`. 논문 숫자 표: `paper_table5.json` (Table 1/5, Fig 4), `paper_ablation_tables.json` (Table 2/6/7/8/9; Fig 5/6/11 은 그림뿐, 숫자 없음).

공통: ablation 은 모두 **같은 학습 policy** (`ckpt/trained_ckpt/embodisteer/<task>/n_demo-200/seed-42/checkpoints/latest.ckpt`) 에 추론 설정만 바꾼다 (Fig 6 만 재학습). 정책 설정은 policy YAML (`ES/docs/policy_configuration.md` "To create an ablation, copy a checked-in profile, change the relevant YAML fields"), 실행 설정은 workflow YAML / CLI. 지표: TSR = `metrics.success_once_rate`, RWD = `avg_max_reward_per_episode`, COR = `fail_rate_all` (Fail@All, `ES/configs/experiments/paper.yaml` evaluation 절), robot 9 개 macro 평균. 표의 "default" 행은 main run (`embodisteer_beats_ee_with_obstacles.sh`, `eval-0`) 을 그대로 쓰고 다시 돌리지 않는다.

## 1. 평가 seed 반복 (Table 6, Table 2: 같은 policy, 3 run)

- **seed 인자가 없다.** `ES/eval_sim_single_robot.py:85-127` 의 click option 에 seed 없음; `:359` `env.reset()` 은 seed 없이 부름; `:480`, `:586` 과 `ES/run_sim_workflow.py:668` 은 `reset_protocol: unseeded_env_reset` 로 기록. `ES/docs/simulation.md` "The paper protocol uses unseeded env.reset()". `ES/configs/experiments/paper.yaml` `evaluation.reset_protocol: unseeded_env_reset`.
- 무작위성의 출처:
  - 초기 상태·장애물 배치는 task 의 `_initialize_episode` 에서 전역 `torch.rand` (`MS/envs/tasks/tabletop/make_iced_coffee.py:366-545`). seed 없는 reset 이면 `torch.random.fork_rng` 를 안 거침 (`MS/envs/sapien_env.py:942-947`) → process 의 torch 기본 generator. 이 env 의 torch 는 process 마다 다른 initial seed 를 씀 (확인: `python -c "import torch;print(torch.initial_seed())"` 두 번 → 다른 값). 병렬 env 는 forkserver subprocess (`ES/scripts_maniskill/utils.py:164`) 라 env 마다·run 마다 다름.
  - 단 ManiSkill 의 main RNG 는 생성 때 2022 로 고정 (`MS/envs/sapien_env.py:319-321`), seed=None reset 은 그대로 둠 (`:983-985`), `reconfiguration_freq=1` (`ES/scripts_maniskill/utils.py:133`) 의 reconfigure 는 그 RNG 에서 뽑은 episode seed 로 `torch.manual_seed` (`sapien_env.py:903-910`) → `_load_scene` 쪽 선택 (asset 등) 은 run 사이에 같은 순서. 초기 pose·장애물 활성·위치는 `_initialize_episode` 라 run 마다 다름.
  - diffusion 초기 noise 도 전역 torch RNG (seed 없음) → run 마다 다름.
  - obstacle noise wrapper 의 RNG 는 seed 없는 reset 이면 0 으로 seed (`ES/scripts_maniskill/obstacle_observation_noise.py:73-78`) → 병렬 env 10 개가 같은 noise 열을 씀 (Table 9 에만 해당).
- **실현:** 같은 명령을 run 디렉터리만 바꿔 다시 돌린다. `eval_methods_body.sh` 의 `EVAL_SEED=k` 는 이름표 (`eval-<k>`) 일 뿐. main run = `eval-0`, 추가 2 run = `eval-1`, `eval-2`. bit 재현은 안 됨 (논문도 같은 protocol).
- Table 2 std: Table 6 의 3 run 과제 평균 (64.2, 64.3, 61.4) → 63.3 ± 1.35 이므로 **모집단 std (ddof=0)**. `make_tables.py` 도 ddof=0.
- 입구: `shells/online/exp_main/embodisteer_sim/embodisteer_stable_over_eval_seeds.sh` (기본 METHODS = 5 방법 = Table 2; Table 6 만이면 `METHODS=embodisteer`).

## 2. CBF-QP constraint strength γ ∈ {0, 0.5, 1, 1.5, 2} (Fig 5 = TurnOnFaucet, Fig 11 = 3 과제)

- 필드: **`policy.guidance.scale`** (`ES/embodisteer/runtime_config.py:29` 기본 1.0, `:298` ≥ 0 검사 → 0 허용).
- 흐름: `ES/embodisteer/policies/embodisteer.py:57-69` `gamma = self._guidance_scale_at(...)` → `ES/embodisteer/policies/ee2joint.py:438-447` → `ES/embodisteer/guidance/schedule.py:22-45` (scale × logistic schedule) → `ES/embodisteer/guidance/cbf.py:56` `rhs = clamp((safety_margin - h) * scale, min=0)`, `:129-135` `dq = M⁻¹∇h · rhs/denom`.
- γ = 0 → rhs = 0 → dq = 0 정확히 → "joint-space denoising without collision guidance" (논문 l.507-508 과 일치). world collision 은 여전히 만듦 (시간만 듦).
- **차이:** 논문은 "default γ = 1.0" (l.1359-1376) 이라 하지만 공식 profile 은 `ES/configs/policy/place_toast/embodisteer.yaml` `scale: 1.5`, turn_faucet·make_iced_coffee 는 1.0. main run (Table 1) 은 공식 profile 그대로 → PlaceToast main run = γ 1.5 행. 입구 shell 은 과제별 공식 값과 같은 수준을 건너뛰고 (main run 재사용), `make_tables.py` 도 공식 yaml 에서 과제별 기본 γ 를 읽는다. 따라서 PlaceToast 는 γ=1.0 을 따로 돈다.
- variant YAML: `examples/policy/<task>/embodisteer/gamma-<g>.yaml` (공식 `ES/configs/policy/<task>/embodisteer.yaml` 사본에 scale 만 바꿈; `utils_local/embodisteer_repro/ablation_yaml.py`).
- 입구: `cbf_strength_trades_success_collision.sh`.

## 3. λ_cbf (Table 7) · guidance schedule (Table 8)

- λ_cbf: **`policy.guidance.cbf_lambda`** (`runtime_config.py:37` 기본 0.01) → `ee2joint.py:510` `regularization=self.guidance_cbf_lambda` → `cbf.py:13-32` metric `JᵀWJ + λI`. 3 과제 공식 profile 모두 0.01.
  - **λ = 0 은 공식 loader 가 거부** (`runtime_config.py:290-291` "must be positive"). 7-DoF 팔은 JᵀWJ (6 행) 가 특이라 λ=0 이면 `torch.linalg.solve` 가 실패할 것. → **1e-6 으로 대신** 돌리고 결과 dir 이름은 `cbf_lambda-0.000` (yaml 머리 주석에 기록). 논문 λ=0 행과 엄밀히 같지 않음.
  - 입구: `cbf_regularization_is_insensitive.sh` (0.010 은 main run 재사용).
- schedule: **`policy.guidance.use_schedule: false`** = constant γ_t = scale (`runtime_config.py:30`, `schedule.py:35-36`). scheduled = 공식 (`use_schedule: true`, midpoint 0.7, steepness 50; `schedule.py:8-19`). constant 는 과제별 공식 scale 을 씀 (PlaceToast 1.5; 논문은 "γ_t = γ = 1.0").
  - 입구: `scheduled_guidance_preserves_success.sh`.
- 참고: 논문 Table 7/8 의 PlaceToast default 행은 71.8/.812/6.9 로 Table 1 (74.8/.829/4.6) 과 다르다 (같은 설정의 별도 run 으로 보임). TurnOnFaucet·MakeCoffee default 행은 Table 1 과 같다. `make_tables.py` 는 각 표의 논문 값을 그대로 비교한다.

## 4. MakeCoffee 데모 수 {20, 50, 100, 200} (Fig 6 왼쪽)

- 공식 code 에 "N 개만 쓰기" 옵션 없음: `UmiDataset` 은 zarr 전체를 읽고 val_ratio 0.05 만 뗌 (`ES/diffusion_policy/dataset/umi_dataset.py:28-40,126-130`; `ES/configs/simulation/hydra/task/maniskill.yaml:93`).
- **새로 수집**: workflow `collection.total_trajectories = N` (`ES/run_sim_workflow.py:397-417`). 수집기는 seed 0 부터 (`MS/../multi_robot_data_collection.py:82,108`; 성공만 셈 `--only-count-success`) → N 개 수집 ≈ 200 개 수집의 앞 N seed (병렬 proc 의 seed 분배·replay 실패 차이 정도만 다름). 논문은 "retraining ... with 20, 50, 100, or 200 demonstrations" 라고만 함.
- 실현: `train_policy_body.sh N_DEMO=<N>` (data `datasets/maniskill/make_iced_coffee/n_demo-<N>/`, ckpt `.../n_demo-<N>/seed-42/`), 다음 `eval_methods_body.sh N_DEMO=<N> METHODS="ee post_hoc_cbf joint_gd embodisteer"` (논문 C.6: EE, EE w/ CBF, Joint w/ CG, EmbodiSteer). 학습 epoch 은 120 그대로 (논문에 다른 말 없음; 데이터가 적으면 step 수가 줄어듦).
- 입구: `demo_coverage_drives_success.sh SWEEP=quantity`.

## 5. MakeCoffee waypoint 다양성 {10, 33, 67, 100}% (Fig 6 오른쪽)

- 수집기는 로봇과 상관없이 `MS/examples/motionplanning/panda/run.py` (`multi_robot_data_collection.py:13`) → `MP_SOLUTIONS["MakeIcedCoffee-v1"]` (`run.py:33`) = `MS/examples/motionplanning/panda/solutions/make_iced_coffee.py::solve` (`:253`). `rng = np.random.default_rng(seed)` (`:301`).
- waypoint 무작위화 상수 (module 전역, `:39-49`, `:72-73`):
  | 상수 | 값 | 쓰는 곳 |
  |---|---|---|
  | `PRE_GRASP_Z_RANGE` | (0.06, 0.10) | `:355,464` |
  | `LIFT_DELTA_Z_RANGE` | (0.10, 0.18) | `:358` |
  | `ABOVE_CUP_Z_RANGE` | (0.08, 0.14) | `:497` |
  | `PLACE_XY_JITTER` | 0.012 | `:373` |
  | `DETOUR_RADIUS_RANGE` | (0.05, 0.12) | `:518,560` |
  | `DETOUR_XY_NOISE` | 0.015 | `:521` |
  | `CRUISE_EXTRA_Z_RANGE` | (0.03, 0.08) | `:523,537,566` |
  | `DETOUR_PROB` / `RETREAT_DETOUR_PROB` | 0.85 / 0.5 | `:508,530` / `:559` |
  | `GRASP_CLOSING_YAW_JITTER_RANGE` | (-0.6, 0.6) | `:323,437` |
  | `APPROACH_TILT_RANGE` | 0.26 rad | `:307,426` |
  | `PLACE_YAW_JITTER` | 0.35 rad | `:479` |
  | (inline, 못 바꿈) orbit radius U(0.03,0.08), orbit θ U(-π,π), retreat θ U(-π,π), detour side, gripper t | | `:517,531-532,553,561` |
- 공식 scale 인자 없음 → **공식 파일을 고치지 않고** import 후 module 상수를 덮어씀: `utils_local/embodisteer_repro/waypoint_diversity.py` + `waypoint_scale_hook/sitecustomize.py` (post-import hook). `EMBODISTEER_WAYPOINT_SCALE=s` 와 hook dir 이 `PYTHONPATH` 앞에 있으면 수집기 subprocess (`shell=True` `python ...`) 와 `mp.set_start_method("spawn")` (`run.py:183`) 자식 모두에서 적용 (각 process stderr 에 `[waypoint_scale_hook] pid=... scale=...` 출력). CPU 로 확인함 (s=0.1 → `PLACE_XY_JITTER 0.0012`, `PRE_GRASP_Z_RANGE (0.078, 0.082)` …).
- 규칙 (우리 해석, 논문은 "scaling the waypoint randomization ... to 10%, 33%, 67%, 100% of the original setting" 뿐): 대칭 jitter 진폭 ×s, (lo, hi) 범위는 중점 유지 반폭 ×s, 확률은 그대로 (`WAYPOINT_SCALE_PROBS=1` 이면 확률도 ×s). inline 값은 100% 그대로 남음 → 10% 에서도 orbit/retreat 각도 다양성은 남는다 (차이로 기록).
- 장애물·물체 초기 배치는 task (`_initialize_episode`) 쪽이라 손대지 않음 (논문: "diversity percentages measure waypoint randomization").
- 데모 수 200 고정, data tag `wpdiv-<pct>` (`datasets/maniskill/make_iced_coffee/n_demo-200_wpdiv-<pct>/`), 100% = main 데이터 (`n_demo-200`).
- 입구: `demo_coverage_drives_success.sh SWEEP=diversity`.

## 6. 장애물 추정 noise (Table 9) — 공식 지원

- CLI `--obstacle-observation-noise POS_STD_M SIZE_STD_M ROT_STD_RAD` (`ES/eval_sim_single_robot.py:109-120`, 검사 `:183-201`), workflow profile 필드 `obstacle_observation_noise` (`ES/run_sim_workflow.py:80,117-131,163-172,497-501`). 구현 `ES/scripts_maniskill/obstacle_observation_noise.py` (guidance 에 주는 장애물 정보만 흔듦, 장면은 그대로; episode 마다 새 noise).
- 논문: translation·extent std 5 / 10 mm, rotation std 3° → `[0.005, 0.005, 0.05236]`, `[0.010, 0.010, 0.05236]`. "extent" 를 공식 인자는 "full edge length" std 로 받음 (같은 값으로 둠).
- 입구: `obstacle_noise_degrades_success.sh` (MakeCoffee, EmbodiSteer). noise=0 행 = main run.

## 결과 위치 (make_tables.py 가 읽는 꼴)

```
workdir/online/exp_main/embodisteer_sim/<task>/<method>/<obstacle|no_obstacle>/n_demo-<N>[_wpdiv-<pct>]/seed-<S>/
    [ablation/<gamma|cbf_lambda|schedule|noise_mm>-<v>/]eval-<k>[.eps-<E>][.robots-...]/profiles/<profile>/<robot>/metrics.json
```
방법은 `metrics.json` 의 `policy_config` (inference_space / guidance / baseline_method) 와 `evaluation.obstacle` 로, 과제는 `evaluation.env_id` 로 정한다 (dir 이름에 기대지 않음). `.eps-<E>` (E≠100) smoke run 은 main 표에 안 들어감.

## 계산량 (eval job = 1 방법 × 1 robot × 100 episode)

| ablation | 학습 | eval job | episode |
|---|---|---|---|
| 평가 seed +2 run, 5 방법 (Table 2) | 0 | 2×5×3×9 = 270 (EmbodiSteer 만 Table 6: 54) | 27 000 (5 400) |
| γ (기본 제외 4 수준) | 0 | 4×3×9 = 108 | 10 800 |
| λ_cbf (기본 제외 7 수준) | 0 | 7×3×9 = 189 | 18 900 |
| schedule constant | 0 | 1×3×9 = 27 | 2 700 |
| 데모 수 20/50/100 | 수집 170 demo + 학습 3 | 3×4×9 = 108 | 10 800 |
| waypoint 10/33/67% | 수집 600 demo + 학습 3 | 3×4×9 = 108 | 10 800 |
| obstacle noise 5/10 mm | 0 | 2×9 = 18 | 1 800 |
| 합 | 6 학습 | 828 | 82 800 |

main run (Table 1: 7 행 × 3 과제 × 9 robot = 189 job) 은 별도. job 당 시간은 아직 잰 적 없음 (cuRobo 빌드 뒤 smoke 로 잴 것); JM2D 는 안 돌림 (논문도 시간만 보고).
