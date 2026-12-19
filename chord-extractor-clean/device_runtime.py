"""Detect compute devices and prepare reliable subprocess runtime settings."""

from __future__ import annotations

import os
import sys
from typing import Any, Mapping


def resolve_compute_device(requested: str | None, cuda_available: bool) -> str:
    """Use CUDA when requested or automatic and available; otherwise use CPU."""
    choice = str(requested or "auto").strip().lower()
    if choice == "cpu":
        return "cpu"
    if choice in {"", "auto", "cuda", "gpu"} and cuda_available:
        return "cuda"
    return "cpu"


def resolve_python_executable(
    configured: str | None = None,
    current_executable: str | None = None,
) -> str:
    """Resolve the Python interpreter for child workers, defaulting to the active venv."""
    candidate = str(configured or "").strip()
    if candidate:
        return candidate
    active = str(current_executable if current_executable is not None else sys.executable).strip()
    return active or "python"


def build_utf8_subprocess_env(base_env: Mapping[str, str] | None = None) -> dict[str, str]:
    """Return a subprocess environment with UTF-8 stdio enforced (prevents cp1252 crashes)."""
    env = dict(os.environ if base_env is None else base_env)
    env["PYTHONIOENCODING"] = "utf-8"
    env["PYTHONUTF8"] = "1"
    return env


def inspect_torch_cuda(torch_module: Any | None = None) -> dict[str, Any]:
    """Return a safe CUDA availability snapshot without failing CPU startup."""
    try:
        if torch_module is None:
            import torch as torch_module  # type: ignore[no-redef]

        available = bool(torch_module.cuda.is_available())
        name = str(torch_module.cuda.get_device_name(0)) if available else None
        return {"available": available, "name": name, "error": None}
    except Exception as exc:
        return {"available": False, "name": None, "error": str(exc)[:300]}
