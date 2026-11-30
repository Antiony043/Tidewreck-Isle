"""Execute only the bootstrap download function, with no network or installation."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import zipfile


POWERSHELL = shutil.which("powershell.exe")
BOOTSTRAP = Path(__file__).resolve().parents[2] / "tools" / "bootstrap.ps1"

FUNCTION_SETUP = r"""
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$ProgressPreference = 'SilentlyContinue'
Import-Module Microsoft.PowerShell.Utility
Import-Module Microsoft.PowerShell.Archive
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    $env:BOOTSTRAP_SOURCE, [ref]$null, [ref]$null)
$function = $ast.Find({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Get-PinnedArchive'
}, $false)
if (-not $function) { throw 'Get-PinnedArchive function not found' }
. ([scriptblock]::Create($function.Extent.Text))

$downloadRoot = $env:BOOTSTRAP_TEST_CACHE
$archiveName = 'archive [test].zip'
$expectedPath = Join-Path $downloadRoot $archiveName
$Proxy = ''
$script:downloadCalls = 0
$script:downloadExit = 0
function Get-Command {
    param($Name, $ErrorAction)
    if ($Name -eq 'aria2c') {
        return [pscustomobject]@{ Source = 'Invoke-TestDownloader' }
    }
    Microsoft.PowerShell.Core\Get-Command @PSBoundParameters
}
function Invoke-TestDownloader {
    $script:downloadCalls++
    Write-Output 'Download progress: 100%'
    [IO.File]::Copy($env:BOOTSTRAP_TEST_FIXTURE, $expectedPath, $true)
    & $env:ComSpec /d /c "exit $script:downloadExit"
}
function Invoke-WebRequest { throw 'Network calls are forbidden in this test' }
"""


@unittest.skipUnless(POWERSHELL, "Windows PowerShell is required")
class BootstrapScriptTest(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.cache = self.root / "缓存 目录 [下载]"
        self.cache.mkdir()
        self.archive = self.cache / "archive [test].zip"
        self.fixture = self.root / "fixture.zip"
        with zipfile.ZipFile(self.fixture, "w") as archive:
            archive.writestr("marker.txt", "bootstrap-fixture")

    def run_function(self, body: str) -> None:
        script = FUNCTION_SETUP + "\ntry {\n" + body + """
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
exit 0
"""
        script_path = self.root / "test_case.ps1"
        script_path.write_text(script, encoding="utf-8")
        env = os.environ.copy()
        env.update(
            BOOTSTRAP_SOURCE=str(BOOTSTRAP),
            BOOTSTRAP_TEST_CACHE=str(self.cache),
            BOOTSTRAP_TEST_FIXTURE=str(self.fixture),
            BOOTSTRAP_TEST_HASH=hashlib.sha256(self.fixture.read_bytes()).hexdigest(),
        )
        result = subprocess.run(
            [POWERSHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
             "-OutputFormat", "Text", "-File", str(script_path)],
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=20,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_download_progress_does_not_pollute_returned_archive_path(self) -> None:
        self.run_function(r"""
$result = Get-PinnedArchive 'https://example.invalid/archive.zip' $archiveName $env:BOOTSTRAP_TEST_HASH
if (@($result).Count -ne 1 -or $result -isnot [string]) {
    throw "Expected one string path; got $($result.GetType().FullName), count=$(@($result).Count)"
}
if ($result -ne $expectedPath) { throw 'Returned the wrong archive path' }
$expanded = Join-Path $downloadRoot 'expanded'
Expand-Archive -LiteralPath $result -DestinationPath $expanded
if ((Get-Content -LiteralPath (Join-Path $expanded 'marker.txt') -Raw) -ne 'bootstrap-fixture') {
    throw 'LiteralPath archive extraction failed'
}
if ($script:downloadCalls -ne 1) { throw 'Expected one download' }
""")

    def test_nonzero_download_exit_is_rejected(self) -> None:
        self.run_function(r"""
$script:downloadExit = 7
try {
    $null = Get-PinnedArchive 'https://example.invalid/archive.zip' $archiveName $env:BOOTSTRAP_TEST_HASH
    throw 'Expected the failed download to be rejected'
} catch {
    if ($_.Exception.Message -ne "Download failed: $archiveName") { throw }
}
if ($script:downloadCalls -ne 1) { throw 'Download failure branch was not exercised' }
""")

    def test_valid_cached_archive_skips_download(self) -> None:
        shutil.copyfile(self.fixture, self.archive)
        self.run_function(r"""
$result = Get-PinnedArchive 'https://example.invalid/archive.zip' $archiveName $env:BOOTSTRAP_TEST_HASH
if ($result -isnot [string] -or $result -ne $expectedPath) { throw 'Invalid cached path' }
if ($script:downloadCalls -ne 0) { throw 'Cached archive was downloaded again' }
""")

    def test_cached_archive_with_wrong_hash_is_rejected(self) -> None:
        self.archive.write_bytes(b"corrupt-archive")
        self.run_function(r"""
try {
    $null = Get-PinnedArchive 'https://example.invalid/archive.zip' $archiveName $env:BOOTSTRAP_TEST_HASH
    throw 'Expected the invalid hash to be rejected'
} catch {
    if (-not $_.Exception.Message.StartsWith("SHA256 mismatch: $archiveName")) { throw }
}
if ($script:downloadCalls -ne 0) { throw 'Expected to validate the cached archive' }
""")


if __name__ == "__main__":
    unittest.main()
