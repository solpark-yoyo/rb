"""Paper-layout markdown tables for the EmbodiSteer simulation reproduction.

Reads every official per-robot ``metrics.json`` (written by
baselines/EmbodiSteer/eval_sim_single_robot.py:527-598, one per
``<run>/profiles/<profile>/<robot>/``) under the workdir root and writes paper-style
tables (paper value vs reproduced value and delta) to ``<root>/_tables/``.

Layout (relative to root; shells/others/embodisteer/eval_*_body.sh):
    <task>/<method>/<obstacle|no_obstacle>/n_demo-<N>[_wpdiv-<pct>]/seed-<S>/[ablation/<key>-<v>/]
        eval-<k>[.eps-<E>][.robots-...]/profiles/<profile>/<robot_uid>/metrics.json
* task      <- metrics.json evaluation.env_id (path aliases as fallback)
* method    <- metrics.json policy_config (inference_space / guidance / baseline_method)
              and evaluation.obstacle; profile name as fallback
* condition <- ``key-value`` (or key=value) path components, ``_``-joined pairs allowed (gamma, cbf_lambda,
              schedule, n_demo, wpdiv -> waypoint_div, noise_mm) + run dir ``eval-<k>`` -> eval_seed,
              ``.eps-<E>`` -> eps. Main run = all defaults (eval_seed 0, eps 100, n_demo 200, ...).
Metrics: TSR = 100*success_once_rate, RWD = avg_max_reward_per_episode,
COR = 100*fail_rate_all (paper.yaml: Fail@All). Averages = macro over robots
(paper: "averaged over 9 robot embodiments"); a partial average is marked (k/9).
Missing results are shown as ⏳.

Usage: python -m utils_local.embodisteer_repro.make_tables [--root DIR] [--out DIR]
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_WORKDIR = ROOT / "workdir/online/exp_main/embodisteer_sim"
PAPER_T5 = ROOT / "research_log/embodisteer/paper_table5.json"
PAPER_ABL = ROOT / "research_log/embodisteer/paper_ablation_tables.json"
WAIT = "⏳"

TASKS = ["PlaceToast", "TurnOnFaucet", "MakeCoffee"]
ENV_TO_TASK = {
    "PickPlaceToasterToCounter-v1": "PlaceToast",
    "TurnOnSinkFaucet-v1": "TurnOnFaucet",
    "MakeIcedCoffee-v1": "MakeCoffee",
}
TASK_ALIASES = {
    "PlaceToast": {"placetoast", "place_toast", "pickplacetoastertocounter", "pickplacetoastertocounter-v1", "toast"},
    "TurnOnFaucet": {"turnonfaucet", "turn_faucet", "turnonsinkfaucet", "turnonsinkfaucet-v1", "faucet"},
    "MakeCoffee": {"makecoffee", "make_iced_coffee", "makeicedcoffee", "makeicedcoffee-v1", "coffee"},
}
ROBOTS = [  # (uid, paper name) in paper Table 5 order
    ("ur5_robotiq_wristcam", "UR5"), ("panda_robotiq_wristcam", "Panda"),
    ("xarm6_robotiq_wristcam", "xArm6"), ("xarm7_robotiq_wristcam", "xArm7"),
    ("iiwa7_robotiq_wristcam", "iiwa7"), ("gen3_6dof_robotiq_wristcam", "Gen3-6D"),
    ("gen3_7dof_robotiq_wristcam", "Gen3-7D"), ("rizon4_robotiq_wristcam", "Rizon4"),
    ("sawyer_robotiq_wristcam", "Sawyer"),
]
UID_TO_NAME = dict(ROBOTS)
ROBOT_NAMES = [n for _, n in ROBOTS]
FIG4_ROBOTS = ["Panda", "xArm6", "Gen3-7D", "iiwa7", "Sawyer"]

METHOD_LABEL = {
    "wo_EE": "w/o Obs. EE", "wo_Joint": "w/o Obs. Joint", "EE": "EE",
    "EE_Sampling": "EE w/ Sampling", "EE_CBF": "EE w/ CBF", "Joint_CG": "Joint w/ CG",
    "EmbodiSteer": "EmbodiSteer", "Joint_obs": "Joint (no guid., w/ Obs.)",
    "EE_GD": "EE w/ GD", "JM2D": "JM2D",
}
MAIN_METHODS = ["wo_EE", "wo_Joint", "EE", "EE_Sampling", "EE_CBF", "Joint_CG", "EmbodiSteer"]
OBS_METHODS = ["EE", "EE_Sampling", "EE_CBF", "Joint_CG", "EmbodiSteer"]
PROFILE_FALLBACK = {
    "ee": "EE", "batch_sampling": "EE_Sampling", "post_hoc_cbf": "EE_CBF",
    "joint_gd": "Joint_CG", "embodisteer": "EmbodiSteer", "joint_no_guidance": "Joint_obs",
    "ee_gd": "EE_GD", "jm2d": "JM2D",
}
# path keys that mark an ablation condition, with their default (= main-run) value
ABLATION_DEFAULTS = {
    "gamma": "1.0", "cbf_lambda": "0.01", "schedule": "scheduled", "n_demo": "200",
    "waypoint_div": "100", "noise_mm": "0", "eval_seed": "0", "eps": "100",
}
KEY_ALIASES = {"wpdiv": "waypoint_div"}
SEEDS = ("0", "1", "2")  # eval-0 = main run, eval-1/2 = repeats (unseeded reset; label only)
ES_POLICY = ROOT / "baselines/EmbodiSteer/configs/policy"
TASK_DIR = {"PlaceToast": "place_toast", "TurnOnFaucet": "turn_faucet", "MakeCoffee": "make_iced_coffee"}


def official_gamma(task: str) -> str:
    """Main-run γ = guidance.scale of the official per-task profile (PlaceToast ships 1.5, not the paper's 1.0)."""
    try:
        import yaml
        doc = yaml.safe_load((ES_POLICY / TASK_DIR[task] / "embodisteer.yaml").read_text())
        return str(float(doc["policy"]["guidance"]["scale"]))
    except Exception:  # noqa: BLE001
        return "1.0"


def task_defaults(task: str | None) -> dict:
    d = dict(ABLATION_DEFAULTS)
    if task:
        d["gamma"] = official_gamma(task)
    return d
GAMMAS = ["0.0", "0.5", "1.0", "1.5", "2.0"]
LAMBDAS = ["0.000", "0.001", "0.005", "0.010", "0.050", "0.100", "0.500", "1.000"]
N_DEMOS = ["20", "50", "100", "200"]
DIVS = ["10", "33", "67", "100"]
FIG6_METHODS = ["EE", "EE_CBF", "Joint_CG", "EmbodiSteer"]
NOISES = ["0", "5", "10"]


# --------------------------------------------------------------------------- index
def _num_key(v: str) -> str:
    """Normalize numeric condition values so 1, 1.0, 1.00 compare equal."""
    try:
        f = float(v)
    except ValueError:
        return v
    return repr(round(f, 9))


def _task_from_parts(parts) -> str | None:
    for p in parts:
        q = p.lower().split("=", 1)[-1]
        for task, al in TASK_ALIASES.items():
            if q in al or q == task.lower():
                return task
    return None


def classify(policy: dict | None, obstacle: bool | None, profile: str) -> str | None:
    if isinstance(policy, dict) and "inference_space" in policy:
        space = str(policy.get("inference_space", "")).lower()
        guid = str(policy.get("guidance", "") or "").lower()
        base = str(policy.get("baseline_method", "") or "").lower()
        if base == "batch_sampling":
            return "EE_Sampling"
        if base == "post_hoc_cbf":
            return "EE_CBF"
        if base == "jm2d":
            return "JM2D"
        if space == "ee":
            if guid == "gd":
                return "EE_GD"
            return "EE" if obstacle else "wo_EE"
        if space == "joint":
            if guid == "cbf":
                return "EmbodiSteer"
            if guid == "gd":
                return "Joint_CG"
            return "Joint_obs" if obstacle else "wo_Joint"
    m = PROFILE_FALLBACK.get(profile)
    if m is None:
        for k, v in PROFILE_FALLBACK.items():
            if profile.startswith(k):
                m = v
                break
    if m == "EE" and obstacle is False:
        return "wo_EE"
    if m == "Joint_obs" and obstacle is False:
        return "wo_Joint"
    return m


def build_index(root: Path) -> list[dict]:
    recs = []
    if not root.is_dir():
        return recs
    for mpath in sorted(root.rglob("metrics.json")):
        rel = mpath.relative_to(root).parts
        if "_tables" in rel or "profiles" not in rel:
            continue
        i = len(rel) - 1 - list(reversed(rel)).index("profiles")
        if len(rel) - i != 4:  # profiles/<profile>/<robot>/metrics.json
            continue
        try:
            doc = json.loads(mpath.read_text())
        except (OSError, ValueError):
            continue
        if not isinstance(doc, dict) or doc.get("status", "completed") != "completed":
            continue
        m = doc.get("metrics", {}) or {}
        ev = doc.get("evaluation", {}) or {}
        prefix, profile, robot = rel[:i], rel[i + 1], rel[i + 2]
        task = ENV_TO_TASK.get(ev.get("env_id")) or _task_from_parts(prefix)
        cond = parse_cond(prefix)
        obstacle = ev.get("obstacle")
        method = classify(doc.get("policy_config"), obstacle, profile)

        def g(key, scale=1.0):
            v = m.get(key)
            return None if v is None else float(v) * scale

        recs.append({
            "path": str(mpath), "claim": prefix[0] if prefix else "", "task": task,
            "cond": cond, "profile": profile, "robot": UID_TO_NAME.get(robot, robot),
            "method": method, "obstacle": obstacle,
            "noise": ev.get("obstacle_observation_noise"),
            "finished_at": doc.get("finished_at") or "",
            "v": _with_var([g("success_once_rate", 100.0), g("avg_max_reward_per_episode"),
                            g("fail_rate_all", 100.0)], g("std_max_reward_per_episode"),
                           ev.get("num_eval_episodes")),
        })
    return recs


def _with_var(v, rwd_std, n):
    """v = [TSR%, RWD, COR%] -> v + [var(TSR), var(RWD), var(COR)] of the per-robot episode mean.
    TSR/COR are Bernoulli episode outcomes (Agresti-Coull var p~(1-p~)/(n+4), p~=(x+2)/(n+4)), RWD uses the official per-episode std / n.
    Unknown n -> None (no CI shown)."""
    try:
        n = int(n)
    except (TypeError, ValueError):
        return v + [None, None, None]
    if n <= 0:
        return v + [None, None, None]
    def bern(x):  # Agresti-Coull (plus-four): non-zero width at 0 % / 100 %, close to Wilson
        if x is None:
            return None
        pt = (x / 100.0 * n + 2) / (n + 4)
        return pt * (1 - pt) / (n + 4) * 1e4
    return v + [bern(v[0]), None if rwd_std is None else rwd_std ** 2 / n, bern(v[2])]


def ci95(var):
    """95 % normal-approx half width from a variance (None if unknown)."""
    return None if var is None else 1.96 * math.sqrt(max(var, 0.0))


_KEYS = "n_demo|seed|gamma|cbf_lambda|schedule|wpdiv|waypoint_div|noise_mm|robots"
_PAIR = re.compile(r"(?:^|_)(" + _KEYS + r")[=-]([^_=/]+)")
_RUN = re.compile(r"^eval-(\d+)(?:\.eps-(\d+))?")


def parse_cond(parts) -> dict:
    cond = {}
    for p in parts:
        m = _RUN.match(p)
        if m:
            cond["eval_seed"] = m.group(1)
            if m.group(2):
                cond["eps"] = m.group(2)
            continue
        for k, v in _PAIR.findall(p):
            cond[KEY_ALIASES.get(k, k)] = v
    return cond


def _cond_ok(rec: dict, want: dict) -> bool:
    """want: key -> value; every other ablation key must be at its (task) default.
    A missing key in the record counts as the default."""
    defaults = task_defaults(rec["task"])
    full = {**defaults, **want}
    for k, v in full.items():
        have = rec["cond"].get(k, defaults.get(k))
        if have is None or _num_key(str(have)) != _num_key(str(v)):
            return False
    return True


def _is_main(rec: dict) -> bool:
    if rec["noise"]:
        return False
    return all(_num_key(rec["cond"].get(k, d)) == _num_key(d) for k, d in task_defaults(rec["task"]).items())


def select(recs, task, method, *, claims=None, want=None, main_only=False):
    """Return {robot_name: [tsr, rwd, cor]}; latest finished record wins per robot."""
    out = {}
    for r in sorted(recs, key=lambda r: r["finished_at"]):
        if r["task"] != task or r["method"] != method:
            continue
        if claims is not None and r["claim"] not in claims:
            continue
        if main_only and not _is_main(r):
            continue
        if want and not _cond_ok(r, want):
            continue
        out[r["robot"]] = r["v"]
    return out


def macro(per_robot: dict, robots=ROBOT_NAMES):
    """Robot macro-average; returns (values, n_present)."""
    rows = [per_robot[n] for n in robots if n in per_robot]
    if not rows:
        return None, 0
    vals = []
    for j in range(3):
        xs = [x[j] for x in rows if x[j] is not None]
        vals.append(sum(xs) / len(xs) if xs else None)
    for j in range(3):  # macro mean of k independent robot means: var = sum(var_r) / k^2
        vs = [x[j + 3] if len(x) > j + 3 else None for x in rows if x[j] is not None]
        vals.append(ci95(sum(vs) / len(vs) ** 2) if vs and all(v is not None for v in vs) else None)
    return vals, len(rows)


# --------------------------------------------------------------------------- formatting
def _f(v, j):
    if v is None:
        return None
    return f"{v:.3f}".lstrip("0") if j == 1 else f"{v:.1f}"


def cell(repro, paper, j, n=None, n_full=9, ci=None):
    """'repro ±ci (paper, Δ)'; ⏳ when repro missing; partial macro marked (k/9); ci = 95 % half width."""
    p = _f(paper, j) if paper is not None else None
    if repro is None:
        return f"{WAIT} ({p})" if p is not None else WAIT
    r = _f(repro, j) + (f"±{_f(ci, j)}" if ci is not None else "")
    tag = f"<sup>{n}/{n_full}</sup>" if (n is not None and n < n_full) else ""
    if paper is None:
        return f"{r}{tag}"
    d = repro - paper
    ds = f"{d:+.3f}" if j == 1 else f"{d:+.1f}"
    return f"{r}{tag} ({p}, Δ{ds})"


def md_table(header, rows):
    out = ["| " + " | ".join(header) + " |", "|" + "---|" * len(header)]
    out += ["| " + " | ".join(str(c) for c in row) + " |" for row in rows]
    return "\n".join(out)


NOTE = ("Cell = `reproduced ±95% CI (paper, Δ = repro − paper)`. CI = normal approx. over episodes "
        "(Agresti-Coull binomial for TSR/COR, official per-episode std for RWD; macro = independent robots). ⏳ = no result yet. "
        "<sup>k/9</sup> = macro average over only k of 9 robots. TSR/COR in %, RWD = max reward/episode.")


# --------------------------------------------------------------------------- tables
def table1(recs, t5):
    header = ["Method"] + [f"{t} {m}" for t in TASKS + ["Average"] for m in ("TSR", "RWD", "COR")]
    rows = []
    for meth in MAIN_METHODS:
        row = [METHOD_LABEL[meth]]
        task_vals, task_ns = [], []
        for t in TASKS:
            vals, n = macro(select(recs, t, meth, main_only=True))
            paper = t5[t][meth]["Avg"]
            task_vals.append(vals if n == 9 else None)
            task_ns.append(n)
            for j in range(3):
                row.append(cell(vals[j] if vals else None, paper[j], j, n, ci=vals[j + 3] if vals else None))
        for j in range(3):
            pav = [t5[t][meth]["Avg"][j] for t in TASKS]
            pav = None if any(x is None for x in pav) else sum(pav) / 3
            if all(v is not None for v in task_vals):
                rav = sum(v[j] for v in task_vals) / 3 if all(v[j] is not None for v in task_vals) else None
            else:
                rav = None
            hws = [v[j + 3] for v in task_vals] if rav is not None else []
            rci = (math.sqrt(sum(h ** 2 for h in hws)) / 3) if hws and all(h is not None for h in hws) else None
            row.append(cell(rav, pav, j, ci=rci))
        rows.append(row)
    return ("## Table 1 — main benchmark (9-robot average per task)\n\n"
            "Average column needs all 3 tasks × 9 robots.\n\n" + md_table(header, rows))


def fig4(recs, t5):
    header = ["Method"] + [f"{r} TSR" for r in FIG4_ROBOTS] + [f"{r} COR" for r in FIG4_ROBOTS]
    rows = []
    for meth in OBS_METHODS:
        pr = select(recs, "PlaceToast", meth, main_only=True)
        row = [METHOD_LABEL[meth]]
        for j in (0, 2):
            for rn in FIG4_ROBOTS:
                _x = pr.get(rn, [None] * 6); row.append(cell(_x[j], t5["PlaceToast"][meth][rn][j], j, ci=ci95(_x[j + 3]) if len(_x) > j + 3 else None))
        rows.append(row)
    return "## Fig. 4 — PlaceToast per embodiment (paper values from Table 5)\n\n" + md_table(header, rows)


def table5(recs, t5):
    parts = ["## Table 5 — full per-robot results"]
    for t in TASKS:
        header = ["Method"] + [f"{r}" for r in ROBOT_NAMES] + ["Avg"]
        for j, mname in enumerate(("TSR", "RWD", "COR")):
            rows = []
            for meth in MAIN_METHODS:
                if j == 2 and meth.startswith("wo_"):
                    continue
                pr = select(recs, t, meth, main_only=True)
                row = [METHOD_LABEL[meth]]
                for rn in ROBOT_NAMES:
                    _x = pr.get(rn, [None] * 6); row.append(cell(_x[j], t5[t][meth][rn][j], j, ci=ci95(_x[j + 3]) if len(_x) > j + 3 else None))
                vals, n = macro(pr)
                row.append(cell(vals[j] if vals else None, t5[t][meth]["Avg"][j], j, n, ci=vals[j + 3] if vals else None))
                rows.append(row)
            parts.append(f"### {t} — {mname}\n\n" + md_table(header, rows))
    return "\n\n".join(parts)


SEED_CLAIMS = None  # any claim; eval_seed=k selects (k=1 falls back to the main run)


def _seed_task_avgs(recs, meth, seed):
    """3-task average of 9-robot macros for one eval seed; None if incomplete."""
    vals = []
    for t in TASKS:
        pr = select(recs, t, meth, want={"eval_seed": seed, "eps": "100"})
        v, n = macro(pr)
        if n < 9:
            return None
        vals.append(v)
    return [None if any(v[j] is None for v in vals) else sum(v[j] for v in vals) / 3 for j in range(3)]


def _mean_std(xs):
    m = sum(xs) / len(xs)
    return m, math.sqrt(sum((x - m) ** 2 for x in xs) / len(xs))  # population std (matches paper Tab.2)


def table2(recs, pab):
    header = ["Method", "TSR (%)", "RWD", "COR (%)", "seeds done"]
    rows = []
    for meth in OBS_METHODS:
        per_seed = [_seed_task_avgs(recs, meth, s) for s in SEEDS]
        done = [p for p in per_seed if p is not None]
        pm = pab["table2_three_seed_mean_std"][meth]
        row = [METHOD_LABEL[meth]]
        for j in range(3):
            pstr = (f"{_f(pm['mean'][j], j)}±{_f(pm['std'][j], j)}")
            xs = [p[j] for p in done if p[j] is not None]
            if len(xs) == 3:
                m, s = _mean_std(xs)
                d = m - pm["mean"][j]
                ds = f"{d:+.3f}" if j == 1 else f"{d:+.1f}"
                row.append(f"{_f(m, j)}±{_f(s, j)} ({pstr}, Δ{ds})")
            else:
                row.append(f"{WAIT} ({pstr})")
        row.append(f"{len(done)}/3")
        rows.append(row)
    return ("## Table 2 — 3 evaluation seeds, mean ± std (population) of the 3-task × 9-robot average\n\n"
            "A seed (run dir eval-0/1/2; eval-0 = main run) counts only when all 3 tasks × 9 robots are done.\n\n"
            + md_table(header, rows))


def table6(recs, pab):
    header = ["Task", "Evaluation", "TSR (%)", "RWD", "COR (%)"]
    rows = []
    for t in ["MakeCoffee", "TurnOnFaucet", "PlaceToast"]:
        for k, s in enumerate(SEEDS):
            pr = select(recs, t, "EmbodiSteer", want={"eval_seed": s, "eps": "100"})
            vals, n = macro(pr)
            paper = pab["table6_repeated_embodisteer"][t][k]
            rows.append([t if k == 0 else "", f"Run {k + 1} (eval-{s})"] +
                        [cell(vals[j] if vals else None, paper[j], j, n, ci=vals[j + 3] if vals else None) for j in range(3)])
    return "## Table 6 — repeated EmbodiSteer evaluations (9-robot average)\n\n" + md_table(header, rows)


def _sweep(recs, title, key, levels, paper_fn, note="", tasks=TASKS, method="EmbodiSteer", label=None):
    header = ["Task", label or key, "TSR (%)", "RWD", "COR (%)"]
    rows = []
    for t in tasks:
        for i, lv in enumerate(levels):
            pr = select(recs, t, method, want={key: lv})
            vals, n = macro(pr)
            paper = paper_fn(t, lv)
            rows.append([t if i == 0 else "", lv] +
                        [cell(vals[j] if vals else None, paper[j] if paper else None, j, n, ci=vals[j + 3] if vals else None) for j in range(3)])
    return f"## {title}\n\n{note}\n\n" + md_table(header, rows)


def fig5_11(recs, t5):
    def paper(t, g):  # only the main-run γ has a printed number (= Table 1 EmbodiSteer)
        return t5[t]["EmbodiSteer"]["Avg"] if _num_key(g) == _num_key(official_gamma(t)) else None
    return _sweep(recs, "Fig. 5 / Fig. 11 — CBF constraint strength γ (guidance.scale)", "gamma", GAMMAS, paper,
                  "Paper gives plots only; the reference number is the Table 1 EmbodiSteer value, put on the row of "
                  "the official per-task profile's γ (PlaceToast ships guidance.scale=1.5, the others 1.0; the paper text "
                  "says 1.0). That row is the main run. Fig. 5 = TurnOnFaucet panel.")


def table7(recs, pab):
    return _sweep(recs, "Table 7 — CBF-QP regularization λ_cbf (guidance.cbf_lambda)", "cbf_lambda", LAMBDAS,
                  lambda t, lv: pab["table7_cbf_lambda"][t].get(lv),
                  "λ=0.000 is run as λ=1e-6 (official loader rejects λ≤0, runtime_config.py:290) and stored "
                  "under cbf_lambda=0.000. λ=0.010 falls back to the main run.")


def table8(recs, pab):
    return _sweep(recs, "Table 8 — guidance schedule (guidance.use_schedule)", "schedule", ["scheduled", "constant"],
                  lambda t, lv: pab["table8_schedule"][t].get(lv),
                  "`scheduled` falls back to the main run.")


def fig6(recs):
    parts = []
    for key, levels, title in (("n_demo", N_DEMOS, "number of demonstrations"),
                               ("waypoint_div", DIVS, "waypoint diversity (%)")):
        header = [title] + [f"{METHOD_LABEL[m]} TSR" for m in FIG6_METHODS] + [f"{METHOD_LABEL[m]} COR" for m in FIG6_METHODS]
        rows = []
        for lv in levels:
            row = [lv]
            for j in (0, 2):
                for meth in FIG6_METHODS:
                    vals, n = macro(select(recs, "MakeCoffee", meth, want={key: lv}))
                    row.append(cell(vals[j] if vals else None, None, j, n, ci=vals[j + 3] if vals else None))
            rows.append(row)
        parts.append(f"### MakeCoffee — {title}\n\n" + md_table(header, rows))
    return ("## Fig. 6 — demonstration coverage on MakeCoffee\n\n"
            "Paper gives plots only (no numbers). 200 demos / 100 % fall back to the main MakeCoffee run.\n\n"
            + "\n\n".join(parts))


def table9(recs, pab):
    def paper(t, lv):
        return pab["table9_obstacle_noise_makecoffee"].get(lv)
    header = ["Translation / extent std (mm)", "TSR (%)", "RWD", "COR (%)"]
    rows = []
    for lv in NOISES:
        pr = select(recs, "MakeCoffee", "EmbodiSteer", want={"noise_mm": lv})
        if lv == "0":
            pr = {**select(recs, "MakeCoffee", "EmbodiSteer", main_only=True), **pr}
        else:
            pr = {k: v for k, v in pr.items()}
        vals, n = macro(pr)
        p = paper("MakeCoffee", lv)
        rows.append(["No perturbation" if lv == "0" else lv] +
                    [cell(vals[j] if vals else None, p[j], j, n, ci=vals[j + 3] if vals else None) for j in range(3)])
    return ("## Table 9 — obstacle-estimation noise on MakeCoffee (rotation std 3°)\n\n"
            "Noise rows need metrics.json evaluation.obstacle_observation_noise set; path key noise_mm=<5|10>.\n\n"
            + md_table(header, rows))


def make_all(root: Path, out: Path) -> dict[str, str]:
    t5 = json.loads(PAPER_T5.read_text())
    pab = json.loads(PAPER_ABL.read_text())
    recs = build_index(root)
    # noise runs must not leak into other tables: drop noisy records from non-noise selections
    clean = [r for r in recs if not r["noise"]]
    noisy_or_clean = recs
    tables = {
        "main_benchmark_avg": table1(clean, t5),
        "placetoast_per_robot": fig4(clean, t5),
        "seed_mean_std": table2(clean, pab),
        "per_robot_full": table5(clean, t5),
        "repeated_eval": table6(clean, pab),
        "cbf_strength_sweep": fig5_11(clean, t5),
        "cbf_lambda_sweep": table7(clean, pab),
        "schedule_ablation": table8(clean, pab),
        "demo_coverage": fig6(clean),
        "obstacle_noise": table9(noisy_or_clean, pab),
    }
    out.mkdir(parents=True, exist_ok=True)
    for name, body in tables.items():
        (out / f"{name}.md").write_text(f"{body}\n\n{NOTE}\n", encoding="utf-8")
    index = [f"# EmbodiSteer sim reproduction tables\n\nroot: `{root}`  records: {len(recs)}\n\n{NOTE}\n"]
    index += [tables[k] for k in tables]
    (out / "all_tables.md").write_text("\n\n".join(index) + "\n", encoding="utf-8")
    return tables


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", default=str(DEFAULT_WORKDIR))
    ap.add_argument("--out", default=None, help="default: <root>/_tables")
    ap.add_argument("--print", action="store_true", help="also print all_tables.md")
    a = ap.parse_args(argv)
    root = Path(a.root)
    out = Path(a.out) if a.out else root / "_tables"
    make_all(root, out)
    print(f"[make_tables] wrote {out}/all_tables.md (+ per-table .md)")
    if a.print:
        sys.stdout.write((out / "all_tables.md").read_text())
    return 0


if __name__ == "__main__":
    sys.exit(main())
