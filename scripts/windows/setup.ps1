<#
.SYNOPSIS
  One-command FraudGraph setup for Windows. Picks the install route by itself.

.DESCRIPTION
  Decides, in order:
    1. WSL      - a working WSL Linux distro with bash, curl, tar and xz: everything installs inside WSL.
    2. Native   - Python 3.12 and Node 20+ already on Windows: uses them (venv in .venv\).
    3. Install  - neither, but winget is available: installs Python 3.12 + Node LTS, then native.
    4. Stop     - none of the above: prints what to install.
  Then offers to save a Gemini key in .env, runs the checks and offers to start the app.

.EXAMPLE
  .\setup.cmd                    # decide automatically
  .\setup.cmd -Run               # ...and start the app when done
  .\setup.cmd -Mode native       # force a route: auto | wsl | native
  .\setup.cmd -SkipChecks
  .\setup.cmd -DryRun            # only show what would be done
#>
param(
    [ValidateSet("auto", "wsl", "native")][string]$Mode = "auto",
    [switch]$Run,
    [switch]$SkipChecks,
    [switch]$DryRun
)
$ErrorActionPreference = "Stop"
$Repo = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Fg = Join-Path $PSScriptRoot "fg.ps1"
Set-Location $Repo

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Note($msg) { Write-Host "    $msg" -ForegroundColor DarkGray }
function Test-Interactive { -not [Console]::IsInputRedirected }

function Update-SessionPath {
    # Pick up PATH changes made by installers without opening a new window.
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user"
}

function Test-Wsl {
    # wsl.exe exists on most Windows 10/11 machines even with no distro installed, so actually run something.
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { return @{ Ok = $false; Why = "WSL is not installed" } }
    $out = & wsl.exe -e bash -c "for t in curl tar xz; do command -v `$t >/dev/null || echo missing:`$t; done; echo ok" 2>$null
    if ($LASTEXITCODE -ne 0 -or -not ($out -match "ok")) { return @{ Ok = $false; Why = "WSL has no working Linux distro" } }
    $missing = @($out | Where-Object { $_ -like "missing:*" } | ForEach-Object { $_.Substring(8) })
    if ($missing.Count -gt 0) { return @{ Ok = $false; Why = "WSL is missing: $($missing -join ', ') (sudo apt install curl tar xz-utils)" } }
    return @{ Ok = $true; Why = "WSL distro is ready" }
}

function Get-Python312 {
    # Returns a description of a usable Python 3.12, or $null. Ignores the Microsoft Store alias stubs.
    $py = Get-Command py -ErrorAction SilentlyContinue
    if ($py) {
        $v = & py -3.12 --version 2>$null
        if ($LASTEXITCODE -eq 0 -and $v -match "3\.12") { return "py -3.12 ($v)" }
    }
    $python = Get-Command python -ErrorAction SilentlyContinue
    if ($python -and $python.Source -notlike "*WindowsApps*") {
        $v = & python --version 2>$null
        if ($v -match "3\.12") { return "python ($v)" }
    }
    return $null
}

function Get-Node20 {
    if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npm -ErrorAction SilentlyContinue)) { return $null }
    $v = (& node --version 2>$null) -replace "^v", ""
    if ($v -and [int]($v.Split(".")[0]) -ge 20) { return "node v$v" }
    return $null
}

function Install-WithWinget($id, $label, $extra) {
    Write-Step "Installing $label with winget (a Windows permission prompt may appear)"
    $wingetArgs = @("install", "-e", "--id", $id, "--silent", "--accept-source-agreements", "--accept-package-agreements") + $extra
    & winget @wingetArgs
    # winget returns non-zero when the package is already installed; re-check instead of trusting the code.
    Update-SessionPath
}

function Invoke-Fg([string[]]$fgArgs) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File $Fg @fgArgs
    if ($LASTEXITCODE -ne 0) { throw "fg.ps1 $($fgArgs -join ' ') failed (exit $LASTEXITCODE)" }
}

# ---------------- Decide ----------------
Write-Step "Checking this machine"
$wsl = Test-Wsl
$pyFound = Get-Python312
$nodeFound = Get-Node20
$hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
Write-Note "WSL:        $($wsl.Why)"
Write-Note "Python 3.12: $(if ($pyFound) { $pyFound } else { 'not found' })"
Write-Note "Node 20+:    $(if ($nodeFound) { $nodeFound } else { 'not found' })"
Write-Note "winget:      $(if ($hasWinget) { 'available' } else { 'not found' })"

$route = $null
switch ($Mode) {
    "wsl" {
        if (-not $wsl.Ok) { throw "-Mode wsl requested, but $($wsl.Why). Install WSL (wsl --install) or run without -Mode." }
        $route = "wsl"
    }
    "native" { $route = "native" }
    default {
        if ($wsl.Ok) { $route = "wsl" }
        elseif ($pyFound -and $nodeFound) { $route = "native" }
        elseif ($hasWinget) { $route = "native" }
        else {
            Write-Host ""
            Write-Host "Can't set up automatically: no WSL, no Python 3.12 / Node 20+, and no winget." -ForegroundColor Yellow
            Write-Host "Install these, then run .\setup.cmd again:"
            Write-Host "  Python 3.12  https://www.python.org/downloads/  (tick 'Add python.exe to PATH')"
            Write-Host "  Node 20 LTS  https://nodejs.org/"
            Write-Host "Or install WSL instead (admin PowerShell): wsl --install, reboot, run .\setup.cmd"
            exit 1
        }
    }
}

$toInstall = @()
if ($route -eq "native") {
    if (-not $pyFound) { $toInstall += "Python 3.12" }
    if (-not $nodeFound) { $toInstall += "Node LTS" }
    if ($toInstall.Count -gt 0 -and -not $hasWinget) {
        throw "Native setup needs $($toInstall -join ' and '), and winget is not available. Install them manually (python.org, nodejs.org) and run again."
    }
}

Write-Host ""
$plan = if ($route -eq "wsl") { "Set up inside WSL (nothing installed on Windows)" }
        elseif ($toInstall.Count) { "Install $($toInstall -join ' + ') with winget, then set up natively on Windows" }
        else { "Set up natively on Windows with the installed Python and Node" }
Write-Host "Plan: $plan" -ForegroundColor Green
if ($DryRun) { Write-Note "Dry run: stopping here."; exit 0 }

# ---------------- Install prerequisites (native only) ----------------
if ($toInstall -contains "Python 3.12") {
    Install-WithWinget "Python.Python.3.12" "Python 3.12" @("--override", "/quiet InstallAllUsers=0 PrependPath=1 Include_launcher=1")
    $pyFound = Get-Python312
    if (-not $pyFound) { throw "Python 3.12 still not found after installing. Open a new PowerShell window and run .\setup.cmd again." }
}
if ($toInstall -contains "Node LTS") {
    Install-WithWinget "OpenJS.NodeJS.LTS" "Node.js LTS" @()
    $nodeFound = Get-Node20
    if (-not $nodeFound) { throw "Node still not found after installing. Open a new PowerShell window and run .\setup.cmd again." }
}

# ---------------- Set up ----------------
$fgMode = @(); if ($route -eq "native") { $fgMode = @("-Native") }
Write-Step "Setting up ($route)"
Invoke-Fg (@("setup") + $fgMode)

# Offer to save a Gemini key (optional: every deterministic feature works without it).
$envFile = Join-Path $Repo ".env"
if ((Test-Path $envFile) -and (Test-Interactive) -and -not (Select-String -Path $envFile -Pattern "^GEMINI_API_KEY=.+" -Quiet)) {
    $key = Read-Host "Paste a GEMINI_API_KEY (Enter to skip; get one at https://aistudio.google.com/apikey)"
    if ($key.Trim()) {
        $lines = @("GEMINI_API_KEY=$($key.Trim())") + @(Get-Content $envFile | Where-Object { $_ -notmatch "^GEMINI_API_KEY=" })
        [IO.File]::WriteAllLines($envFile, $lines)   # UTF-8 without BOM, so python-dotenv reads the first line cleanly
        Write-Step "Saved GEMINI_API_KEY to .env"
    }
}

if (-not $SkipChecks) {
    Write-Step "Running checks (tests, typecheck, build)"
    Invoke-Fg (@("check") + $fgMode)
}

$devCmd = ".\scripts\windows\fg.ps1 dev" + $(if ($route -eq "native") { " -Native" } else { "" })
Write-Host ""
Write-Host "Setup complete ($route)." -ForegroundColor Green
Write-Host "Start the app any time with:  $devCmd"
Write-Host "Then open http://127.0.0.1:5173  (Ctrl+C to stop)"

if (-not $Run -and (Test-Interactive)) {
    $answer = Read-Host "Start the app now? [Y/n]"
    $Run = ($answer -eq "" -or $answer -match "^[Yy]")
}
if ($Run) {
    Write-Step "Starting API :8000 and UI :5173"
    Invoke-Fg (@("dev") + $fgMode)
}
