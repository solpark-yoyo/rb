"""Scale MakeIcedCoffee motion-planning waypoint randomization (paper Fig. 6 right).

The official solution (third_party/src/maniskill/mani_skill/examples/motionplanning/
panda/solutions/make_iced_coffee.py:39-73) draws its waypoints from module-level
constants. We never edit that file; instead ``apply(scale)`` rewrites the constants
on the imported module object, and the ``waypoint_scale_hook/sitecustomize.py`` shim
calls it in every Python process (collection subprocesses, ``mp`` spawn children)
when ``EMBODISTEER_WAYPOINT_SCALE`` is set and the hook dir is on PYTHONPATH.

Scaling rule (scale s in (0, 1]; s = 1 is the official setting):
  * symmetric jitters  (+-J, or [0, A] for the tilt cone) -> amplitude * s
  * interval ranges (lo, hi)                              -> mid +- s * (hi - lo) / 2
  * detour probabilities unchanged unless EMBODISTEER_WAYPOINT_SCALE_PROBS=1 (-> p * s)
Inline literals that cannot be patched (orbit radius U(0.03, 0.08), orbit/retreat theta
U(-pi, pi), make_iced_coffee.py:531-532,561) stay at full randomization.
"""
from __future__ import annotations

import os

MODULE = "mani_skill.examples.motionplanning.panda.solutions.make_iced_coffee"

SYMMETRIC = ("PLACE_XY_JITTER", "DETOUR_XY_NOISE", "PLACE_YAW_JITTER", "APPROACH_TILT_RANGE")
SYMMETRIC_PAIR = ("GRASP_CLOSING_YAW_JITTER_RANGE",)
INTERVAL = ("PRE_GRASP_Z_RANGE", "LIFT_DELTA_Z_RANGE", "ABOVE_CUP_Z_RANGE",
            "DETOUR_RADIUS_RANGE", "CRUISE_EXTRA_Z_RANGE")
PROBS = ("DETOUR_PROB", "RETREAT_DETOUR_PROB")


def scaled_values(orig: dict, scale: float, scale_probs: bool = False) -> dict:
    if not 0.0 < scale <= 1.0:
        raise ValueError(f"waypoint scale must be in (0, 1], got {scale}")
    out = {}
    for k in SYMMETRIC:
        out[k] = float(orig[k]) * scale
    for k in SYMMETRIC_PAIR:
        lo, hi = orig[k]
        out[k] = (float(lo) * scale, float(hi) * scale)
    for k in INTERVAL:
        lo, hi = orig[k]
        mid, half = 0.5 * (lo + hi), 0.5 * (hi - lo) * scale
        out[k] = (mid - half, mid + half)
    if scale_probs:
        for k in PROBS:
            out[k] = float(orig[k]) * scale
    return out


def apply(module, scale: float, scale_probs: bool = False) -> dict:
    keys = SYMMETRIC + SYMMETRIC_PAIR + INTERVAL + PROBS
    orig = {k: getattr(module, k) for k in keys}
    new = scaled_values(orig, scale, scale_probs)
    for k, v in new.items():
        setattr(module, k, v)
    module._EMBODISTEER_WAYPOINT_SCALE = scale
    return new


def env_scale() -> float | None:
    raw = os.environ.get("EMBODISTEER_WAYPOINT_SCALE", "").strip()
    if not raw:
        return None
    s = float(raw)
    return None if s == 1.0 else s
