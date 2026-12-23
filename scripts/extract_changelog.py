#!/usr/bin/env python3
"""Extract one version's section from CHANGELOG.md for release notes."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CHANGELOG = ROOT / "CHANGELOG.md"
VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")


def normalize_version(value: str) -> str:
    version = value.strip()
    if version[:1] in ("v", "V"):
        version = version[1:]
    if not VERSION_RE.match(version):
        raise ValueError(f"Version must look like 1.2.3, got: {value!r}")
    return version


def extract_section(markdown: str, version: str) -> str:
    version = normalize_version(version)
    lines = markdown.splitlines()
    heading_re = re.compile(rf"^##\s+\[?v?{re.escape(version)}\]?(?=\s|$)")
    next_heading_re = re.compile(r"^##\s+")

    start = None
    for index, line in enumerate(lines):
        if heading_re.match(line):
            start = index
            break
    if start is None:
        raise ValueError(f"Version {version} not found in CHANGELOG.md")

    body: list[str] = []
    for line in lines[start + 1 :]:
        if next_heading_re.match(line):
            break
        body.append(line)

    section = "\n".join(body).strip()
    if not section:
        raise ValueError(f"Changelog section for {version} is empty")
    return section + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True, help="Version to extract, e.g. 1.5.1")
    parser.add_argument("--file", default=str(DEFAULT_CHANGELOG), help="CHANGELOG.md path")
    parser.add_argument("--out", default=None, help="Write the section to this file")
    args = parser.parse_args(argv)
    try:
        markdown = Path(args.file).read_text(encoding="utf-8")
        section = extract_section(markdown, args.version)
        if args.out:
            out_path = Path(args.out)
            out_path.parent.mkdir(parents=True, exist_ok=True)
            out_path.write_text(section, encoding="utf-8", newline="\n")
            print(f"Wrote {out_path.as_posix()}")
        else:
            sys.stdout.write(section)
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
