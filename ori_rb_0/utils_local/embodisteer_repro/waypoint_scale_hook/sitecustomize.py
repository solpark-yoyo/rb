"""Post-import hook: scale MakeIcedCoffee waypoint constants in every process.

Active only if EMBODISTEER_WAYPOINT_SCALE is set (and != 1) and this directory is on
PYTHONPATH. See utils_local/embodisteer_repro/waypoint_diversity.py.
"""
import importlib.abc
import importlib.util
import os
import sys

_SCALE = os.environ.get("EMBODISTEER_WAYPOINT_SCALE", "").strip()
_TARGET = "mani_skill.examples.motionplanning.panda.solutions.make_iced_coffee"

if _SCALE and float(_SCALE) != 1.0:
    _here = os.path.dirname(os.path.abspath(__file__))
    sys.path.insert(0, os.path.dirname(_here))  # utils_local/embodisteer_repro

    class _Loader(importlib.abc.Loader):
        def __init__(self, inner):
            self.inner = inner

        def create_module(self, spec):
            return self.inner.create_module(spec)

        def exec_module(self, module):
            self.inner.exec_module(module)
            import waypoint_diversity as wd
            new = wd.apply(module, float(_SCALE),
                           os.environ.get("EMBODISTEER_WAYPOINT_SCALE_PROBS") == "1")
            if os.environ.get("EMBODISTEER_WAYPOINT_SCALE_VERBOSE", "1") == "1":
                print(f"[waypoint_scale_hook] pid={os.getpid()} scale={_SCALE} {new}",
                      file=sys.stderr)

    class _Finder(importlib.abc.MetaPathFinder):
        def find_spec(self, name, path, target=None):
            if name != _TARGET:
                return None
            sys.meta_path.remove(self)
            try:
                spec = importlib.util.find_spec(name)
            finally:
                sys.meta_path.insert(0, self)
            if spec is None or spec.loader is None:
                return None
            spec.loader = _Loader(spec.loader)
            return spec

    sys.meta_path.insert(0, _Finder())
