"""Resumable launcher for the official EmbodiSteer Diffusion-Policy training (official code is NOT edited).

Why: the official workspace (diffusion_policy/workspace/train_diffusion_unet_image_workspace.py) with
training.resume=false (the official setting) drops the optimizer from every checkpoint, writes latest.ckpt only every
10 epochs (epoch % 10 == 0, saved BEFORE the epoch counter is advanced), and on resume re-runs ``range(num_epochs)``
from 0. An interrupted ~18 h run therefore had to restart from scratch.

What this launcher does (monkey patches applied in-process, the hydra config stays byte-identical to the official one,
so latest.ckpt / topk checkpoints / cfg inside them are exactly what train.py writes):
  1. after every finished epoch, saves ``<train_output>/checkpoints/resume.ckpt`` (atomic tmp + rename) with model,
     ema_model, optimizer (AdamW moments + initial_lr), global_step, epoch (= next epoch to run), the EMA
     optimization_step and the torch / cuda / numpy / python RNG states;
  2. on start, if resume.ckpt exists, loads it, restores the EMA step, and the epoch loop runs only the remaining
     ``num_epochs - epoch`` epochs (RNG states restored right before the first resumed epoch). The LR scheduler is
     rebuilt by the official code from global_step (``last_epoch=global_step-1``) with the unchanged num_epochs, so
     the cosine schedule continues exactly;
  3. without resume.ckpt but with an official latest.ckpt (runs started before this launcher existed), ``--approx``
     warm-starts from it: weights + EMA weights + counters, fresh AdamW moments, no RNG restore (logged as APPROX).

Known non-exact part of an exact resume: DataLoader workers are re-forked (persistent_workers=True), so worker-side
randomness (frame-repeat sampling, start-pose noise) and the next shuffle seed differ from an uninterrupted run.
GPU kernels are not bit-deterministic either, so two uninterrupted runs also differ; check_resume_equivalence in
utils_local/check compares resumed vs uninterrupted against that run-to-run baseline.

Usage (what train_policy_body.sh calls; cwd = anything, ROOT on PYTHONPATH):
  python -m utils_local.embodisteer_repro.train_resumable --config <train_pipeline.yaml> [--approx] [--dry-run]
      -> builds the exact official command with run_sim_workflow.build_training_command(config) and runs it with
         this module (``--hydra-run``) in place of baselines/EmbodiSteer/train.py.
"""
from __future__ import annotations

import argparse
import builtins
import os
import random
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ES_REPO = ROOT / "baselines" / "EmbodiSteer"
RESUME_NAME = "resume.ckpt"
_S = {"active": False, "start_epoch": 0, "range_used": False, "rng": None, "ema": None, "ema_step": None,
      "mode": "fresh"}


def _log(msg: str) -> None:
    print(f"[train_resumable] {time.strftime('%F %T')} {msg}", flush=True)


# --------------------------------------------------------------------------- patches (hydra-run mode only)
def install_patches(approx: bool) -> None:
    import numpy as np
    import torch
    import diffusion_policy.model.diffusion.ema_model as E
    import diffusion_policy.workspace.train_diffusion_unet_image_workspace as W

    cls = W.TrainDiffusionUnetImageWorkspace

    # EMA: remember the instance created inside run(); continue its step counter on resume
    ema_init = E.EMAModel.__init__

    def _ema_init(self, *a, **k):
        ema_init(self, *a, **k)
        _S["ema"] = self
        if _S["ema_step"] is not None:
            self.optimization_step = int(_S["ema_step"])
    E.EMAModel.__init__ = _ema_init

    def _resume_path(ws) -> Path:
        return Path(ws.output_dir) / "checkpoints" / RESUME_NAME

    def _save_resume(ws) -> None:
        ema = _S["ema"]
        ws.__dict__["_resume_extra"] = {
            "version": 1,
            "mode": _S["mode"],
            "num_epochs": int(ws.cfg.training.num_epochs),
            "ema_step": None if ema is None else int(ema.optimization_step),
            "rng": {
                "torch": torch.get_rng_state(),
                "cuda": torch.cuda.get_rng_state_all() if torch.cuda.is_available() else None,
                "numpy": np.random.get_state(),
                "python": random.getstate(),
            },
        }
        path = _resume_path(ws)
        tmp = path.with_name(f".{RESUME_NAME}.tmp")
        model = ws.model
        ws.model = getattr(model, "module", model)  # unwrap like the official checkpoint code
        try:
            ws.save_checkpoint(path=tmp, exclude_keys=(), use_thread=False,
                               include_keys=("global_step", "epoch", "_resume_extra", "_output_dir"))
        finally:
            ws.model = model
        os.replace(tmp, path)
        _log(f"saved {path.name}: next epoch {ws.epoch}, global_step {ws.global_step}")

    # epoch counter as a property: the official loop ends every epoch with `self.epoch += 1`
    def _get_epoch(self):
        return self.__dict__.get("epoch", 0)

    def _set_epoch(self, v):
        old = self.__dict__.get("epoch")
        self.__dict__["epoch"] = v
        if _S["active"] and old is not None and v == old + 1:
            _save_resume(self)
    cls.epoch = property(_get_epoch, _set_epoch)

    init = cls.__init__

    def _init(self, cfg, output_dir=None):
        init(self, cfg, output_dir=output_dir)
        rp = _resume_path(self)
        latest = Path(self.output_dir) / "checkpoints" / "latest.ckpt"
        if rp.is_file():
            self.load_checkpoint(path=rp)
            extra = self.__dict__.get("_resume_extra") or {}
            if extra.get("num_epochs") not in (None, int(cfg.training.num_epochs)):
                raise SystemExit(f"[train_resumable] {rp} was made with num_epochs={extra.get('num_epochs')}, "
                                 f"now {cfg.training.num_epochs}; refuse to mix (move the ckpt dir aside)")
            _S.update(mode="exact" if extra.get("mode", "exact") != "approx" else "approx",
                      start_epoch=int(self.epoch), ema_step=extra.get("ema_step"), rng=extra.get("rng"))
            _log(f"RESUME ({_S['mode']}) from {rp}: epoch {self.epoch}, global_step {self.global_step}, "
                 f"ema_step {_S['ema_step']}")
        elif approx and latest.is_file():
            self.load_checkpoint(path=latest)  # official ckpt: model + ema_model, no optimizer
            # official latest.ckpt is written at the end of epoch e BEFORE `global_step += 1; epoch += 1`
            self.__dict__["epoch"] = int(self.epoch) + 1
            self.global_step = int(self.global_step) + 1
            _S.update(mode="approx", start_epoch=int(self.epoch), ema_step=int(self.global_step), rng=None)
            _log(f"RESUME (APPROX: fresh AdamW moments, no RNG) from {latest}: epoch {self.epoch}, "
                 f"global_step {self.global_step}")
        else:
            _S.update(mode="fresh", start_epoch=0)
            _log("fresh start (no resume.ckpt)")
        with open(Path(self.output_dir) / "resume_history.txt", "a") as f:  # one line per (re)start
            f.write(f"{time.strftime('%F %T')} mode={_S['mode']} start_epoch={_S['start_epoch']} "
                    f"global_step={self.global_step} num_epochs={cfg.training.num_epochs}\n")
        if _S["start_epoch"] > 0:
            for g in self.optimizer.param_groups:  # LambdaLR(last_epoch>=0) needs initial_lr
                g.setdefault("initial_lr", g["lr"])
    cls.__init__ = _init

    # the official loop is `for local_epoch_idx in range(cfg.training.num_epochs)` (the only range() in the module)
    def _range(*a):
        if _S["active"] and not _S["range_used"] and len(a) == 1:
            _S["range_used"] = True
            n = int(a[0])
            if _S["start_epoch"] > 0:
                rng = _S["rng"]
                if rng is not None:
                    torch.set_rng_state(rng["torch"])
                    if rng["cuda"] is not None and torch.cuda.is_available():
                        torch.cuda.set_rng_state_all(rng["cuda"])
                    np.random.set_state(rng["numpy"])
                    random.setstate(rng["python"])
                _log(f"epoch loop: {max(0, n - _S['start_epoch'])} remaining of {n}")
                return builtins.range(max(0, n - _S["start_epoch"]))
        return builtins.range(*a)
    W.range = _range

    run = cls.run

    def _run(self):
        _S["active"] = True
        try:
            return run(self)
        finally:
            _S["active"] = False
    cls.run = _run


def hydra_main(argv: list[str], approx: bool) -> None:
    sys.stdout = open(sys.stdout.fileno(), mode="w", buffering=1, closefd=False)
    sys.stderr = open(sys.stderr.fileno(), mode="w", buffering=1, closefd=False)
    sys.path.insert(0, str(ES_REPO))
    os.chdir(ES_REPO)  # official train.py runs with cwd = repo
    import hydra
    from omegaconf import OmegaConf
    OmegaConf.register_new_resolver("eval", eval, replace=True)
    install_patches(approx)

    @hydra.main(version_base=None, config_path=str(ES_REPO / "diffusion_policy" / "config"))
    def main(cfg):
        OmegaConf.resolve(cfg)
        ws_cls = hydra.utils.get_class(cfg._target_)
        ws = ws_cls(cfg)
        ws.run()
        _log(f"[Done] epoch {ws.epoch}, global_step {ws.global_step}")

    sys.argv = [str(ES_REPO / "train.py")] + argv  # hydra job name = "train", as the official entry
    main()


# --------------------------------------------------------------------------- launcher
def launch(config: str, approx: bool, dry_run: bool) -> int:
    sys.path.insert(0, str(ES_REPO))
    import run_sim_workflow as rsw  # official

    cfg = rsw.load_workflow_config(config, stage="train")
    paths = rsw.workflow_paths(cfg)
    cmd = rsw.build_training_command(cfg)
    assert Path(cmd[1]).name == "train.py", cmd
    hargs = cmd[2:]
    if any(a.startswith("training.resume=") and a.split("=", 1)[1].lower() == "true" for a in hargs):
        raise SystemExit("[train_resumable] keep training.resume=false (official saves); resume is handled here")
    new = [sys.executable, "-m", "utils_local.embodisteer_repro.train_resumable", "--hydra-run"]
    new += ["--approx"] if approx else []
    new += ["--"] + hargs
    env = os.environ.copy()
    env["PYTHONPATH"] = os.pathsep.join([str(ROOT), str(ES_REPO)] + ([env["PYTHONPATH"]] if env.get("PYTHONPATH") else []))
    _log("$ " + " ".join(new))
    if dry_run:
        return 0
    if not Path(paths["dataset"]).is_file():
        raise SystemExit(f"[train_resumable] dataset missing: {paths['dataset']}")
    return subprocess.run(new, cwd=str(ES_REPO), env=env).returncode


def main(argv=None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    if argv and argv[0] == "--hydra-run":
        rest = argv[1:]
        approx = bool(rest) and rest[0] == "--approx"
        if approx:
            rest = rest[1:]
        if rest and rest[0] == "--":
            rest = rest[1:]
        hydra_main(rest, approx)
        return 0
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--config", required=True, help="generated train_pipeline.yaml (workflow_yaml.py train)")
    ap.add_argument("--approx", action="store_true",
                    help="allow warm start from an official latest.ckpt when no resume.ckpt exists")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    return launch(a.config, a.approx, a.dry_run)


if __name__ == "__main__":
    sys.exit(main())
