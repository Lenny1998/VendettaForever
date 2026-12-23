#!/usr/bin/env python3
"""Build the install-ready VendettaForever zip from the addon directory."""

from __future__ import annotations

import argparse
import hashlib
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ADDON_NAME = "VendettaForever"
TOC_PATH = ROOT / ADDON_NAME / f"{ADDON_NAME}.toc"
CORE_PATH = ROOT / ADDON_NAME / "Core.lua"
VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")


def normalize_version(value: str) -> str:
    version = value.strip()
    if version[:1] in ("v", "V"):
        version = version[1:]
    if not VERSION_RE.match(version):
        raise ValueError(f"Version must look like 1.2.3, got: {value!r}")
    return version


def toc_version(toc_path: Path = TOC_PATH) -> str:
    text = toc_path.read_text(encoding="utf-8")
    match = re.search(r"^##\s*Version:\s*(\S+)\s*$", text, re.MULTILINE)
    if not match:
        raise ValueError(f"No '## Version:' line in {toc_path}")
    return match.group(1)


def lua_version(core_path: Path = CORE_PATH) -> str:
    text = core_path.read_text(encoding="utf-8")
    match = re.search(r'ns\.VERSION\s*=\s*"([^"]+)"', text)
    if not match:
        raise ValueError(f"No ns.VERSION assignment in {core_path}")
    return match.group(1)


def _addon_files(addon_dir: Path) -> list[Path]:
    files = []
    for path in sorted(addon_dir.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(addon_dir)
        if any(part.startswith(".") or part == "__pycache__" for part in relative.parts):
            continue
        if path.suffix.lower() in {".pyc", ".zip", ".bak"}:
            continue
        files.append(path)
    return files


def package_addon(out_dir: Path, version: str | None = None, root: Path = ROOT) -> Path:
    addon_dir = root / ADDON_NAME
    toc = addon_dir / f"{ADDON_NAME}.toc"
    core = addon_dir / "Core.lua"
    declared_version = toc_version(toc)
    code_version = lua_version(core)
    if declared_version != code_version:
        raise ValueError(
            f"Version mismatch: TOC says {declared_version}, Core.lua says {code_version}"
        )

    target_version = normalize_version(version) if version else normalize_version(declared_version)
    if target_version != declared_version:
        raise ValueError(
            f"Requested version {target_version} does not match TOC/Core version {declared_version}"
        )

    files = _addon_files(addon_dir)
    toc_rel = Path(f"{ADDON_NAME}.toc")
    if toc_rel not in [path.relative_to(addon_dir) for path in files]:
        raise ValueError(f"TOC file missing from {addon_dir}")

    out_dir.mkdir(parents=True, exist_ok=True)
    zip_path = out_dir / f"{ADDON_NAME}-{target_version}.zip"
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            relative = path.relative_to(addon_dir).as_posix()
            archive.write(path, f"{ADDON_NAME}/{relative}")

    with zipfile.ZipFile(zip_path) as archive:
        names = archive.namelist()
        expected_toc = f"{ADDON_NAME}/{ADDON_NAME}.toc"
        if expected_toc not in names:
            raise ValueError(f"Built zip is missing {expected_toc}")
        if any(not name.startswith(f"{ADDON_NAME}/") for name in names):
            raise ValueError("Built zip has files outside the addon folder")
        archived_toc = archive.read(expected_toc).decode("utf-8")
        archived_version = re.search(
            r"^##\s*Version:\s*(\S+)\s*$", archived_toc, re.MULTILINE
        )
        if not archived_version or archived_version.group(1) != target_version:
            raise ValueError("Built zip contains a TOC whose version does not match the release")

    digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
    print(f"Built {zip_path.as_posix()}")
    print(f"  version: {target_version}")
    print(f"  files: {len(files)}")
    print(f"  bytes: {zip_path.stat().st_size}")
    print(f"  sha256: {digest}")
    return zip_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default=None, help="Release version; defaults to the TOC version")
    parser.add_argument("--out-dir", default=str(ROOT / "dist"), help="Output directory")
    args = parser.parse_args(argv)
    try:
        package_addon(Path(args.out_dir), args.version)
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
