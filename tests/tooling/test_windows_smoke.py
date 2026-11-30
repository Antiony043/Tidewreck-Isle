"""Exercise the exported-game smoke command in a directory with no development tools."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


POWERSHELL = shutil.which("powershell.exe")
SCRIPT = Path(__file__).resolve().parents[2] / "tools" / "project.ps1"
PS_ARGS = ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass"]


@unittest.skipUnless(POWERSHELL, "Windows PowerShell is required")
class WindowsSmokeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.root = Path(temp.name)
        cls.script = cls.root / "tools" / "project.ps1"
        cls.script.parent.mkdir()
        shutil.copyfile(SCRIPT, cls.script)
        cls.exe = cls.root / "build" / "windows" / "island-survival.exe"
        cls.exe.parent.mkdir(parents=True)
        source = """
public class SmokeFixture {
    public static int Main() {
        System.Console.WriteLine(System.Environment.GetEnvironmentVariable("SMOKE_TEST_STDOUT"));
        System.Console.Error.WriteLine(System.Environment.GetEnvironmentVariable("SMOKE_TEST_STDERR"));
        return int.Parse(System.Environment.GetEnvironmentVariable("SMOKE_TEST_EXIT"));
    }
}"""
        subprocess.run(
            [POWERSHELL, *PS_ARGS, "-Command",
             "Add-Type -TypeDefinition $env:SMOKE_TEST_SOURCE -OutputAssembly $env:SMOKE_TEST_EXE "
             "-OutputType ConsoleApplication -ErrorAction Stop"],
            env={**os.environ, "SMOKE_TEST_SOURCE": source, "SMOKE_TEST_EXE": str(cls.exe)},
            check=True, capture_output=True, timeout=30,
        )

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)

    def run_smoke(self, *args, stdout="BOOTSTRAP_READY", stderr="", code=0):
        return subprocess.run(
            [POWERSHELL, *PS_ARGS, "-File", str(self.script), "smoke", *args],
            cwd=self.temp,
            env={**os.environ, "TEMP": str(self.temp), "TMP": str(self.temp),
                 "SMOKE_TEST_STDOUT": stdout, "SMOKE_TEST_STDERR": stderr, "SMOKE_TEST_EXIT": str(code)},
            capture_output=True, timeout=30,
        )

    def evidence(self):
        directories = list(self.temp.glob("island-survival-smoke-*"))
        self.assertEqual(len(directories), 1)
        return directories[0]

    def test_default_export_runs_without_toolchain_and_retains_only_logs(self):
        result = self.run_smoke(stdout="Game engine\nBOOTSTRAP_READY")
        self.assertEqual(result.returncode, 0, result.stderr)
        evidence = self.evidence()
        self.assertIn(b"BOOTSTRAP_READY", (evidence / "stdout.txt").read_bytes())
        self.assertFalse((evidence / "island-survival.exe").exists())
        self.assertEqual((evidence / "sha256.txt").read_text().strip().lower(),
                         hashlib.sha256(self.exe.read_bytes()).hexdigest())

    def test_selected_package_can_be_retained_for_reproduction(self):
        name = "tested build [1].exe"
        shutil.copyfile(self.exe, self.temp / name)
        self.script = self.temp / "project.ps1"
        shutil.copyfile(SCRIPT, self.script)
        result = self.run_smoke("-ArtifactPath", name, "-KeepSmokeCopy")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.evidence() / "island-survival.exe").read_bytes(), self.exe.read_bytes())

    def test_false_marker_engine_error_and_nonzero_exit_each_retain_evidence(self):
        for stdout, stderr, code in [
            ("MISSING_BOOTSTRAP_READY", "", 0),
            ("", "BOOTSTRAP_READY", 0),
            ("BOOTSTRAP_READY", "SCRIPT ERROR: fixture", 0),
            ("BOOTSTRAP_READY", "", 7),
        ]:
            with self.subTest(stdout=stdout, stderr=stderr, code=code):
                before = set(self.temp.glob("island-survival-smoke-*"))
                self.assertNotEqual(self.run_smoke(stdout=stdout, stderr=stderr, code=code).returncode, 0)
                added = set(self.temp.glob("island-survival-smoke-*")) - before
                self.assertEqual(len(added), 1)
                evidence = added.pop()
                self.assertTrue((evidence / "island-survival.exe").is_file())
                self.assertTrue((evidence / "stderr.txt").is_file())
