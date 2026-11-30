"""Exercise command failure reporting and exported-build provenance."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "project.ps1"
POWERSHELL = shutil.which("powershell.exe")
GIT = shutil.which("git")
PS_ARGS = ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass"]


@unittest.skipUnless(POWERSHELL, "Windows PowerShell is required")
class ProjectCommandTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def invoke_wrapper(self, output):
        engine = self.root / "engine.cmd"
        engine.write_text("@echo off\necho " + output + "\nexit /b 0\n", encoding="ascii")
        probe = self.root / "probe.ps1"
        probe.write_text("""
$ErrorActionPreference = 'Stop'
$ast = [System.Management.Automation.Language.Parser]::ParseFile($env:PROJECT_COMMAND_SCRIPT, [ref]$null, [ref]$null)
$function = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-Godot' }, $true)
. ([scriptblock]::Create($function.Extent.Text))
$script:godotExecutable = $env:PROJECT_COMMAND_ENGINE
Invoke-Godot -Arguments @('--headless')
""", encoding="utf-8")
        return subprocess.run(
            [POWERSHELL, *PS_ARGS, "-File", str(probe)],
            env={**os.environ, "PROJECT_COMMAND_SCRIPT": str(SCRIPT),
                 "PROJECT_COMMAND_ENGINE": str(engine)},
            capture_output=True, timeout=30,
        )

    def test_gut_zero_tests_is_failure_even_when_engine_exits_zero(self):
        result = self.invoke_wrapper("[GUT ERROR]: Nothing was run.")
        self.assertNotEqual(result.returncode, 0, result.stdout)

    def test_ordinary_engine_output_remains_successful(self):
        result = self.invoke_wrapper("Fixture engine check passed")
        self.assertEqual(result.returncode, 0, result.stderr)

    def prepare_doctor_fixture(self):
        tools = self.root / "tools"
        tools.mkdir()
        script = tools / "project.ps1"
        shutil.copyfile(SCRIPT, script)
        shutil.copyfile(ROOT / "tools" / "toolchain.lock.json", tools / "toolchain.lock.json")
        lock = json.loads((tools / "toolchain.lock.json").read_text(encoding="utf-8"))
        environment = self.root / ".local" / "venv"
        subprocess.run([sys.executable, "-m", "venv", "--without-pip", str(environment)],
                       check=True, capture_output=True, timeout=30)
        version = lock["gdtoolkit"]["version"]
        metadata = environment / "Lib" / "site-packages" / f"gdtoolkit-{version}.dist-info"
        metadata.mkdir()
        (metadata / "METADATA").write_text(
            f"Metadata-Version: 2.1\nName: gdtoolkit\nVersion: {version}\n", encoding="utf-8")
        plugin = self.root / "addons" / "gut" / "plugin.cfg"
        plugin.parent.mkdir(parents=True)
        plugin.write_text(f'[plugin]\nversion="{lock["gut"]["version"]}"\n', encoding="ascii")
        templates = self.root / ".local" / "toolchain" / "templates"
        templates.mkdir(parents=True)
        (templates / "version.txt").write_text(lock["godot"]["version"] + ".stable\n", encoding="ascii")
        for name in ["windows_debug_x86_64.exe", "windows_release_x86_64.exe",
                     "web_nothreads_debug.zip", "web_nothreads_release.zip"]:
            (templates / name).touch()
        engine = self.root / "engine.cmd"
        engine.write_text("@echo off\necho " + lock["godot"]["reported_version"] + "\nexit /b 0\n",
                          encoding="ascii")
        return script, engine, templates

    def test_doctor_reports_complete_windows_and_web_templates(self):
        script, engine, _ = self.prepare_doctor_fixture()
        result = subprocess.run([POWERSHELL, *PS_ARGS, "-File", str(script), "doctor",
                                 "-GodotPath", str(engine)], cwd=self.root,
                                capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(b"Windows/Web templates:", result.stdout)
        self.assertIn(b"doctor : PASS", result.stdout)

    def test_doctor_rejects_each_missing_web_template(self):
        script, engine, templates = self.prepare_doctor_fixture()
        for name in ["web_nothreads_debug.zip", "web_nothreads_release.zip"]:
            with self.subTest(template=name):
                (templates / name).unlink()
                result = subprocess.run([POWERSHELL, *PS_ARGS, "-File", str(script), "doctor",
                                         "-GodotPath", str(engine)], cwd=self.root,
                                        capture_output=True, timeout=30)
                (templates / name).touch()
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn(f"Template missing: {name}".encode(), result.stdout + result.stderr)
                self.assertNotIn(b"doctor : PASS", result.stdout)

    def prepare_export_fixture(self):
        tools = self.root / "tools"
        tools.mkdir()
        script = tools / "project.ps1"
        shutil.copyfile(SCRIPT, script)
        shutil.copyfile(ROOT / "tools" / "toolchain.lock.json", tools / "toolchain.lock.json")
        python = self.root / ".local" / "venv" / "Scripts" / "python.exe"
        python.parent.mkdir(parents=True)
        python.touch()  # Export only checks its presence; it does not invoke Python.
        source = self.root / "src" / "save" / "save_repository.gd"
        source.parent.mkdir(parents=True)
        source.write_text("const CONTENT_VERSION := 28\n", encoding="utf-8")
        payload = self.root / "fixture.bin"
        payload.write_bytes(b"export one")
        engine = self.root / "engine.cmd"
        engine.write_text('@echo off\nif "%~1"=="--version" (\n echo 4.7.2.stable.official.ed1daf0bf\n exit /b 0\n)\nif "%~4"=="--export-release" copy /b fixture.bin "%~6" >nul\nexit /b 0\n', encoding="ascii")
        (self.root / ".gitignore").write_text(".local/\nbuild/\n", encoding="utf-8")
        subprocess.run([GIT, "init", "-q"], cwd=self.root, check=True, capture_output=True)
        subprocess.run([GIT, "add", "."], cwd=self.root, check=True, capture_output=True)
        subprocess.run([GIT, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                        "commit", "-qm", "fixture"], cwd=self.root, check=True, capture_output=True)
        expected_head = subprocess.check_output([GIT, "rev-parse", "HEAD"], cwd=self.root).decode().strip()
        return script, source, payload, engine, expected_head

    @unittest.skipUnless(GIT, "Git is required")
    def test_successful_export_refreshes_hash_version_and_source_state(self):
        script, source, payload, engine, expected_head = self.prepare_export_fixture()

        def export():
            result = subprocess.run([POWERSHELL, *PS_ARGS, "-File", str(script), "export",
                                     "-GodotPath", str(engine)], cwd=self.root,
                                    capture_output=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            exe = self.root / "build" / "windows" / "island-survival.exe"
            self.assertEqual(exe.read_bytes(), payload.read_bytes())
            metadata = exe.with_name("BUILD.txt")
            self.assertTrue(metadata.is_file(), "a successful export must replace provenance too")
            text = metadata.read_text(encoding="utf-8")
            self.assertIn(hashlib.sha256(exe.read_bytes()).hexdigest(), text.lower())
            self.assertIn(expected_head, text)
            return text

        first = export()
        self.assertIn("Content version: 28", first)
        self.assertIn("Working tree: clean", first)
        payload.write_bytes(b"export two")
        source.write_text("const CONTENT_VERSION := 29\n", encoding="utf-8")
        second = export()
        self.assertIn("Content version: 29", second)
        self.assertIn("Working tree: modified", second)
        self.assertNotEqual(first, second)

    @unittest.skipUnless(GIT, "Git is required")
    def test_web_export_records_all_payload_hashes_and_current_source(self):
        script, _, payload, engine, expected_head = self.prepare_export_fixture()
        engine.write_text(engine.read_text(encoding="ascii").replace(
            'if "%~4"=="--export-release" copy /b fixture.bin "%~6" >nul',
            'if "%~4"=="--export-release" (\n'
            ' copy /b fixture.bin "%~6" >nul\n'
            ' for %%f in (index.js index.wasm index.pck) do copy /b fixture.bin build\\web\\%%f >nul\n)'
        ), encoding="ascii")
        result = subprocess.run([POWERSHELL, *PS_ARGS, "-File", str(script), "export",
                                 "-Platform", "Web", "-GodotPath", str(engine)], cwd=self.root,
                                capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        directory = self.root / "build" / "web"
        metadata = json.loads((directory / "BUILD.txt").read_text(encoding="utf-8"))
        self.assertEqual(metadata["commit"], expected_head)
        self.assertEqual(metadata["platform"], "web")
        self.assertFalse(metadata["thread_support"])
        self.assertEqual(metadata["content_version"], 28)
        self.assertEqual(metadata["working_tree"], "modified")
        names = {row["file"] for row in metadata["files"]}
        self.assertTrue({"index.html", "index.js", "index.wasm", "index.pck"}.issubset(names))
        for row in metadata["files"]:
            data = (directory / row["file"]).read_bytes()
            self.assertEqual(row["bytes"], len(data))
            self.assertEqual(row["sha256"], hashlib.sha256(data).hexdigest())
        self.assertEqual((directory / "index.pck").read_bytes(), payload.read_bytes())

    @unittest.skipUnless(GIT, "Git is required")
    def test_failed_export_cannot_keep_previous_success_metadata(self):
        script, _, _, engine, _ = self.prepare_export_fixture()
        command = [POWERSHELL, *PS_ARGS, "-File", str(script), "export", "-GodotPath", str(engine)]
        first = subprocess.run(command, cwd=self.root, capture_output=True, timeout=30)
        self.assertEqual(first.returncode, 0, first.stderr)
        directory = self.root / "build" / "windows"
        engine.write_text(engine.read_text(encoding="ascii").replace(
            'if "%~4"=="--export-release" copy /b fixture.bin "%~6" >nul',
            'if "%~4"=="--export-release" exit /b 2'
        ), encoding="ascii")
        failed = subprocess.run(command, cwd=self.root, capture_output=True, timeout=30)
        self.assertNotEqual(failed.returncode, 0)
        for name in ["BUILD.txt", "BUILD.json", "SHA256SUMS.txt"]:
            self.assertFalse((directory / name).exists(), f"failed export left stale {name}")

    @unittest.skipUnless(GIT, "Git is required")
    def test_failed_import_invalidates_candidate_metadata_but_keeps_payload(self):
        script, _, _, engine, _ = self.prepare_export_fixture()
        engine.write_text(engine.read_text(encoding="ascii").replace(
            'if "%~4"=="--export-release" copy /b fixture.bin "%~6" >nul',
            'echo ERROR: fixture import failed\nexit /b 2'
        ), encoding="ascii")
        for platform, artifact in [("Windows", "island-survival.exe"), ("Web", "index.html")]:
            with self.subTest(platform=platform):
                directory = self.root / "build" / platform.lower()
                directory.mkdir(parents=True)
                (directory / artifact).write_bytes(b"previous payload")
                for name in ["BUILD.txt", "BUILD.json", "SHA256SUMS.txt"]:
                    (directory / name).write_text("previous success", encoding="utf-8")
                failed = subprocess.run(
                    [POWERSHELL, *PS_ARGS, "-File", str(script), "export", "-Platform", platform,
                     "-GodotPath", str(engine)], cwd=self.root, capture_output=True, timeout=30,
                )
                self.assertNotEqual(failed.returncode, 0)
                self.assertIn(b"fixture import failed", failed.stdout + failed.stderr)
                self.assertEqual((directory / artifact).read_bytes(), b"previous payload")
                for name in ["BUILD.txt", "BUILD.json", "SHA256SUMS.txt"]:
                    self.assertFalse((directory / name).exists(), f"failed import left stale {name}")


    @unittest.skipUnless((ROOT / ".local/toolchain/godot/Godot_v4.7.2-stable_win64_console.exe").is_file(),
                         "Fixed Godot editor is required")
    def test_project_compiler_checks_unreferenced_method_bodies(self):
        (self.root / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="CompilerFixture"\n', encoding="utf-8")
        source = self.root / "src"
        source.mkdir()
        (source / "entry.gd").write_text("extends Node\n", encoding="utf-8")
        probe = source / "probe.gd"
        probe.write_text("extends RefCounted\nfunc value() -> int:\n\treturn 3\n", encoding="utf-8")
        scene = self.root / "scenes" / "app" / "app_root.tscn"
        scene.parent.mkdir(parents=True)
        scene.write_text('[gd_scene load_steps=2 format=3]\n'
                         '[ext_resource type="Script" path="res://src/entry.gd" id="1"]\n'
                         '[node name="AppRoot" type="Node"]\nscript=ExtResource("1")\n', encoding="utf-8")
        (self.root / "tests" / "fixtures").mkdir(parents=True)
        checker = self.root / "tools" / "check_scripts.gd"
        checker.parent.mkdir()
        shutil.copyfile(ROOT / "tools" / "check_scripts.gd", checker)
        engine = ROOT / ".local/toolchain/godot/Godot_v4.7.2-stable_win64_console.exe"
        command = [str(engine), "--headless", "--path", str(self.root), "--script", str(checker),
                   "--log-file", str(self.root / "engine.log")]
        valid = subprocess.run(command, capture_output=True, timeout=30)
        self.assertEqual(valid.returncode, 0, valid.stderr)
        self.assertIn(b"TYPE_CHECK_PASSED", valid.stdout)
        probe.write_text("extends RefCounted\nfunc value() -> int:\n\treturn Vector2.ONE\n", encoding="utf-8")
        invalid = subprocess.run(command, capture_output=True, timeout=30)
        self.assertNotEqual(invalid.returncode, 0, invalid.stdout)
        self.assertIn(b"probe.gd", invalid.stdout + invalid.stderr)
        self.assertNotIn(b"TYPE_CHECK_PASSED", invalid.stdout)
