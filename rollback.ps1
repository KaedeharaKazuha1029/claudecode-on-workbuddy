# rollback.ps1 - Restore settings.json to the pre-change backup (from project backups)
# Usage (PowerShell):  .\rollback.ps1

$ErrorActionPreference = 'Stop'

$settingsPath = Join-Path $env:USERPROFILE '.claude\settings.json'
$projectRoot  = Split-Path -Parent $MyInvocation.MyCommand.Definition
$orig = Join-Path $projectRoot 'backups\settings.json.orig'

if (-not (Test-Path $orig)) {
    Write-Error "Cannot find original backup $orig. Please manually revert env to the xiaomimimo config."
    exit 1
}

# Also snapshot current state before rolling back, for traceability
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$bak = Join-Path $projectRoot ('backups\settings.json.pre-rollback-' + $timestamp + '.bak')
Copy-Item -Force $settingsPath $bak

Copy-Item -Force $orig $settingsPath
Write-Host "Restored original settings.json (xiaomimimo config) -> $settingsPath"
Write-Host "Pre-rollback state saved as $bak"
Write-Host "Done. Restart claude to take effect (you may keep or stop codebuddy2api; settings no longer points to it)."
