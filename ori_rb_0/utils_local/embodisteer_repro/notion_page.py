import json
T5 = json.load(open('research_log/embodisteer/paper_table5.json'))
R = ['UR5','Panda','xArm6','xArm7','iiwa7','Gen3-6D','Gen3-7D','Rizon4','Sawyer','Avg']
M = [('wo_EE','w/o Obs · EE'),('wo_Joint','w/o Obs · Joint'),('EE','EE'),('EE_Sampling','EE w/ Sampling'),('EE_CBF','EE w/ CBF'),('Joint_CG','Joint w/ CG'),('EmbodiSteer','EmbodiSteer')]
P = '⏳'
def f(v):
    t,r,c = v
    return f"{t:.1f} / {r:.3f} / " + ('–' if c is None else f"{c:.1f}")
o = []
A = o.append
A('<callout icon="🧪" color="gray_bg">\nEmbodiSteer (arXiv 2606.12965, CoRL 2026) 시뮬레이션 재현. 코드 `github.com/frankWang67/EmbodiSteer`, 서버 aigpu07102 `/mnt/aix25201/parksol/rb`, GPU 2·3. 각 표는 **논문** 행과 **재현** 행을 나란히 두고, 재현 값은 실행이 끝나는 대로 채움 (⏳ = 아직). 표기: TSR(%) / RWD / COR(%). ≈ 표시는 논문 그림에서 눈으로 읽은 근사값.\n</callout>')
A('## 진행 상황')
A('- [ ] 환경 구축 (conda env, ManiSkill·cuRobo 포크)\n- [ ] 스모크 테스트\n- [ ] 데모 수집 200개 × 3 태스크\n- [ ] Diffusion Policy 학습 120 epoch × 3 태스크\n- [ ] 메인 평가 (9 로봇 × 100 에피소드 × 방법)\n- [ ] 3 seed 반복 평가\n- [ ] Ablation (데모 수·다양성, γ 민감도)')
A('## 프로토콜 차이 메모\n- 체크포인트 미공개 → 데모 수집·학습부터 직접 수행. 학습 seed·데모가 달라 논문과 정확히 같지 않음.\n- (실행하며 추가)')
# Table 1
A('## Table 1. 장애물 유무별 메인 결과 (9 로봇 평균)')
hdr = '| 장애물 | Method | 출처 | PlaceToast | TurnOnFaucet | MakeCoffee | Average |\n|---|---|---|---|---|---|---|'
rows = []
avg = {'wo_EE':'90.0 / .950 / –','wo_Joint':'90.7 / .950 / –','EE':'35.7 / .614 / 57.6','EE_Sampling':'38.4 / .635 / 54.8','EE_CBF':'57.0 / .722 / 17.9','Joint_CG':'30.1 / .505 / 33.5','EmbodiSteer':'64.2 / .777 / 11.5'}
for k,name in M:
    obs = 'w/o' if k.startswith('wo') else 'w/'
    nm = name.split(' · ')[-1]
    cells = [f(T5[t][k]['Avg']) for t in ['PlaceToast','TurnOnFaucet','MakeCoffee']]
    rows.append(f"| {obs} | {nm} | 논문 | " + ' | '.join(cells) + f" | {avg[k]} |")
    rows.append(f"| {obs} | {nm} | 재현 | {P} | {P} | {P} | {P} |")
A(hdr + '\n' + '\n'.join(rows))
# Fig 4
A('## Figure 4. PlaceToast 로봇별 비교 (5개 대표 로봇)\n논문 값은 Table 5에서 가져온 정확한 값 (TSR / COR).')
robots5 = ['Panda','xArm6','Gen3-7D','iiwa7','Sawyer']
rows = ['| Method | 출처 | ' + ' | '.join(robots5) + ' |', '|---|---|' + '---|'*5]
for k,name in M[2:]:
    rows.append(f"| {name} | 논문 | " + ' | '.join(f"{T5['PlaceToast'][k][r][0]:.0f} / {T5['PlaceToast'][k][r][2]:.0f}" for r in robots5) + ' |')
    rows.append(f"| {name} | 재현 | " + ' | '.join([P]*5) + ' |')
A('\n'.join(rows))
# Table 2
A('## Table 2. 장애물 있음, 3 태스크 × 9 로봇 평균, 평가 seed 3개 mean ± std')
t2 = [('EE','36.0±0.2','.614±.004','56.8±0.9'),('EE w/ Sampling','37.7±0.5','.621±.012','53.1±1.3'),('EE w/ CBF','57.2±0.6','.726±.005','18.3±0.3'),('Joint w/ CG','30.3±0.5','.503±.003','33.5±0.6'),('EmbodiSteer','63.3±1.4','.771±.011','11.7±0.8')]
rows = ['| Method | 논문 TSR | 논문 RWD | 논문 COR | 재현 TSR | 재현 RWD | 재현 COR |','|---|---|---|---|---|---|---|']
for n,a,b,c in t2: rows.append(f"| {n} | {a} | {b} | {c} | {P} | {P} | {P} |")
A('\n'.join(rows))
# Fig 6
A('## Figure 6. MakeCoffee 데모 수·다양성 ablation (TSR %, ≈ 그림 판독)')
A('**데모 수**')
rows = ['| Method | 출처 | 20 | 50 | 100 | 200 |','|---|---|---|---|---|---|']
for n,v in [('EE','≈10 | ≈19 | ≈22 | 22.2'),('EE w/ CBF','≈18 | ≈38 | ≈46 | 48.9'),('Joint w/ CG','≈1 | ≈12 | ≈19 | 22.4'),('EmbodiSteer','≈16 | ≈42 | ≈56 | 57.2')]:
    rows.append(f"| {n} | 논문 | {v} |"); rows.append(f"| {n} | 재현 | {P} | {P} | {P} | {P} |")
A('\n'.join(rows))
A('**waypoint 다양성 (원래 데이터 생성 대비 %)**')
rows = ['| Method | 출처 | 10 | 33 | 67 | 100 |','|---|---|---|---|---|---|']
for n,v in [('EE','≈3 | ≈5 | ≈15 | 22.2'),('EE w/ CBF','≈4 | ≈11 | ≈22 | 48.9'),('Joint w/ CG','≈2 | ≈4 | ≈9 | 22.4'),('EmbodiSteer','≈6 | ≈12 | ≈27 | 57.2')]:
    rows.append(f"| {n} | 논문 | {v} |"); rows.append(f"| {n} | 재현 | {P} | {P} | {P} | {P} |")
A('\n'.join(rows))
# Fig 5
A('## Figure 5. TurnOnFaucet 제약 강도 γ ablation (≈ 그림 판독)')
rows = ['| 지표 | 출처 | γ=0.0 | 0.5 | 1.0 | 1.5 | 2.0 |','|---|---|---|---|---|---|---|',
 '| TSR | 논문 | ≈42 | ≈48 | 60.6 | ≈55 | ≈52 |', f'| TSR | 재현 | {P} | {P} | {P} | {P} | {P} |',
 '| COR | 논문 | ≈54 | ≈39 | 27.1 | ≈25 | ≈25 |', f'| COR | 재현 | {P} | {P} | {P} | {P} | {P} |']
A('\n'.join(rows))
A('# Appendix')
# Table 5
A('## Table 5. 로봇별 전체 결과\n셀 = TSR / RWD / COR.')
for t in ['PlaceToast','TurnOnFaucet','MakeCoffee']:
    A(f'### {t}')
    rows = ['| Robot | 출처 | ' + ' | '.join(n for _,n in M) + ' |', '|---|---|' + '---|'*len(M)]
    for r in R:
        rows.append(f"| {'**Avg**' if r=='Avg' else r} | 논문 | " + ' | '.join(f(T5[t][k][r]) for k,_ in M) + ' |')
        rows.append(f"| {'**Avg**' if r=='Avg' else r} | 재현 | " + ' | '.join([P]*len(M)) + ' |')
    A('\n'.join(rows))
# Table 6
A('## Table 6. EmbodiSteer 3 seed 반복 평가 (같은 학습 정책)')
rows = ['| Task | Run | 논문 TSR | 논문 RWD | 논문 COR | 재현 TSR | 재현 RWD | 재현 COR |','|---|---|---|---|---|---|---|---|']
for t,vals in [('MakeCoffee',[('57.2','.670','2.8'),('57.9','.677','3.4'),('53.8','.649','4.2')]),('TurnOnFaucet',[('60.6','.833','27.1'),('62.0','.843','23.9'),('57.8','.809','29.3')]),('PlaceToast',[('74.8','.829','4.6'),('73.1','.818','5.4'),('72.6','.810','4.7')])]:
    for i,(a,b,c) in enumerate(vals): rows.append(f"| {t} | Run {i+1} | {a} | {b} | {c} | {P} | {P} | {P} |")
A('\n'.join(rows))
# Fig 11
A('## Figure 11. CBF-QP γ 민감도 (3 태스크, ≈ 그림 판독, γ=1.0 기본값)\n셀 = TSR / RWD×100 / COR.')
f11 = {'PlaceToast':['≈48 / 67 / 49','≈62 / 75 / 23','71.8 / 81 / 6.9','≈75 / 83 / 5','≈72 / 80 / 5'],
       'TurnOnFaucet':['≈42 / 77 / 54','≈48 / 80 / 39','60.6 / 83 / 27.1','≈55 / 82 / 25','≈52 / 81 / 25'],
       'MakeCoffee':['≈21 / 44 / 58','≈50 / 62 / 12','57.2 / 67 / 2.8','≈50 / 61 / 3','≈46 / 56 / 3']}
rows = ['| Task | 출처 | γ=0.0 | 0.5 | 1.0 | 1.5 | 2.0 |','|---|---|---|---|---|---|---|']
for t,v in f11.items():
    rows.append(f"| {t} | 논문 | " + ' | '.join(v) + ' |'); rows.append(f"| {t} | 재현 | " + ' | '.join([P]*5) + ' |')
A('\n'.join(rows))
open('research_log/embodisteer/notion_page.md','w').write('\n\n'.join(o))
print(len('\n\n'.join(o)))
