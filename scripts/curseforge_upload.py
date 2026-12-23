#!/usr/bin/env python3
"""Upload the packaged addon zip to CurseForge through the official Upload API.

Reference: https://support.curseforge.com/support/solutions/articles/9000197321

Environment:
  CF_API_TOKEN   CurseForge author API token (required for a real upload).
  CF_GAME_VERSION_NAMES  Comma-separated Forever game version names, default "1.60.1,1.60.2".
  CF_GAME_VERSION_IDS    Optional comma-separated numeric version IDs (skips the lookup API).
  CF_RELEASE_TYPE        alpha, beta or release (default: release).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import uuid
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
TOC_PATH = ROOT / "VendettaForever" / "VendettaForever.toc"
DEFAULT_BASE_URL = "https://wow.curseforge.com"
FOREVER_GAME_VERSION_TYPE_ID = 88568
DEFAULT_GAME_VERSION_NAMES = ("1.60.1", "1.60.2")
USER_AGENT = "Grudge-WoWForever-release/1.0"
VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")


class UploadError(RuntimeError):
    """A release/upload precondition or CurseForge API failure."""


def normalize_version(value: str) -> str:
    version = value.strip()
    if version[:1] in ("v", "V"):
        version = version[1:]
    if not VERSION_RE.match(version):
        raise UploadError(f"Version must look like 1.2.3, got: {value!r}")
    return version


def _normalize_project_id(value: str) -> str:
    text = value.strip()
    if not re.fullmatch(r"\d+", text) or int(text) <= 0:
        raise UploadError(f"CurseForge project ID must be a positive number, got: {value!r}")
    return str(int(text))


def read_toc_info(toc_path: Path = TOC_PATH) -> tuple[str, str | None]:
    text = toc_path.read_text(encoding="utf-8")
    version_match = re.search(r"^##\s*Version:\s*(\S+)\s*$", text, re.MULTILINE)
    if not version_match:
        raise UploadError(f"No '## Version:' line in {toc_path}")
    project_match = re.search(r"^##\s*X-Curse-Project-ID:\s*(\d+)\s*$", text, re.MULTILINE)
    return version_match.group(1), (project_match.group(1) if project_match else None)


def parse_game_version_names(raw: str | None) -> list[str]:
    if raw is None or not raw.strip():
        return list(DEFAULT_GAME_VERSION_NAMES)
    names: list[str] = []
    for part in raw.split(","):
        name = part.strip()
        if name and name not in names:
            names.append(name)
    if not names:
        raise UploadError("At least one game version name is required")
    return names


def parse_game_version_ids(raw: str | list[int] | None) -> list[int]:
    if raw is None:
        raise UploadError("No game version IDs supplied")
    if isinstance(raw, (list, tuple)):
        parts = [str(part) for part in raw]
    else:
        parts = str(raw).split(",")
    ids: list[int] = []
    for part in parts:
        text = part.strip()
        if not text:
            continue
        if not re.fullmatch(r"\d+", text) or int(text) <= 0:
            raise UploadError(f"Invalid CurseForge game version ID: {part!r}")
        value = int(text)
        if value not in ids:
            ids.append(value)
    if not ids:
        raise UploadError("No valid game version IDs supplied")
    return ids


def validate_zip(zip_path: Path, version: str) -> None:
    if not zip_path.is_file():
        raise UploadError(f"Zip not found: {zip_path}")
    expected_name = f"VendettaForever-{version}.zip"
    if zip_path.name != expected_name:
        raise UploadError(
            f"Zip filename must be {expected_name} for version {version}, got {zip_path.name}"
        )
    try:
        with ZipFile(zip_path) as archive:
            names = archive.namelist()
            expected_toc = "VendettaForever/VendettaForever.toc"
            if expected_toc not in names:
                raise UploadError(f"Zip is missing {expected_toc}")
            if any(not name.startswith("VendettaForever/") for name in names):
                raise UploadError("Zip contains files outside the VendettaForever folder")
            toc_text = archive.read(expected_toc).decode("utf-8")
    except BadZipFile as exc:
        raise UploadError(f"Not a valid zip file: {zip_path}") from exc
    match = re.search(r"^##\s*Version:\s*(\S+)\s*$", toc_text, re.MULTILINE)
    if not match or match.group(1) != version:
        found = match.group(1) if match else "(missing)"
        raise UploadError(
            f"Zip TOC version is {found}, which does not match the requested version {version}"
        )


def read_changelog(path: Path) -> str:
    if not path.is_file():
        raise UploadError(f"Changelog file not found: {path}")
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        raise UploadError(f"Changelog file is empty: {path}")
    return text + "\n"


def fetch_game_version_ids(
    token: str, names: list[str], base_url: str = DEFAULT_BASE_URL, timeout: int = 30
) -> list[int]:
    if not token:
        raise UploadError("CF_API_TOKEN is required to look up CurseForge game version IDs")
    url = base_url.rstrip("/") + "/api/game/wow/versions"
    request = Request(
        url,
        headers={
            "X-Api-Token": token,
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        },
    )
    data = _read_json(request, timeout, context="game version lookup")
    if isinstance(data, dict) and isinstance(data.get("data"), list):
        data = data["data"]
    if not isinstance(data, list):
        raise UploadError("CurseForge game version lookup returned an unexpected payload")

    mapping: dict[str, int] = {}
    for row in data:
        if not isinstance(row, dict):
            continue
        try:
            type_id = int(row.get("gameVersionTypeID"))
            version_id = int(row.get("id"))
            name = str(row.get("name"))
        except (TypeError, ValueError):
            continue
        if type_id == FOREVER_GAME_VERSION_TYPE_ID and version_id > 0:
            mapping[name] = version_id

    missing = [name for name in names if name not in mapping]
    if missing:
        available = ", ".join(sorted(mapping)) or "(none)"
        raise UploadError(
            "CurseForge has no Forever game version named "
            + ", ".join(missing)
            + f". Available Forever versions according to the API: {available}"
        )
    return [mapping[name] for name in names]


def build_metadata(
    version: str,
    changelog: str,
    game_version_ids: list[int],
    release_type: str = "release",
    display_name: str | None = None,
) -> dict:
    if release_type not in {"alpha", "beta", "release"}:
        raise UploadError(f"releaseType must be alpha, beta or release, got {release_type!r}")
    if not changelog.strip():
        raise UploadError("Changelog must not be empty")
    if not game_version_ids:
        raise UploadError("At least one CurseForge game version ID is required")
    return {
        "displayName": display_name or f"VendettaForever-{version}.zip",
        "gameVersions": list(game_version_ids),
        "releaseType": release_type,
        "changelogType": "markdown",
        "changelog": changelog,
    }


def _read_json(request: Request, timeout: int, context: str):
    try:
        with urlopen(request, timeout=timeout) as response:
            body = response.read()
    except HTTPError as exc:
        detail = exc.read(1500).decode("utf-8", "replace").strip()
        raise UploadError(
            f"CurseForge {context} failed with HTTP {exc.code}: {detail or exc.reason}"
        ) from exc
    except URLError as exc:
        raise UploadError(f"CurseForge {context} failed: {exc.reason}") from exc
    try:
        return json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise UploadError(f"CurseForge {context} returned a non-JSON response") from exc


def upload_file(
    base_url: str,
    project_id: str,
    token: str,
    zip_path: Path,
    metadata: dict,
    timeout: int = 120,
) -> dict:
    if not token:
        raise UploadError("CF_API_TOKEN is not set")
    project_id = _normalize_project_id(project_id)
    if any(char in zip_path.name for char in ('"', "\r", "\n")):
        raise UploadError(f"Unsupported characters in zip filename: {zip_path.name!r}")

    boundary = "----VendettaForever" + uuid.uuid4().hex
    metadata_json = json.dumps(metadata, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    zip_bytes = zip_path.read_bytes()
    body = (
        f"--{boundary}\r\n"
        'Content-Disposition: form-data; name="metadata"\r\n'
        "Content-Type: application/json; charset=utf-8\r\n\r\n"
    ).encode("utf-8")
    body += metadata_json
    body += (
        f"\r\n--{boundary}\r\n"
        f'Content-Disposition: form-data; name="file"; filename="{zip_path.name}"\r\n'
        "Content-Type: application/zip\r\n\r\n"
    ).encode("utf-8")
    body += zip_bytes
    body += f"\r\n--{boundary}--\r\n".encode("utf-8")

    url = base_url.rstrip("/") + f"/api/projects/{project_id}/upload-file"
    request = Request(
        url,
        data=body,
        headers={
            "X-Api-Token": token,
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        },
        method="POST",
    )
    # Do not retry automatically: a lost response can still mean the file was stored.
    try:
        with urlopen(request, timeout=timeout) as response:
            response_body = response.read()
    except HTTPError as exc:
        detail = exc.read(1500).decode("utf-8", "replace").strip()
        raise UploadError(
            f"CurseForge upload failed with HTTP {exc.code}: {detail or exc.reason}. "
            "Check the project's Files tab before retrying; an earlier attempt may have been stored."
        ) from exc
    except URLError as exc:
        raise UploadError(
            f"CurseForge upload request failed: {exc.reason}. "
            "Check the project's Files tab before retrying; an earlier attempt may have been stored."
        ) from exc

    try:
        result = json.loads(response_body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise UploadError(
            "CurseForge upload returned a non-JSON response. "
            "Check the project's Files tab before retrying."
        ) from exc

    file_id = result.get("id") if isinstance(result, dict) else None
    if type(file_id) is not int or file_id <= 0:
        raise UploadError(
            "CurseForge upload did not return a valid file ID. "
            "Check the project's Files tab before retrying."
        )
    return result


def upload_release(
    zip_path: Path,
    version: str,
    changelog_path: Path,
    project_id: str,
    token: str,
    base_url: str = DEFAULT_BASE_URL,
    game_version_names: list[str] | None = None,
    game_version_ids: list[int] | None = None,
    release_type: str = "release",
    display_name: str | None = None,
) -> dict:
    version = normalize_version(version)
    project_id = _normalize_project_id(project_id)
    validate_zip(zip_path, version)
    changelog = read_changelog(changelog_path)

    if game_version_ids:
        ids = parse_game_version_ids(game_version_ids)
    else:
        names = game_version_names or list(DEFAULT_GAME_VERSION_NAMES)
        if not token:
            raise UploadError("CF_API_TOKEN is required to resolve CurseForge game version IDs")
        ids = fetch_game_version_ids(token, names, base_url)

    metadata = build_metadata(version, changelog, ids, release_type, display_name)
    return upload_file(base_url, project_id, token, zip_path, metadata)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zip", required=True, type=Path, help="Release zip to upload")
    parser.add_argument("--version", default=None, help="Release version; defaults to the TOC version")
    parser.add_argument("--changelog-file", required=True, type=Path, help="Markdown release notes")
    parser.add_argument("--project-id", default=None, help="Defaults to X-Curse-Project-ID in the TOC")
    parser.add_argument("--display-name", default=None, help="CurseForge file display name")
    parser.add_argument("--release-type", choices=("alpha", "beta", "release"), default=None)
    parser.add_argument("--game-versions", default=None, help="Comma-separated Forever version names")
    parser.add_argument("--game-version-ids", default=None, help="Comma-separated numeric version IDs")
    parser.add_argument("--base-url", default=os.environ.get("CF_BASE_URL") or DEFAULT_BASE_URL)
    parser.add_argument("--dry-run", action="store_true", help="Validate and print metadata without uploading")
    args = parser.parse_args(argv)

    try:
        toc_version, toc_project_id = read_toc_info()
        version = normalize_version(args.version) if args.version else normalize_version(toc_version)
        if version != normalize_version(toc_version):
            raise UploadError(
                f"Requested version {version} does not match the TOC version {toc_version}"
            )
        project_id = _normalize_project_id(args.project_id or toc_project_id or "")

        validate_zip(args.zip, version)
        changelog = read_changelog(args.changelog_file)
        names = parse_game_version_names(args.game_versions or os.environ.get("CF_GAME_VERSION_NAMES"))
        raw_ids = args.game_version_ids or os.environ.get("CF_GAME_VERSION_IDS")
        explicit_ids = parse_game_version_ids(raw_ids) if raw_ids else None
        release_type = args.release_type or os.environ.get("CF_RELEASE_TYPE") or "release"
        token = os.environ.get("CF_API_TOKEN", "").strip()

        if args.dry_run:
            if explicit_ids:
                ids = explicit_ids
            elif token:
                ids = fetch_game_version_ids(token, names, args.base_url)
            else:
                ids = None
            print("Dry run - no upload performed")
            print(f"  version: {version}")
            print(f"  zip: {args.zip.as_posix()}")
            print(f"  project: {project_id}")
            print(f"  release type: {release_type}")
            if ids:
                metadata = build_metadata(version, changelog, ids, release_type, args.display_name)
                print("  game versions: " + ", ".join(str(value) for value in ids))
                print(json.dumps(metadata, ensure_ascii=False, indent=2))
            else:
                # Validate the remaining metadata fields even without a token.
                build_metadata(version, changelog, [0], release_type, args.display_name)
                print("  game versions (names, resolved at upload time): " + ", ".join(names))
            return 0

        result = upload_release(
            args.zip,
            version,
            args.changelog_file,
            project_id,
            token,
            args.base_url,
            names,
            explicit_ids,
            release_type,
            args.display_name,
        )
        print(f"CurseForge upload OK: file id {result['id']}")
        return 0
    except (UploadError, OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
