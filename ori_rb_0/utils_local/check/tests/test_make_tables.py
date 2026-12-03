"""CPU test for utils_local/embodisteer_repro/make_tables.py with fake official metrics.json files."""
import json
from pathlib import Path

from utils_local.embodisteer_repro import make_tables as mt

POL = {
    "embodisteer": {"inference_space": "joint", "guidance": "cbf", "baseline_method": ""},
    "ee": {"inference_space": "ee", "guidance": "", "baseline_method": ""},
    "post_hoc_cbf": {"inference_space": "ee", "guidance": "", "baseline_method": "post_hoc_cbf"},
    "joint_no_guidance": {"inference_space": "joint", "guidance": "", "baseline_method": ""},
}
ENV = {"place_toast": "PickPlaceToasterToCounter-v1", "turn_faucet": "TurnOnSinkFaucet-v1",
       "make_iced_coffee": "MakeIcedCoffee-v1"}


def fake(root: Path, rel: str, profile: str, tsr: float, rwd: float, cor: float,
         obstacle=True, noise=None, robots=None):
    task = rel.split("/")[0]
    for uid, _ in (robots or mt.ROBOTS):
        d = root / rel / "profiles" / profile / uid
        d.mkdir(parents=True, exist_ok=True)
        (d / "metrics.json").write_text(json.dumps({
            "schema_version": 1, "status": "completed", "finished_at": "2026-12-03T00:00:00",
            "profile_name": profile, "policy_config": POL[profile],
            "evaluation": {"env_id": ENV[task], "robot_uid": uid, "obstacle": obstacle,
                           "obstacle_observation_noise": noise},
            "metrics": {"success_once_rate": tsr, "avg_max_reward_per_episode": rwd, "fail_rate_all": cor},
        }))


def test_parse_cond():
    c = mt.parse_cond(["make_iced_coffee", "ee", "obstacle", "n_demo-200_wpdiv-10", "seed-42", "eval-2.eps-20.robots-panda"])
    assert c == {"n_demo": "200", "waypoint_div": "10", "seed": "42", "eval_seed": "2", "eps": "20"}
    assert mt.parse_cond(["ablation", "cbf_lambda-0.000"]) == {"cbf_lambda": "0.000"}
    assert mt.parse_cond(["n_demo=50", "gamma=1.5"]) == {"n_demo": "50", "gamma": "1.5"}
    assert mt.parse_cond(["n_demo-200_robots-floating"]) == {"n_demo": "200", "robots": "floating"}


def test_tables(tmp_path):
    root = tmp_path / "work"
    base = "embodisteer/obstacle/n_demo-200/seed-42"
    # main runs (3 seeds for EmbodiSteer on all tasks -> Table 6 and the EmbodiSteer row of Table 2)
    for task in ENV:
        for k in range(3):
            fake(root, f"{task}/{base}/eval-{k}", "embodisteer", 0.6 + 0.01 * k, 0.8, 0.1)
    fake(root, "place_toast/ee/no_obstacle/n_demo-200/seed-42/eval-0", "ee", 0.95, 0.97, 0.0, obstacle=False)
    fake(root, "place_toast/ee/obstacle/n_demo-200/seed-42/eval-0", "ee", 0.40, 0.6, 0.5,
         robots=mt.ROBOTS[:4])  # partial -> 4/9
    # smoke run must not leak into the main table
    fake(root, f"place_toast/{base}/eval-0.eps-2", "embodisteer", 0.0, 0.0, 1.0)
    # PlaceToast official γ is 1.5 -> the main run is the γ=1.5 row; γ=0.5 variant
    fake(root, f"place_toast/{base}/ablation/gamma-0.5/eval-0", "embodisteer", 0.30, 0.5, 0.2)
    fake(root, f"make_iced_coffee/{base}/ablation/noise_mm-5/eval-0", "embodisteer", 0.50, 0.6, 0.044,
         noise=[0.005, 0.005, 0.0524])
    fake(root, "make_iced_coffee/post_hoc_cbf/obstacle/n_demo-200_wpdiv-10/seed-42/eval-0", "post_hoc_cbf", 0.2, 0.4, 0.1)
    fake(root, "make_iced_coffee/post_hoc_cbf/obstacle/n_demo-20/seed-42/eval-0", "post_hoc_cbf", 0.1, 0.3, 0.1)

    out = tmp_path / "tables"
    tabs = mt.make_all(root, out)
    assert (out / "all_tables.md").is_file()
    t1 = tabs["main_benchmark_avg"]
    es_row = [l for l in t1.splitlines() if l.startswith("| EmbodiSteer")][0]
    assert "60.0 (74.8, Δ-14.8)" in es_row          # PlaceToast TSR main (eval-0), not the eps-2 smoke run
    assert "60.0 (64.2, Δ-4.2)" in es_row           # 3-task average
    ee_row = [l for l in t1.splitlines() if l.startswith("| EE |")][0]
    assert "40.0<sup>4/9</sup> (43.4, Δ-3.4)" in ee_row
    assert mt.WAIT in [l for l in t1.splitlines() if l.startswith("| EE w/ Sampling")][0]
    wo = [l for l in t1.splitlines() if l.startswith("| w/o Obs. EE")][0]
    assert "95.0 (96.8, Δ-1.8)" in wo
    t6 = tabs["repeated_eval"]
    assert "62.0 (57.8, Δ+4.2)" in t6                # TurnOnFaucet Run 3 (eval-2)
    t2 = tabs["seed_mean_std"]
    es2 = [l for l in t2.splitlines() if l.startswith("| EmbodiSteer")][0]
    assert "61.0±0.8 (63.3±1.4, Δ-2.3)" in es2 and "3/3" in es2
    g = tabs["cbf_strength_sweep"]
    assert "| PlaceToast | 0.0 | ⏳" in g
    assert "| | 0.5 | 30.0 |" in g.replace("|  |", "| |")
    assert "| | 1.5 | 60.0 (74.8, Δ-14.8)" in g.replace("|  |", "| |")   # main run on the official γ row
    n = tabs["obstacle_noise"]
    assert "| 5 | 50.0 (50.4, Δ-0.4)" in n and "| No perturbation | 60.0 (57.2, Δ+2.8)" in n
    f6 = tabs["demo_coverage"]
    assert "| 10 | ⏳ | 20.0 |" in f6 and "| 20 | ⏳ | 10.0 |" in f6
    assert "| 200 | ⏳ | ⏳ | ⏳ | 60.0 |" in f6        # n_demo=200 = main run (EmbodiSteer only here)


def test_empty_root(tmp_path):
    tabs = mt.make_all(tmp_path / "none", tmp_path / "t")
    assert mt.WAIT in tabs["main_benchmark_avg"]


if __name__ == "__main__":  # no pytest in the env: python -m utils_local.check.tests.test_make_tables
    import tempfile
    test_parse_cond()
    for fn in (test_tables, test_empty_root):
        with tempfile.TemporaryDirectory() as d:
            fn(Path(d))
    print("test_make_tables: OK")
