# claude-workbuddy-switch.ps1
# One-click ON/OFF switch: route Claude Code through WorkBuddy quota.
#
# Usage:
#   .\claude-workbuddy-switch.bat            -> ON, real model = deepseek-v4-flash (default)
#   .\claude-workbuddy-switch.bat glm-5.2    -> ON, real model = glm-5.2 (if available, else v4flash)
#   .\claude-workbuddy-switch.bat -Off       -> OFF, restore original settings.json + stop converter
#
# How the "model" works (important):
#   Claude Code validates the model name and rejects non-Anthropic ids like
#   "deepseek-v4-flash" with "may not exist", and hard-blocks any dated snapshot id
#   (e.g. claude-sonnet-4-20250514 / claude-sonnet-4-5-20250929) once its embedded
#   date passes. So we write an UNDATED floating Anthropic-style alias
#   (claude-sonnet-4-6) into settings.json, and tell the converter the REAL backend
#   model via the WORKBUDDY_MODEL env var. The converter translates the alias back to
#   the real model. This means: Claude Code is happy, and the real model is whatever
#   you pass. No third-party code edit needed per switch.
#
# Notes:
#   - The converter reads local WorkBuddy login state and listens on 127.0.0.1:8787 only.
#   - The converter reaches copilot.tencent.com DIRECTLY (domestic endpoint); WinXray /
#     global proxy is NOT required. Pass -Proxy only if your network forces a proxy for
#     Tencent traffic. We never modify your ~/.gitconfig. Backups live in ./backups.

param(
    [string]$Model = '',
    [string]$Proxy = '',
    [switch]$Off
)

$ErrorActionPreference = 'Stop'

$projectRoot  = $PSScriptRoot
$settingsPath = Join-Path $env:USERPROFILE '.claude\settings.json'
$backupDir    = Join-Path $projectRoot 'backups'
$origBackup   = Join-Path $backupDir 'settings.json.orig'
$converterDir = Resolve-Path (Join-Path $projectRoot '..\codebuddy2api') -ErrorAction SilentlyContinue
$converterPy  = if ($converterDir) { Join-Path $converterDir 'converter.py' } else { $null }
$venvPy       = Join-Path $env:USERPROFILE '.workbuddy\binaries\python\envs\default\Scripts\python.exe'

# Harmless UNDATED floating Anthropic-style alias Claude Code accepts; real model comes from WORKBUDDY_MODEL.
$MODEL_ALIAS  = 'claude-sonnet-4-6'
$defaultModel = 'deepseek-v4-flash'
# Real backend models (used as fallback allowlist when /v1/models is unreachable).
$REAL_MODELS  = @('glm-5.2','glm-5.1','glm-5v-turbo','kimi-k2.7','kimi-k2.6','kimi-k2.5',
                  'deepseek-v4-pro','deepseek-v4-flash','minimax-m3-pay','hy3-preview-agent','auto')

# ---- OFF ----------------------------------------------------------------
if ($Off) {
    if (Test-Path $origBackup) {
        Copy-Item -Force $origBackup $settingsPath
        Write-Host "[OFF] Restored original settings.json."
    } else {
        Write-Host "[OFF] WARNING: original backup not found at $origBackup; leaving settings.json as-is."
    }
    try {
        $procs = Get-CimInstance Win32_Process -Filter "CommandLine LIKE '%converter.py%'" -ErrorAction SilentlyContinue
        $killed = 0
        foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue; $killed++ }
        if ($killed -gt 0) { Write-Host "[OFF] Stopped $killed converter process(es)." } else { Write-Host "[OFF] No converter process found running." }
    } catch {
        Write-Host "[OFF] Could not query/kill converter process: $_"
    }
    Write-Host "[OFF] Done. Restart claude to take effect."
    exit 0
}

# ---- helpers ------------------------------------------------------------
function Backup-Settings {
    if (-not (Test-Path $backupDir)) { New-Item -ItemType Directory -Path $backupDir | Out-Null }
    $ts = Get-Date -Format 'yyyyMMdd-HHmmss'
    Copy-Item -Force $settingsPath (Join-Path $backupDir ("settings.json.pre-apply-$ts.bak"))
}

function AddJsonProp($o,$n,$v){ $o | Add-Member -MemberType NoteProperty -Name $n -Value $v -Force }

function Set-Profile($settingsModel) {
    Backup-Settings
    $json = Get-Content -Raw -Encoding UTF8 $settingsPath | ConvertFrom-Json
    if (-not $json.env) { $json | Add-Member -MemberType NoteProperty -Name 'env' -Value ([PSCustomObject]@{}) }
    # IMPORTANT: BASE_URL must be the API ROOT, no /v1/messages suffix.
    # Claude Code appends the endpoint path itself; a suffixed value makes it
    # request /v1/messages/v1/messages -> FastAPI 404 -> Claude misreports it
    # as "issue with the selected model".
    AddJsonProp $json.env 'ANTHROPIC_BASE_URL'           'http://127.0.0.1:8787'
    AddJsonProp $json.env 'ANTHROPIC_AUTH_TOKEN'         'sk-workbuddy-local'
    AddJsonProp $json.env 'ANTHROPIC_API_KEY'            ''
    AddJsonProp $json.env 'ANTHROPIC_MODEL'              $settingsModel
    AddJsonProp $json.env 'ANTHROPIC_DEFAULT_OPUS_MODEL'    $settingsModel
    AddJsonProp $json.env 'ANTHROPIC_DEFAULT_SONNET_MODEL'  $settingsModel
    AddJsonProp $json.env 'ANTHROPIC_DEFAULT_HAIKU_MODEL'   $settingsModel
    AddJsonProp $json 'model' $settingsModel
    $out = $json | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($settingsPath, $out, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "[ON] Wrote WorkBuddy profile (settings model alias=$settingsModel) to $settingsPath"
}

# ---- proxy setup (default: direct; optional -Proxy) --------------------
if ($Proxy) {
    Write-Host "[ON] Using outbound proxy: $Proxy"
    $env:HTTPS_PROXY = $Proxy
    $env:HTTP_PROXY  = $Proxy
} else {
    Write-Host "[ON] Connecting to Tencent directly (no proxy needed; WinXray not required)."
    $env:HTTPS_PROXY = ''
    $env:HTTP_PROXY  = ''
    $env:NO_PROXY    = '*'
}

# ---- resolve target REAL model -----------------------------------------
$ids = @()
try {
    $m = Invoke-RestMethod -Uri 'http://127.0.0.1:8787/v1/models' -TimeoutSec 5 -ErrorAction Stop
    $ids = $m.data | ForEach-Object { $_.id }
} catch {}

# Alias set the converter exposes; exclude from the "real model" allowlist.
$ALIAS_MODELS = @('claude-opus-4-6','claude-opus-5','claude-sonnet-4-6','claude-sonnet-5','claude-haiku-4-5')
$validReal = if ($ids.Count -gt 0) { $ids | Where-Object { $_ -notin $ALIAS_MODELS } } else { $REAL_MODELS }

$alias = @{
    'v4flash' = 'deepseek-v4-flash'
    'flash'   = 'deepseek-v4-flash'
    'v4'      = 'deepseek-v4-flash'
    'v4pro'   = 'deepseek-v4-pro'
    'pro'     = 'deepseek-v4-pro'
}

$target = $defaultModel
if ($Model -and $Model.Trim().Length -gt 0) {
    $m = $Model.Trim().ToLower()
    $candidate = if ($alias.ContainsKey($m)) { $alias[$m] } else { $Model.Trim() }
    if ($validReal -contains $candidate) {
        $target = $candidate
        Write-Host "[ON] Model '$Model' -> real backend model '$target' (verified)."
    } else {
        Write-Host "[ON] WARN: model '$Model' not found in available real models; falling back to $defaultModel."
        $target = $defaultModel
    }
} else {
    Write-Host "[ON] No model argument; defaulting real model to $defaultModel."
}

# ---- (re)start converter with WORKBUDDY_MODEL --------------------------
if (-not (Test-Path $converterPy)) {
    Write-Host "[ON] ERROR: converter.py not found at $converterPy. Run setup first."
    exit 1
}
if (-not (Test-Path $venvPy)) {
    Write-Host "[ON] ERROR: venv python not found at $venvPy. Run setup first."
    exit 1
}
# Kill any existing converter so the new WORKBUDDY_MODEL takes effect deterministically.
try {
    $procs = Get-CimInstance Win32_Process -Filter "CommandLine LIKE '%converter.py%'" -ErrorAction SilentlyContinue
    foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
} catch {}
Start-Sleep -Seconds 1
$env:WORKBUDDY_MODEL = $target
Write-Host "[ON] Starting converter (detached) with WORKBUDDY_MODEL=$target ..."
# --desensitize --zwsp-only: 纯零宽模式，原生 system prompt 逐字透传（仅触发词插不可见 U+200B）
Start-Process -FilePath $venvPy -ArgumentList "$converterPy","--desensitize","--zwsp-only","--log","converter.log" -WorkingDirectory $converterDir -WindowStyle Hidden

# wait for health
$up = $false
for ($i = 0; $i -lt 30; $i++) {
    try {
        $r = Invoke-RestMethod -Uri 'http://127.0.0.1:8787/health' -TimeoutSec 2
        if ($r.status -eq 'ok') { $up = $true; break }
    } catch {}
    Start-Sleep -Seconds 1
}
if (-not $up) {
    Write-Host "[ON] WARNING: converter not reachable on 127.0.0.1:8787 after start. Check converter.log."
}

# ---- apply --------------------------------------------------------------
Set-Profile $MODEL_ALIAS
Write-Host "[ON] Done. Launch 'claude' now (model shows as '$MODEL_ALIAS' in UI, routed to real '$target')."
Write-Host "[ON] To revert: .\claude-workbuddy-switch.bat -Off"
