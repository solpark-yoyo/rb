# rb — EmbodiSteer 재현 실험 폴더 (vd_jepa ori 형식)

이 폴더 (= ROOT, `utils_local/` 과 `shells/` 가 있는 곳) 하나로 실험이 돈다. 모든 명령은 ROOT 에서 실행하고, 모든 경로는 ROOT 기준이다.
대상: EmbodiSteer (arXiv 2606.12965, CoRL 2026), 공식 code `github.com/frankWang67/EmbodiSteer`. 결과 기록은 노션 "Experiment" 페이지.

## 폴더

| 폴더 | 내용 |
|---|---|
| `baselines/EmbodiSteer/` | 공식 code 사본 (고치지 않음). `third_party/src/{maniskill,curobo}` = manifest 에 고정된 fork |
| `ckpt/trained_ckpt/` | 직접 학습한 Diffusion Policy: `embodisteer/<task>/<n_demo>/seed=S/` (공식 ckpt 미공개) |
| `datasets/` | ManiSkill 데모: `maniskill/<task>/{raw h5, *.zarr.zip}` |
| `examples/` | 조건 입력 (workflow·policy yaml 사본 등) |
| `utils_local/embodisteer_repro/` | 우리 code: 논문 표 파싱, 결과 모으기, 노션 표 생성 |
| `utils_local/check/` | 점검 (env check, smoke) |
| `shells/{online,offline}/{exp_main,exp_add}/<묶음>/<주장>.sh` | 실행 입구 (online = aigpu07102 RTX 6000 Ada) |
| `shells/others/` | 공통·몸통 (`_common.sh`, `<의미 이름>_body.sh`), `others/check/` 점검 |
| `workdir/online/exp_main/...` | 결과만 |
| `research_log/embodisteer/` | 논문 PDF·텍스트, 논문 표 (`paper_table*.{md,json}`), 계획·기록 |
| `../envs/embodisteer-sim/` | conda env (prefix). `../cache/` pip·conda cache, `../env_logs/` 설치 log |
