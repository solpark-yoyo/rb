import re, json, sys
txt = open(sys.argv[1]).read().split('Table 5: Full per-robot')[1].split('C.3   Repeated')[0]
segs = re.split(r'T URN O N FAUCET|M AKE C OFFEE', txt)
tasks = ['PlaceToast','TurnOnFaucet','MakeCoffee']
methods = ['wo_EE','wo_Joint','EE','EE_Sampling','EE_CBF','Joint_CG','EmbodiSteer']
pat = re.compile(r'(UR5|Panda|xArm6|xArm7|iiwa7|Gen3-6D|Gen3-7D|Rizon4|Sawyer|Avg\.)\s+(\d+\.\d)%\s+([\d.]+)\s+(–|\d+\.\d%)')
out = {}
for t, s in zip(tasks, segs):
    rows = pat.findall(s); assert len(rows) == 70, (t, len(rows))
    out[t] = {}
    for i, m in enumerate(methods):
        blk = rows[i*10:(i+1)*10]
        out[t][m] = {r[0].rstrip('.'): [float(r[1]), float(r[2]), None if r[3]=='–' else float(r[3][:-1])] for r in blk}
        assert 'Avg' in out[t][m] and len(out[t][m]) == 10
json.dump(out, open(sys.argv[2], 'w'), indent=1)
print(out['PlaceToast']['EmbodiSteer']['Avg'], out['MakeCoffee']['wo_Joint']['Avg'])
