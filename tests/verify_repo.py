#!/usr/bin/env python3
"""Offline Linux verification suite for the Atonement Rojo repository."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

FORBIDDEN_FILES = {
    "AGENTS.md",
    ".DS_Store",
    "Thumbs.db",
}

FORBIDDEN_DIRS = {
    ".github",
    ".claude",
    ".cursor",
    "skills",
}

SECRET_PATTERNS = [
    re.compile(r"sk-[A-Za-z0-9]{20,}"),
    re.compile(r"ghp_[A-Za-z0-9]{20,}"),
    re.compile(r"AIza[0-9A-Za-z\-_]{20,}"),
    re.compile(r"discord\.com/api/webhooks/"),
    re.compile(r"C:\\\\?Users\\\\", re.IGNORECASE),
]


def check_cleanliness() -> list[str]:
    errors: list[str] = []
    for dirpath, dirnames, filenames in os.walk(ROOT):
        rel_dir = Path(dirpath).relative_to(ROOT)
        for d in dirnames:
            if d in FORBIDDEN_DIRS:
                errors.append(f"Forbidden directory present: {rel_dir / d}")
        for f in filenames:
            p = Path(dirpath) / f
            rel = p.relative_to(ROOT)
            if f in FORBIDDEN_FILES or ".backup." in f or f.endswith((".bak", ".tmp")):
                errors.append(f"Forbidden/backup file present: {rel}")
            if p.suffix in {".luau", ".lua", ".json", ".toml", ".md"}:
                try:
                    text = p.read_text(encoding="utf-8")
                except UnicodeDecodeError as exc:
                    errors.append(f"Non-UTF8 file {rel}: {exc}")
                    continue
                if p.name != "verify_repo.py":
                    for pat in SECRET_PATTERNS:
                        if pat.search(text):
                            errors.append(f"Sensitive/local-path pattern ({pat.pattern}) in {rel}")
    return errors


def check_rojo_project() -> list[str]:
    errors: list[str] = []
    proj_file = ROOT / "default.project.json"
    if not proj_file.exists():
        return ["Missing default.project.json"]

    data = json.loads(proj_file.read_text(encoding="utf-8"))
    if data.get("name") != "Atonement":
        errors.append(f"Unexpected project name: {data.get('name')}")

    def walk_tree(node: object) -> None:
        if isinstance(node, dict):
            if "$path" in node:
                target = ROOT / node["$path"]
                if not target.exists():
                    errors.append(f"Missing Rojo $path target: {node['$path']}")
            for v in node.values():
                walk_tree(v)

    walk_tree(data.get("tree", {}))

    sourcemap = ROOT / "sourcemap.json"
    if not sourcemap.exists():
        errors.append("Missing sourcemap.json")
    else:
        json.loads(sourcemap.read_text(encoding="utf-8"))
    return errors


def check_luau_sources() -> tuple[list[str], int]:
    errors: list[str] = []
    luau_files = sorted(ROOT.glob("src/**/*.luau"))
    if len(luau_files) < 100:
        errors.append(f"Expected substantial Luau codebase, found only {len(luau_files)} files")

    for f in luau_files:
        text = f.read_text(encoding="utf-8")
        if not text.strip():
            errors.append(f"Empty Luau file: {f.relative_to(ROOT)}")
    return errors, len(luau_files)


def check_metadata_contracts() -> list[str]:
    errors: list[str] = []
    forms = (ROOT / "src/ReplicatedStorage/Shared/metaData/data/forms.luau").read_text(encoding="utf-8")
    for required_form in ["Vanguard", "Duelist", "Acrobat", "Bastion", "Equilibrium", "Bulwark", "Tempest"]:
        if f'Name = "{required_form}"' not in forms:
            errors.append(f"Missing lightsaber form in forms.luau: {required_form}")
    if "GetWindupHold" not in forms or "FormNameIndex" not in forms:
        errors.append("forms.luau missing expected exports (FormNameIndex / GetWindupHold)")

    saber = (ROOT / "src/ReplicatedStorage/Shared/metaData/data/sabercolor.luau").read_text(encoding="utf-8")
    for color in ["'Crimson'", "'Blue'", "'Green'", "'Purple'"]:
        if color not in saber:
            errors.append(f"Missing saber color preset {color} in sabercolor.luau")

    races = (ROOT / "src/ReplicatedStorage/Shared/metaData/data/races.luau").read_text(encoding="utf-8")
    if "Human" not in races or "GetRandomRaceByRarity" not in races:
        errors.append("races.luau missing expected race data or GetRandomRaceByRarity")

    return errors


LUAU_RUNNERS = {
    "lune": ["run", "tests/run_tests.luau"],
    "luau": ["tests/run_tests.luau"],
}


def find_luau_runtime() -> tuple[str, str] | None:
    search_path = os.pathsep.join([str(ROOT / "tools"), os.environ.get("PATH", "")])
    for name in LUAU_RUNNERS:
        exe = shutil.which(name, path=search_path)
        if not exe:
            continue
        if name == "lune":
            # A rokit/aftman shim can sit on PATH with no lune pinned behind it
            probe = subprocess.run([exe, "--version"], cwd=ROOT, capture_output=True, text=True)
            if probe.returncode != 0:
                continue
        return name, exe
    return None


def run_optional_luau_runtime() -> tuple[bool, str]:
    runtime = find_luau_runtime()
    if runtime is None:
        return True, "Skipped (no working `lune` or `luau` in tools/ or on PATH; Lua 5.4 can't parse Luau)"
    name, exe = runtime
    proc = subprocess.run(
        [exe, *LUAU_RUNNERS[name]], cwd=ROOT, capture_output=True, text=True, timeout=300
    )
    return proc.returncode == 0, f"{name}: {proc.stdout}\n{proc.stderr}".strip()


def main() -> int:
    checks = [
        ("Cleanliness & Security", check_cleanliness()),
        ("Rojo Project & Sourcemap", check_rojo_project()),
        ("Metadata Contracts", check_metadata_contracts()),
    ]
    luau_errs, luau_count = check_luau_sources()
    checks.append((f"Luau Sources ({luau_count} files)", luau_errs))

    all_ok = True
    for name, errs in checks:
        if errs:
            all_ok = False
            print(f"[FAIL] {name}")
            for e in errs:
                print(f"  - {e}")
        else:
            print(f"[PASS] {name}")

    rt_ok, rt_msg = run_optional_luau_runtime()
    print(f"[{'PASS' if rt_ok else 'FAIL'}] Luau Runtime Check: {rt_msg}")
    if not rt_ok:
        all_ok = False

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
