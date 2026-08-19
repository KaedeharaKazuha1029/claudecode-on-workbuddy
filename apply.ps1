# apply.ps1 - Switch Claude Code to WorkBuddy quota backend (codebuddy2api)
# Usage (PowerShell):
#   .\apply.ps1                  # default model deepseek-v4-flash (v4flash)
#   .\apply.ps1 -Model glm-5.2   # specify another model
# Safe: timestamp-backup current settings.json first, then write WorkBuddy profile. Idempotent.
# Compatible with Windows PowerShell 5.1 (no -AsHashtable).

param(
    [string]$Model = 'deepseek-v4-flash'
)

$ErrorActionPreference = 'Stop'

$settingsPath = Join-Path $env:USERPROFILE '.claude\settings.json'
$projectRoot  = Split-Path -Parent $MyInvocation.MyCommand.Definition
$backupDir    = Join-Path $projectRoot 'backups'

# 1) Backup current file (timestamped, never overwrites existing backups)
if (-not (Test-Path $backupDir)) { New-Item -ItemType Directory -Path $backupDir | Out-Null }
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$bak = Join-Path $backupDir ("settings.json.pre-apply-" + $timestamp + ".bak")
Copy-Item -Force $settingsPath $bak
Write-Host "[1/3] Backed up original settings.json -> $bak"

# 2) Read and merge (only touch env and top-level model; keep other keys)
$json = Get-Content -Raw -Encoding UTF8 $settingsPath | ConvertFrom-Json
if (-not $json.env) { $json | Add-Member -MemberType NoteProperty -Name 'env' -Value ([PSCustomObject]@{}) }

function Set-JsonProp($obj, $name, $value) {
    $obj | Add-Member -MemberType NoteProperty -Name $name -Value $value -Force
}

# model is controlled by the -Model parameter; default deepseek-v4-flash (v4flash)
# API ROOT only - Claude Code appends the endpoint path itself (/v1/messages).
# A suffixed value double-concatenates -> FastAPI 404 -> "issue with the selected model".
Set-JsonProp $json.env 'ANTHROPIC_BASE_URL'           'http://127.0.0.1:8787'
Set-JsonProp $json.env 'ANTHROPIC_AUTH_TOKEN'         'sk-workbuddy-local'   # local converter does not verify; placeholder
Set-JsonProp $json.env 'ANTHROPIC_API_KEY'            ''
Set-JsonProp $json.env 'ANTHROPIC_MODEL'              $Model
Set-JsonProp $json.env 'ANTHROPIC_DEFAULT_OPUS_MODEL'    $Model
Set-JsonProp $json.env 'ANTHROPIC_DEFAULT_SONNET_MODEL'  $Model
Set-JsonProp $json.env 'ANTHROPIC_DEFAULT_HAIKU_MODEL'   $Model
Set-JsonProp $json 'model' $Model

# 3) Write back (UTF-8 without BOM)
$out = $json | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($settingsPath, $out, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "[2/3] Wrote WorkBuddy profile (model=$Model) to $settingsPath"
Write-Host "[3/3] Next: start codebuddy2api (listening 127.0.0.1:8787), then launch claude."
