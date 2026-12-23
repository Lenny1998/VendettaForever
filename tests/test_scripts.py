#!/usr/bin/env python3
"""Tests for the release helper scripts (no external network access required)."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import re
import sys
import tempfile
import threading
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load_script(name: str, relative_path: str):
    spec = importlib.util.spec_from_file_location(name, ROOT / relative_path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


package_addon = load_script("package_addon", "scripts/package_addon.py")
extract_changelog = load_script("extract_changelog", "scripts/extract_changelog.py")
curseforge_upload = load_script("curseforge_upload", "scripts/curseforge_upload.py")


def parse_multipart(body: bytes, boundary: str) -> dict:
    marker = b"--" + boundary.encode("ascii")
    parts: dict = {}
    for chunk in body.split(marker)[1:]:
        if chunk.startswith(b"--"):
            continue
        if chunk.startswith(b"\r\n"):
            chunk = chunk[2:]
        if chunk.endswith(b"\r\n"):
            chunk = chunk[:-2]
        header_blob, separator, payload = chunk.partition(b"\r\n\r\n")
        if not separator:
            raise AssertionError("Malformed multipart part")
        headers = header_blob.decode("utf-8")
        if 'name="metadata"' in headers:
            parts["metadata"] = json.loads(payload.decode("utf-8"))
        elif 'name="file"' in headers:
            match = re.search(r'filename="([^"]+)"', headers)
            if not match:
                raise AssertionError("Multipart file part has no filename")
            parts["filename"] = match.group(1)
            parts["file"] = payload
    return parts


class MockHandler(BaseHTTPRequestHandler):
    state: dict = {}

    def log_message(self, format, *args):  # noqa: A002
        return

    def _send_json(self, status: int, payload) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):  # noqa: N802
        if self.path != "/api/game/wow/versions":
            self._send_json(404, {"error": "not found"})
            return
        self.state["versions_token"] = self.headers.get("X-Api-Token")
        self._send_json(
            200,
            [
                {"id": 17053, "gameVersionTypeID": 88568, "name": "1.60.1"},
                {"id": 99999, "gameVersionTypeID": 88568, "name": "1.60.2"},
                {"id": 517, "gameVersionTypeID": 1, "name": "12.0.0"},
            ],
        )

    def do_POST(self):  # noqa: N802
        if self.path != "/api/projects/1891349/upload-file":
            self._send_json(404, {"error": "not found"})
            return
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        content_type = self.headers.get("Content-Type", "")
        boundary = content_type.split("boundary=", 1)[1].strip().strip('"')
        parts = parse_multipart(body, boundary)
        self.state["upload_token"] = self.headers.get("X-Api-Token")
        self.state["parts"] = parts
        self._send_json(200, {"id": 424242})


@contextlib.contextmanager
def mock_curseforge(state: dict):
    handler = type("TestHandler", (MockHandler,), {"state": state})
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield f"http://127.0.0.1:{server.server_port}", state
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)


class PackageAddonTests(unittest.TestCase):
    def test_normalize_version(self):
        self.assertEqual(package_addon.normalize_version("v1.2.3"), "1.2.3")
        with self.assertRaises(ValueError):
            package_addon.normalize_version("1.2")

    def test_toc_and_core_versions_match(self):
        self.assertEqual(
            package_addon.normalize_version(package_addon.toc_version()),
            package_addon.normalize_version(package_addon.lua_version()),
        )

    def test_package_layout_and_contents(self):
        version = package_addon.normalize_version(package_addon.toc_version())
        with tempfile.TemporaryDirectory() as temporary:
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                zip_path = package_addon.package_addon(Path(temporary))
            self.assertEqual(zip_path.name, f"VendettaForever-{version}.zip")
            self.assertTrue(zip_path.is_file())
            with zipfile.ZipFile(zip_path) as archive:
                names = archive.namelist()
                self.assertIn("VendettaForever/VendettaForever.toc", names)
                self.assertIn("VendettaForever/Core.lua", names)
                self.assertIn("VendettaForever/UI.lua", names)
                self.assertIn("VendettaForever/Main.lua", names)
                self.assertTrue(all(name.startswith("VendettaForever/") for name in names))
                toc = archive.read("VendettaForever/VendettaForever.toc").decode("utf-8")
                self.assertIn(f"## Version: {version}", toc)
        self.assertIn("Built ", output.getvalue())

    def test_requested_version_must_match_toc(self):
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaises(ValueError):
                package_addon.package_addon(Path(temporary), "9.9.9")


class ChangelogExtractionTests(unittest.TestCase):
    def test_extracts_only_the_requested_section(self):
        markdown = (
            "# Changelog\n\n"
            "## [2.0.0] - 2026-01-01\n\n- New thing.\n\n"
            "## [1.5.1] - 2026-12-23\n\n- Fixed thing.\n\n"
            "## [1.5.0] - 2026-12-15\n\n- Old thing.\n"
        )
        section = extract_changelog.extract_section(markdown, "1.5.1")
        self.assertEqual(section, "- Fixed thing.\n")

    def test_missing_section_raises(self):
        with self.assertRaises(ValueError):
            extract_changelog.extract_section("## [1.0.0]\n\n- First.\n", "9.9.9")

    def test_repository_changelog_has_current_version(self):
        version = package_addon.normalize_version(package_addon.toc_version())
        markdown = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
        section = extract_changelog.extract_section(markdown, version)
        self.assertTrue(section.strip())


class CurseForgeUploadTests(unittest.TestCase):
    def test_project_id_is_declared_in_toc(self):
        version, project_id = curseforge_upload.read_toc_info()
        self.assertEqual(package_addon.normalize_version(version), package_addon.normalize_version(package_addon.toc_version()))
        self.assertEqual(project_id, "1891349")

    def test_build_metadata(self):
        metadata = curseforge_upload.build_metadata(
            "1.5.1", "Test notes\n", [17053, 99999], "release", "Custom name"
        )
        self.assertEqual(metadata["displayName"], "Custom name")
        self.assertEqual(metadata["gameVersions"], [17053, 99999])
        self.assertEqual(metadata["releaseType"], "release")
        self.assertEqual(metadata["changelogType"], "markdown")
        self.assertEqual(metadata["changelog"], "Test notes\n")
        with self.assertRaises(curseforge_upload.UploadError):
            curseforge_upload.build_metadata("1.5.1", "notes", [17053], "invalid")

    def test_version_lookup_and_upload_end_to_end(self):
        version = package_addon.normalize_version(package_addon.toc_version())
        state: dict = {}
        with tempfile.TemporaryDirectory() as temporary, mock_curseforge(state) as (base_url, state):
            with contextlib.redirect_stdout(io.StringIO()):
                zip_path = package_addon.package_addon(Path(temporary))
            notes = Path(temporary) / "notes.md"
            notes.write_text("Test release notes\n", encoding="utf-8")
            result = curseforge_upload.upload_release(
                zip_path,
                version,
                notes,
                "1891349",
                "test-token",
                base_url=base_url,
                game_version_names=["1.60.1", "1.60.2"],
                release_type="release",
            )
            self.assertEqual(result["id"], 424242)
            self.assertEqual(state["versions_token"], "test-token")
            self.assertEqual(state["upload_token"], "test-token")
            parts = state["parts"]
            self.assertEqual(parts["filename"], f"VendettaForever-{version}.zip")
            self.assertEqual(parts["file"], zip_path.read_bytes())
            metadata = parts["metadata"]
            self.assertEqual(metadata["displayName"], f"VendettaForever-{version}.zip")
            self.assertEqual(metadata["gameVersions"], [17053, 99999])
            self.assertEqual(metadata["releaseType"], "release")
            self.assertEqual(metadata["changelogType"], "markdown")
            self.assertEqual(metadata["changelog"], "Test release notes\n")

    def test_missing_game_version_name_is_reported(self):
        state: dict = {}
        with mock_curseforge(state) as (base_url, _):
            with self.assertRaises(curseforge_upload.UploadError) as context:
                curseforge_upload.fetch_game_version_ids("test-token", ["9.9.9"], base_url)
            self.assertIn("9.9.9", str(context.exception))
            self.assertIn("1.60.2", str(context.exception))

    def test_wrong_zip_name_is_rejected(self):
        version = package_addon.normalize_version(package_addon.toc_version())
        with tempfile.TemporaryDirectory() as temporary:
            with contextlib.redirect_stdout(io.StringIO()):
                zip_path = package_addon.package_addon(Path(temporary))
            renamed = zip_path.with_name("wrong-name.zip")
            zip_path.rename(renamed)
            with self.assertRaises(curseforge_upload.UploadError):
                curseforge_upload.validate_zip(renamed, version)


if __name__ == "__main__":
    unittest.main(verbosity=2)
