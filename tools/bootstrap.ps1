param([string]$Proxy = '')

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$toolRoot = Join-Path $projectRoot '.local/toolchain'
$downloadRoot = Join-Path $toolRoot 'downloads'
$lock = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'toolchain.lock.json') -Raw | ConvertFrom-Json

function Get-PinnedArchive {
    param([string]$Url, [string]$Name, [string]$ExpectedHash)
    $path = Join-Path $downloadRoot $Name
    if (-not (Test-Path -LiteralPath $path) -or (Test-Path -LiteralPath "$path.aria2")) {
        $aria2 = Get-Command aria2c -ErrorAction SilentlyContinue
        if ($aria2) {
            $arguments = @('--continue=true', '--auto-file-renaming=false', '--max-tries=3', '--summary-interval=10', "--dir=$downloadRoot", "--out=$Name", $Url)
            if ($Proxy) { $arguments = @("--all-proxy=$Proxy") + $arguments }
            & $aria2.Source @arguments | ForEach-Object { Write-Host $_ }
            if ($LASTEXITCODE -ne 0) { throw "Download failed: $Name" }
        } else {
            $request = @{ Uri = $Url; OutFile = $path; UseBasicParsing = $true }
            if ($Proxy) { $request.Proxy = $Proxy }
            Invoke-WebRequest @request
        }
    }
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $ExpectedHash) { throw "SHA256 mismatch: $Name ($actual)" }
    Write-Host "SHA256 verified: $Name"
    return $path
}

Push-Location -LiteralPath $projectRoot
try {
    New-Item -ItemType Directory -Path $downloadRoot -Force | Out-Null
    New-Item -ItemType Directory -Path '.local' -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $projectRoot '.local/.gdignore'), '', [Text.UTF8Encoding]::new($false))
    $editorZip = Get-PinnedArchive $lock.godot.editor_url 'godot-editor.zip' $lock.godot.editor_sha256
    $templateZip = Get-PinnedArchive $lock.godot.templates_url 'godot-templates.tpz' $lock.godot.templates_sha256
    $gutZip = Get-PinnedArchive $lock.gut.archive_url 'gut-9.7.1.zip' $lock.gut.archive_sha256

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $editorRoot = Join-Path $toolRoot 'godot'
    $templatesRoot = Join-Path $toolRoot 'templates'
    New-Item -ItemType Directory -Path $editorRoot, $templatesRoot -Force | Out-Null
    Expand-Archive -LiteralPath $editorZip -DestinationPath $editorRoot -Force
    $archive = [IO.Compression.ZipFile]::OpenRead($templateZip)
    try {
        foreach ($name in @('version.txt', 'windows_debug_x86_64.exe', 'windows_release_x86_64.exe', 'web_nothreads_debug.zip', 'web_nothreads_release.zip')) {
            $entry = $archive.GetEntry("templates/$name")
            if (-not $entry) { throw "Template archive member missing: $name" }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $templatesRoot $name), $true)
        }
    } finally { $archive.Dispose() }

    $gutRoot = Join-Path $projectRoot 'addons/gut'
    if (-not (Test-Path -LiteralPath (Join-Path $gutRoot 'plugin.cfg'))) {
        $archive = [IO.Compression.ZipFile]::OpenRead($gutZip)
        try {
            $prefix = "Gut-$($lock.gut.version)/addons/gut/"
            foreach ($entry in $archive.Entries) {
                if (-not $entry.FullName.StartsWith($prefix) -or $entry.FullName.EndsWith('/')) { continue }
                $relative = $entry.FullName.Substring($prefix.Length)
                $target = [IO.Path]::GetFullPath((Join-Path $gutRoot $relative))
                if (-not $target.StartsWith(([IO.Path]::GetFullPath($gutRoot) + [IO.Path]::DirectorySeparatorChar), [StringComparison]::OrdinalIgnoreCase)) {
                    throw 'Archive path escapes GUT directory'
                }
                New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $false)
            }
        } finally { $archive.Dispose() }
    }

    $python = (Get-Command python -ErrorAction Stop).Source
    $venvPython = Join-Path $projectRoot '.local/venv/Scripts/python.exe'
    if (-not (Test-Path -LiteralPath $venvPython)) {
        & $python -m venv '.local/venv'
        if ($LASTEXITCODE -ne 0) { throw 'Python environment creation failed' }
    }
    $pipArguments = @('-m', 'pip', 'install', '--disable-pip-version-check', '--cache-dir', '.local/pip-cache', '-r', 'requirements-dev.txt')
    if ($Proxy) { $pipArguments += @('--proxy', $Proxy) }
    & $venvPython @pipArguments
    if ($LASTEXITCODE -ne 0) { throw 'Development dependency installation failed' }

    & (Join-Path $PSScriptRoot 'project.ps1') doctor
    if ($LASTEXITCODE -ne 0) { throw 'Toolchain doctor failed' }
    Write-Host 'bootstrap : PASS'
} catch {
    Write-Error $_
    exit 1
} finally { Pop-Location }
