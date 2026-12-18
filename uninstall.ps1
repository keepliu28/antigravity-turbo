<#
.SYNOPSIS
  Antigravity Turbo — Windows 一键无痕卸载器（仅移除标记块、插件与专属 MCP，完整保留用户其他配置）
#>
param(
  [string]$HomeDir = ""
)

$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"

$IsSandbox = -not [string]::IsNullOrWhiteSpace($HomeDir)
$TargetHome = if ($IsSandbox) { $HomeDir } else { $env:USERPROFILE }
if ($IsSandbox) {
  $TurboHome = Join-Path $TargetHome ".local\share\antigravity-turbo"
  $BinDir = Join-Path $TargetHome ".local\bin"
} else {
  $LocalApp = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $TargetHome "AppData\Local" }
  $TurboHome = Join-Path $LocalApp "antigravity-turbo"
  $BinDir = Join-Path $TurboHome "bin"
}

$GeminiDir = Join-Path $TargetHome ".gemini"
$ConfigDir = Join-Path $GeminiDir "config"
$PluginDir = Join-Path $ConfigDir "plugins\ga-auto-router"
$SkillDir = Join-Path $TargetHome ".agents\skills\gemini-app"

$PyCmd = Get-Command python, python3 -All -ErrorAction SilentlyContinue |
  Where-Object { $_.Source -and ($_.Source -notmatch '\\Microsoft\\WindowsApps\\') } |
  Select-Object -First 1
if (-not $PyCmd) { throw "Python 3 not found in PATH." }

$PyUninstall = @'
import json, re, sys
from pathlib import Path

gemini_md = Path(sys.argv[1])
cfg_path = Path(sys.argv[2])
mcp_path = Path(sys.argv[3])
turbo_home = sys.argv[4].lower()

# 1. Strip marker block from GEMINI.md
if gemini_md.is_file():
    text = gemini_md.read_text(encoding="utf-8")
    pattern = re.compile(r"\n?<!-- BEGIN ANTIGRAVITY-TURBO -->.*?<!-- END ANTIGRAVITY-TURBO -->\n?", re.DOTALL)
    cleaned = pattern.sub("\n", text).strip()
    gemini_md.write_text((cleaned + "\n") if cleaned else "", encoding="utf-8")

# 2. Remove ga-auto-router from config.json
if cfg_path.is_file():
    try:
        data = json.loads(cfg_path.read_text(encoding="utf-8"))
        if isinstance(data.get("plugins"), dict):
            data["plugins"].pop("ga-auto-router", None)
        cfg_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    except Exception:
        pass

# 3. Remove gemini-app from mcp_config.json only if pointing to antigravity-turbo
if mcp_path.is_file():
    try:
        data = json.loads(mcp_path.read_text(encoding="utf-8"))
        servers = data.get("mcpServers")
        if isinstance(servers, dict) and "gemini-app" in servers:
            args = servers["gemini-app"].get("args") or []
            if any(turbo_home in str(a).lower() or "antigravity-turbo" in str(a).lower() for a in args):
                servers.pop("gemini-app", None)
                mcp_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    except Exception:
        pass
'@

$TmpPy = Join-Path ([System.IO.Path]::GetTempPath()) "ag-turbo-uninstall-$PID.py"
[System.IO.File]::WriteAllText($TmpPy, $PyUninstall, [System.Text.UTF8Encoding]::new($false))
try {
  & $PyCmd.Source $TmpPy `
    (Join-Path $GeminiDir "GEMINI.md") `
    (Join-Path $ConfigDir "config.json") `
    (Join-Path $ConfigDir "mcp_config.json") `
    $TurboHome
} finally {
  Remove-Item -Force $TmpPy -ErrorAction SilentlyContinue
}

# Stop any resident gemini-uia-helper.exe running from this install dir before removing files
try {
  $normTurbo = [System.IO.Path]::GetFullPath($TurboHome).TrimEnd('\')
  Get-Process gemini-uia-helper -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and [System.IO.Path]::GetFullPath($_.Path).StartsWith($normTurbo, [System.StringComparison]::OrdinalIgnoreCase)
  } | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 150
} catch {}

# Remove shims & directories
foreach ($shim in @("ag-turbo.cmd", "gemini-app-run.cmd", "geminidock.cmd")) {
  $p = Join-Path $BinDir $shim
  if (Test-Path $p) { Remove-Item -Force $p -ErrorAction SilentlyContinue }
}
if (Test-Path $PluginDir) { Remove-Item -Recurse -Force $PluginDir -ErrorAction SilentlyContinue }
if (Test-Path $SkillDir) { Remove-Item -Recurse -Force $SkillDir -ErrorAction SilentlyContinue }
if (Test-Path $TurboHome) { Remove-Item -Recurse -Force $TurboHome -ErrorAction SilentlyContinue }

# Clean User PATH if non-sandbox
if (-not $IsSandbox) {
  $UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
  if ($UserPath) {
    $Filtered = $UserPath.Split(";") | Where-Object {
      $_ -ne "" -and $_.TrimEnd("\").ToLowerInvariant() -ne $BinDir.TrimEnd("\").ToLowerInvariant()
    }
    [Environment]::SetEnvironmentVariable("Path", ($Filtered -join ";"), "User")
  }
}

Write-Host "Antigravity Turbo has been cleanly uninstalled (your custom rules and other MCP servers were preserved)." -ForegroundColor Green
