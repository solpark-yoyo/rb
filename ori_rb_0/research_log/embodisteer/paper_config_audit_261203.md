# 논문 설정 대 실행 설정 점검 (2026-12-03)
사용자 규칙 (12-03 02:01 갱신): EmbodiSteer 공식 repo config 기준으로 맞춘다 (논문 결과 재현 목적). 아래는 논문 본문·Table 3 과 대조.

| 항목 | 논문 | 실행 | 상태 |
|---|---|---|---|
| 데모 | 태스크당 200, floating gripper, obstacle 없음 (§5.1) | 공식 repo: Faucet·Coffee floating 200, PlaceToast 5 로봇 (panda·xarm6·xarm7·ur5·floating) × 40 | PlaceToast 만 논문 본문과 다름 (repo 주석: 5 로봇 데모가 더 잘 됨). 사용자 지정으로 repo 따름; floating 판은 COLLECT_ROBOTS=floating |
| Obs / action / 실행 horizon | 2 / 16 / 16 (sim) | 2 / 16 / steps_per_inference=0 → ckpt horizon 16 | 맞음 |
| backbone | CLIP ViT-B/16 timm, finetune | 공식 hydra 같음 | 맞음 |
| U-Net / step embed / train T | [256,512,1024] / 128 / 50 squaredcos | 같음 | 맞음 |
| DDIM steps | 16 | 16 | 맞음 |
| epochs / batch | 120 / 128 | 120 / 128 | 맞음 |
| optimizer | AdamW 3e-4, (0.95,0.999), wd 1e-6, cosine 2000 warmup, EMA 0.9999 | 같음 | 맞음 |
| augmentation | crop 0.95, jitter 0.3/0.4/0.5/0.08 | 같음 | 맞음 |
| 평가 | 9 로봇 × 100 ep, unseeded reset, Fail@All COR | 같음 | 맞음 |
| γ (CBF) | 기본 1.0 (Fig 11); Table 5 "per-task main setting" | Faucet·Coffee 1.0, PlaceToast 1.5 (공식) | PlaceToast: Table 1 74.8 ≈ Fig 11 γ=1.5 (≈75), γ=1.0 은 71.8 (Table 7·8) → 본 표는 1.5 가 논문 수치와 일치. γ sweep 에서 1.0 도 돌림 |
| λ_cbf | 0.01 (λ=0 행 있음) | 0.01; λ=0 은 loader 가 막아 1e-6 | λ=0 행만 근사 |
| 마지막 ckpt | 120 epoch | 공식 code checkpoint_every 10 → epoch 110 ckpt | 공식 code 와 같음 (저자도 같은 code) |
| 3 seed | 평가 seed 3 회, 같은 정책 | eval-0/1/2 재실행 (seed 인자 없음) | 맞음 |
