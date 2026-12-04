"""Build Notion content_updates (old_str/new_str) for the Experiment page from workdir _tables/per_robot_full.md.
Usage: python -m utils_local.embodisteer_repro.notion_fill <Task> > ops.json   (Task = PlaceToast|TurnOnFaucet|MakeCoffee)
Fills only methods whose 9 robots are all done. Cell format: TSR±CI / RWD / COR±CI (CI = 95%)."""
import json, re, sys
from pathlib import Path
TASK = sys.argv[1]
ROOT = Path(__file__).resolve().parents[2]
md = (ROOT / "workdir/online/exp_main/embodisteer_sim/_tables/per_robot_full.md").read_text()
ROB = ["UR5","Panda","xArm6","xArm7","iiwa7","Gen3-6D","Gen3-7D","Rizon4","Sawyer","Avg"]
METH = ["w/o Obs. EE","w/o Obs. Joint","EE","EE w/ Sampling","EE w/ CBF","Joint w/ CG","EmbodiSteer"]
def section(metric):
    m = re.search(rf"### {TASK} — {metric}\n\n(.*?)\n\n", md, re.S)
    rows = {}
    for line in m.group(1).splitlines()[2:]:
        c = [x.strip() for x in line.strip("|").split("|")]
        rows[c[0]] = [re.sub(r"\s*\(.*", "", x) for x in c[1:]]
    return rows
tsr, rwd, cor = section("TSR"), section("RWD"), section("COR")
def cell(meth, i):
    t = tsr.get(meth, ["⏳"]*10)[i]; r = rwd.get(meth, ["⏳"]*10)[i]; c = cor.get(meth, ["–"]*10)[i] if meth in cor else "–"
    if "⏳" in t or "<sup>" in t: return None
    r = re.sub(r"±.*", "", r)
    return f"{t} / {r} / {c}"
done = [m for m in METH if all(cell(m, i) for i in range(10))]
T5 = json.loads((ROOT / "research_log/embodisteer/paper_table5.json").read_text())[TASK]
KEYS = ["wo_EE","wo_Joint","EE","EE_Sampling","EE_CBF","Joint_CG","EmbodiSteer"]
def pf(v):
    t, r, c = v
    return f"{t:.1f} / {r:.3f} / " + ("–" if c is None else f"{c:.1f}")
ops = []
for i, rb in enumerate(ROB):
    name = "<b>Avg</b>" if rb == "Avg" else rb
    paper = f"| {name} | 논문 | " + " | ".join(pf(T5[k][rb]) for k in KEYS) + " |"
    old = f"| {name} | 재현 | " + " | ".join(["⏳"]*7) + " |"
    cells = [cell(m, i) if m in done else "⏳" for m in METH]
    new = f"| {name} | 재현 | " + " | ".join(cells) + " |"
    ops.append({"old_str": paper + "\n" + old, "new_str": paper + "\n" + new})
print(json.dumps({"done_methods": done, "ops": ops}, ensure_ascii=False))
