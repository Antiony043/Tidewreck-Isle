param(
    [ValidateSet('doctor', 'topology', 'check', 'test', 'run', 'editor', 'export', 'smoke')]
    [string]$Task = 'check',
    [string]$GodotPath = '',
    [string]$ArtifactPath = '',
    [string]$TestPath = '',
    [string]$TestName = '',
    [ValidateSet('Windows', 'Web')][string]$Platform = 'Windows',
    [switch]$KeepSmokeCopy
)

$ErrorActionPreference = 'Stop'

if (($TestPath -or $TestName) -and $Task -ne 'test') { throw '-TestPath and -TestName require test.' }
if ($TestName -and -not $TestPath) { throw '-TestName requires an explicit -TestPath.' }
if ($PSBoundParameters.ContainsKey('Platform') -and $Task -ne 'export') { throw '-Platform requires export.' }

function Get-ArtifactSha256 {
    param([string]$Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($Path)
    try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
    finally { $stream.Dispose(); $sha.Dispose() }
}
$projectRoot = Split-Path -Parent $PSScriptRoot

# Check the packaged game using only Windows PowerShell, including outside a checkout.
if ($Task -eq 'smoke') {
    if (-not $ArtifactPath) { $ArtifactPath = Join-Path $projectRoot 'build/windows/island-survival.exe' }
    if (-not (Test-Path -LiteralPath $ArtifactPath -PathType Leaf)) {
        throw "Executable missing: $ArtifactPath. Run export first or supply -ArtifactPath."
    }
    if ([IO.Path]::GetExtension($ArtifactPath) -ne '.exe') { throw 'Expected a Windows .exe.' }
    $smokeDir = Join-Path ([IO.Path]::GetTempPath()) ('island-survival-smoke-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $smokeDir | Out-Null
    Write-Host "Standalone smoke evidence: $smokeDir"
    $standalone = Join-Path $smokeDir 'island-survival.exe'
    $stdout = Join-Path $smokeDir 'stdout.txt'
    $stderr = Join-Path $smokeDir 'stderr.txt'
    Copy-Item -LiteralPath $ArtifactPath -Destination $standalone
    $hash = Get-ArtifactSha256 -Path $standalone
    Set-Content -LiteralPath (Join-Path $smokeDir 'sha256.txt') -Value $hash -Encoding Ascii
    Write-Host "SHA256: $hash"
    $process = Start-Process -FilePath $standalone -ArgumentList @('--headless', '--quit-after', '5') -WorkingDirectory $smokeDir -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $ansi = '\x1B\[[0-?]*[ -/]*[@-~]'
    $outLines = @(Get-Content -LiteralPath $stdout) -replace $ansi, ''
    $allLines = @($outLines) + (@(Get-Content -LiteralPath $stderr) -replace $ansi, '')
    $allLines | ForEach-Object { Write-Host $_ }
    if ($process.ExitCode -ne 0 -or $outLines -cnotcontains 'BOOTSTRAP_READY' -or
        ($allLines -match '(^|\s)(SCRIPT ERROR|ERROR):|\[GUT ERROR\]:')) {
        throw "Standalone smoke failed (exit $($process.ExitCode)); evidence: $smokeDir"
    }
    if (-not $KeepSmokeCopy) { Remove-Item -LiteralPath $standalone }
    Write-Host 'smoke : PASS'
    exit 0
}
if ($ArtifactPath -or $KeepSmokeCopy) { throw '-ArtifactPath and -KeepSmokeCopy require the smoke task.' }

$pythonPath = Join-Path $projectRoot '.local/venv/Scripts/python.exe'

function Invoke-Checked {
    param([string]$Executable, [string[]]$Arguments)
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed ($LASTEXITCODE): $Executable $($Arguments -join ' ')"
    }
}

function Invoke-Godot {
    param([string[]]$Arguments)
    $output = & $script:godotExecutable @Arguments 2>&1
    $code = $LASTEXITCODE
    $output | ForEach-Object { Write-Host $_ }
    $plain = [regex]::Replace(($output | Out-String), '\x1B\[[0-?]*[ -/]*[@-~]', '')
    if ($code -ne 0 -or ($plain | Select-String -Pattern '(^|\s)(SCRIPT ERROR|ERROR):|\[GUT ERROR\]:')) {
        throw "Godot failed or reported an engine/script error (exit $code): $($Arguments -join ' ')"
    }
}

function Import-Project {
    Invoke-Godot -Arguments @('--headless', '--path', $projectRoot, '--editor', '--quit')
}

Push-Location -LiteralPath $projectRoot
try {
    if (-not (Test-Path -LiteralPath $pythonPath)) {
        throw 'Project Python environment missing. Run tools/bootstrap.ps1 first.'
    }
    if ($Task -eq 'topology') {
        Invoke-Checked $pythonPath @('tools/check_repository.py')
        exit 0
    }

    $lock = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'toolchain.lock.json') -Raw | ConvertFrom-Json

    if ($GodotPath) {
        $godotExecutable = (Resolve-Path -LiteralPath $GodotPath).Path
    } elseif ($env:GODOT_EXECUTABLE) {
        $godotExecutable = (Resolve-Path -LiteralPath $env:GODOT_EXECUTABLE).Path
    } else {
        $godotExecutable = Join-Path $projectRoot '.local/toolchain/godot/Godot_v4.7.2-stable_win64_console.exe'
    }
    if (-not (Test-Path -LiteralPath $godotExecutable)) {
        throw 'Godot editor missing. Run tools/bootstrap.ps1 or supply -GodotPath.'
    }
    $version = (& $godotExecutable --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $version -ne $lock.godot.reported_version) {
        throw "Godot version mismatch: expected $($lock.godot.reported_version), got $version"
    }

    switch ($Task) {
        'doctor' {
            Write-Host "Godot: $version"
            Invoke-Checked $pythonPath @('--version')
            Invoke-Checked $pythonPath @('-c', "import importlib.metadata as m; v=m.version('gdtoolkit'); print('gdtoolkit:',v); assert v=='$($lock.gdtoolkit.version)'")
            $plugin = Get-Content -LiteralPath 'addons/gut/plugin.cfg' -Raw
            if ($plugin -notmatch ('version="' + [regex]::Escape($lock.gut.version) + '"')) {
                throw 'GUT version mismatch'
            }
            foreach ($name in @('windows_debug_x86_64.exe', 'windows_release_x86_64.exe',
                                'web_nothreads_debug.zip', 'web_nothreads_release.zip')) {
                if (-not (Test-Path -LiteralPath ".local/toolchain/templates/$name")) {
                    throw "Template missing: $name"
                }
            }
            $templateVersion = (Get-Content -LiteralPath '.local/toolchain/templates/version.txt' -Raw).Trim()
            if ($templateVersion -ne "$($lock.godot.version).stable") { throw 'Template version mismatch' }
            Write-Host "GUT: $($lock.gut.version); Windows/Web templates: $templateVersion"
        }
        'check' {
            Invoke-Checked $pythonPath @('tools/check_repository.py')
            Invoke-Checked $pythonPath @('-m', 'unittest', 'discover', '-s', 'tests/tooling', '-v')
            Invoke-Checked (Join-Path (Split-Path $pythonPath) 'gdformat.exe') @('--check', 'src', 'tests/unit', 'tests/integration', 'tests/fixtures', 'tools')
            Invoke-Checked (Join-Path (Split-Path $pythonPath) 'gdlint.exe') @('src', 'tests/unit', 'tests/integration', 'tests/fixtures', 'tools')
            Import-Project
            Invoke-Godot -Arguments @('--headless', '--path', $projectRoot, '--script', 'tools/check_scripts.gd')
        }
        'test' {
            Import-Project
            New-Item -ItemType Directory -Path '.local/validation' -Force | Out-Null
            $testArguments = @('--headless', '--path', $projectRoot, '--script', 'addons/gut/gut_cmdln.gd', '-gexit', '-gjunit_xml_file=res://.local/validation/gut.xml')
            if ($TestPath) { $testArguments += "-gtest=$TestPath" }
            else { $testArguments += @('-gdir=res://tests', '-ginclude_subdirs') }
            if ($TestName) { $testArguments += "-gunit_test_name=$TestName" }
            Write-Host "GUT targets: $($TestPath); filter: $($TestName)"
            Invoke-Godot -Arguments $testArguments
        }
        'run' { Invoke-Checked $godotExecutable @('--path', $projectRoot) }
        'editor' { Invoke-Checked $godotExecutable @('--path', $projectRoot, '--editor') }
        'export' {
            $web = $Platform -eq 'Web'
            $directory = Join-Path $projectRoot $(if ($web) { 'build/web' } else { 'build/windows' })
            $artifact = Join-Path $directory $(if ($web) { 'index.html' } else { 'island-survival.exe' })
            $preset = if ($web) { 'Web' } else { 'Windows Desktop' }
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $projectRoot 'build/.gdignore'), '', [Text.UTF8Encoding]::new($false))
            foreach ($name in @('BUILD.txt', 'BUILD.json', 'SHA256SUMS.txt')) {
                $previous = Join-Path $directory $name
                if (Test-Path -LiteralPath $previous) { Remove-Item -LiteralPath $previous }
            }
            Import-Project
            Invoke-Godot -Arguments @('--headless', '--path', $projectRoot, '--export-release', $preset, $artifact)
            $required = if ($web) { @('index.html', 'index.js', 'index.wasm', 'index.pck') } else { @('island-survival.exe') }
            foreach ($name in $required) {
                if (-not (Test-Path -LiteralPath (Join-Path $directory $name) -PathType Leaf)) {
                    throw "Export returned without producing $name"
                }
            }
            $hash = Get-ArtifactSha256 -Path $artifact
            $commit = (& git -C $projectRoot rev-parse HEAD | Out-String).Trim()
            if ($LASTEXITCODE -ne 0) { throw 'Cannot record the source commit.' }
            $changes = @(& git -C $projectRoot status --short)
            if ($LASTEXITCODE -ne 0) { throw 'Cannot record the worktree state.' }
            $content = Get-Content -LiteralPath (Join-Path $projectRoot 'src/save/save_repository.gd') -Raw
            $contentVersion = [regex]::Match($content, '(?m)^const CONTENT_VERSION := (\d+)')
            if (-not $contentVersion.Success) { throw 'Save content version is missing.' }
            $utf8 = [Text.UTF8Encoding]::new($false)
            $files = @()
            $payloads = if ($web) { Get-ChildItem -LiteralPath $directory -Filter 'index.*' -File | Sort-Object Name } else { Get-Item -LiteralPath $artifact }
            foreach ($file in $payloads) {
                $files += [ordered]@{file=$file.Name; bytes=$file.Length; sha256=(Get-ArtifactSha256 -Path $file.FullName)}
            }
            [IO.File]::WriteAllText((Join-Path $directory 'SHA256SUMS.txt'), (($files | ForEach-Object { "$($_.sha256)  $($_.file)" }) -join "`n") + "`n", $utf8)
            $record = [ordered]@{
                commit=$commit; working_tree=$(if ($changes.Count) { 'modified' } else { 'clean' });
                content_version=[int]$contentVersion.Groups[1].Value; engine=$version;
                source_worktree=$projectRoot; platform=$Platform.ToLowerInvariant();
                export_preset=$preset; export_completed_utc=[DateTime]::UtcNow.ToString('o');
                files=$files; runtime_evidence=@{status='Not evaluated for this export'}
            }
            if ($web) { $record.thread_support = $false }
            $json = ($record | ConvertTo-Json -Depth 8) + "`n"
            $metadata = @(
                "Commit: $commit",
                "Working tree: $(if ($changes.Count) { 'modified' } else { 'clean' })",
                "Content version: $($contentVersion.Groups[1].Value)",
                "Godot: $version / Standard / Compatibility / Windows x86_64",
                "Bytes: $((Get-Item -LiteralPath $artifact).Length)",
                "SHA256: $hash",
                "Built UTC: $([DateTime]::UtcNow.ToString('o'))"
            )
            [IO.File]::WriteAllText((Join-Path $directory 'BUILD.txt'), $(if ($web) { $json } else { ($metadata -join "`n") + "`n" }), $utf8)
            if (-not $web) { [IO.File]::WriteAllText((Join-Path $directory 'BUILD.json'), $json, $utf8) }
            Write-Host "SHA256: $hash"
        }
    }
    Write-Host "$Task : PASS"
} catch {
    Write-Error $_
    exit 1
} finally {
    Pop-Location
}
