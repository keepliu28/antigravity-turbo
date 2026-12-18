<#
.SYNOPSIS
  Antigravity Turbo — Windows 一键无损自动化安装器（幂等重跑、自动 .bak 备份、零第三方依赖编译）
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File install.ps1
  powershell -ExecutionPolicy Bypass -File install.ps1 -Lang en -Mode balanced -Slots 4 -NoRules
#>
param(
  [ValidateSet("aggressive", "balanced", "off")]
  [string]$Mode = "aggressive",
  [ValidateSet("zh", "en")]
  [string]$Lang = "zh",
  [int]$Slots = 4,
  [switch]$NoRules,
  [switch]$SkipCompile,
  [string]$HomeDir = "",
  [string]$WorkDir = ""
)

$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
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
$ScratchDir = Join-Path $GeminiDir "antigravity\scratch"
$Ts = Get-Date -Format "yyyyMMdd-HHmmss"

Write-Host "Antigravity Turbo (Windows) -> $TurboHome" -ForegroundColor Cyan

# Ensure Python 3 & Node exist (skip WindowsApps Store stub)
$PyCmd = Get-Command python, python3 -All -ErrorAction SilentlyContinue |
  Where-Object { $_.Source -and ($_.Source -notmatch '\\Microsoft\\WindowsApps\\') } |
  Select-Object -First 1
if (-not $PyCmd) {
  throw "Python 3 not found in PATH. Please install Python 3.9+ first."
}
$PythonExe = $PyCmd.Source

$NodeCmd = Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $NodeCmd) {
  Write-Warning "Node.js not found in PATH. ga-auto-router & conv-cli require Node.js 18+."
}

# Create directories
$Dirs = @(
  (Join-Path $TurboHome "core"),
  (Join-Path $TurboHome "plugin\ga-auto-router"),
  (Join-Path $TurboHome "tools\conv-cli"),
  (Join-Path $TurboHome "prompts"),
  (Join-Path $TurboHome "skills\gemini-app"),
  (Join-Path $TurboHome "templates\ga-brain"),
  $BinDir,
  (Join-Path $ConfigDir "plugins"),
  $PluginDir,
  $SkillDir,
  $ScratchDir
)
foreach ($d in $Dirs) {
  New-Item -ItemType Directory -Force -Path $d | Out-Null
}

# 1. Copy core engine, scripts, tools, templates, prompts, skills
Copy-Item -Force (Join-Path $ScriptDir "VERSION") (Join-Path $TurboHome "VERSION")
Copy-Item -Force (Join-Path $ScriptDir "core\gemini-app-run") (Join-Path $TurboHome "core\gemini-app-run")
Copy-Item -Force (Join-Path $ScriptDir "core\uia_helper.cs") (Join-Path $TurboHome "core\uia_helper.cs")
Copy-Item -Force (Join-Path $ScriptDir "core\platform_utils.py") (Join-Path $TurboHome "core\platform_utils.py")
Copy-Item -Force (Join-Path $ScriptDir "core\daemon_client.py") (Join-Path $TurboHome "core\daemon_client.py")
Copy-Item -Force (Join-Path $ScriptDir "core\cache_cleaner.py") (Join-Path $TurboHome "core\cache_cleaner.py")
Copy-Item -Force (Join-Path $ScriptDir "core\auto_heal.py") (Join-Path $TurboHome "core\auto_heal.py")
Copy-Item -Force (Join-Path $ScriptDir "core\run_status.py") (Join-Path $TurboHome "core\run_status.py")
Copy-Item -Force (Join-Path $ScriptDir "core\mcp_server.py") (Join-Path $TurboHome "core\mcp_server.py")
Copy-Item -Force (Join-Path $ScriptDir "ag-turbo.ps1") (Join-Path $TurboHome "ag-turbo.ps1")
Copy-Item -Force (Join-Path $ScriptDir "ag-turbo.cmd") (Join-Path $TurboHome "ag-turbo.cmd")
Copy-Item -Force (Join-Path $ScriptDir "gemini-app-run.cmd") (Join-Path $TurboHome "gemini-app-run.cmd")
Copy-Item -Force (Join-Path $ScriptDir "doctor.ps1") (Join-Path $TurboHome "doctor.ps1")
Copy-Item -Force (Join-Path $ScriptDir "uninstall.ps1") (Join-Path $TurboHome "uninstall.ps1")
Copy-Item -Force (Join-Path $ScriptDir "tools\conv-cli\conv-cli.mjs") (Join-Path $TurboHome "tools\conv-cli\conv-cli.mjs")
Copy-Item -Force (Join-Path $ScriptDir "tools\smoke_test.py") (Join-Path $TurboHome "tools\smoke_test.py")
Copy-Item -Force (Join-Path $ScriptDir "tools\update-check.mjs") (Join-Path $TurboHome "tools\update-check.mjs")
Copy-Item -Force (Join-Path $ScriptDir "prompts\*.md") (Join-Path $TurboHome "prompts\")
if (Test-Path (Join-Path $ScriptDir "templates\ga-brain")) {
  Copy-Item -Force (Join-Path $ScriptDir "templates\ga-brain\*.md") (Join-Path $TurboHome "templates\ga-brain\")
}
Copy-Item -Force (Join-Path $ScriptDir "skills\gemini-app\SKILL.md") (Join-Path $TurboHome "skills\gemini-app\SKILL.md")
Copy-Item -Force (Join-Path $ScriptDir "skills\gemini-app\SKILL.md") (Join-Path $SkillDir "SKILL.md")

# 2. Compile native Windows UIA helper with built-in .NET Framework csc.exe (zero SDK deps)
$HelperOut = Join-Path $TurboHome "core\gemini-uia-helper.exe"
if (-not $SkipCompile) {
  $WinDir = if ($env:WINDIR) { $env:WINDIR } else { "C:\Windows" }
  $Fw64 = Join-Path $WinDir "Microsoft.NET\Framework64\v4.0.30319"
  $Fw32 = Join-Path $WinDir "Microsoft.NET\Framework\v4.0.30319"
  $FwDir = if (Test-Path (Join-Path $Fw64 "csc.exe")) { $Fw64 } elseif (Test-Path (Join-Path $Fw32 "csc.exe")) { $Fw32 } else { "" }
  if ($FwDir -and (Test-Path (Join-Path $FwDir "WPF\UIAutomationClient.dll"))) {
    Write-Host "Compiling Windows native UIA helper gemini-uia-helper.exe ..." -ForegroundColor Yellow
    $Csc = Join-Path $FwDir "csc.exe"
    $Wpf = Join-Path $FwDir "WPF"
    $TmpExe = Join-Path $TurboHome "core\.gemini-uia-helper.tmp.$PID.exe"
    & $Csc /nologo /optimize+ /platform:anycpu /target:exe /utf8output `
      "/r:$Wpf\UIAutomationClient.dll" `
      "/r:$Wpf\UIAutomationTypes.dll" `
      "/r:$Wpf\WindowsBase.dll" `
      /r:System.Windows.Forms.dll `
      /r:System.Web.Extensions.dll `
      "/out:$TmpExe" `
      (Join-Path $TurboHome "core\uia_helper.cs")
    if ($LASTEXITCODE -ne 0) {
      if (Test-Path $TmpExe) { Remove-Item -Force $TmpExe -ErrorAction SilentlyContinue }
      throw "Failed to compile gemini-uia-helper.exe (exit $LASTEXITCODE)"
    }
    # Stop any resident gemini-uia-helper.exe from this install dir before replacing the binary
    try {
      $normOut = [System.IO.Path]::GetFullPath($HelperOut)
      Get-Process gemini-uia-helper -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and [System.IO.Path]::GetFullPath($_.Path).Equals($normOut, [System.StringComparison]::OrdinalIgnoreCase)
      } | Stop-Process -Force -ErrorAction SilentlyContinue
      Start-Sleep -Milliseconds 150
    } catch {}
    Move-Item -Force $TmpExe $HelperOut
    Write-Host "Compiled gemini-uia-helper.exe successfully." -ForegroundColor Green
  } else {
    Write-Warning "Built-in .NET Framework csc.exe / UIAutomationClient.dll not found; skipping helper compile."
  }
}

# 3. Create .cmd shims in BinDir (no admin symlink privileges required)
$AgTurboShim = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$TurboHome\ag-turbo.ps1`" %*`r`n"
$GaRunShim = "@echo off`r`n`"$PythonExe`" `"$TurboHome\core\gemini-app-run`" %*`r`n"
[System.IO.File]::WriteAllText((Join-Path $BinDir "ag-turbo.cmd"), $AgTurboShim, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $BinDir "gemini-app-run.cmd"), $GaRunShim, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $BinDir "geminidock.cmd"), $GaRunShim, [System.Text.UTF8Encoding]::new($false))

# 4. Install ga-auto-router PreInvocation plugin (Windows cmd /c hook.cmd entry + VERSION + update-check.mjs)
Copy-Item -Force (Join-Path $ScriptDir "plugin\ga-auto-router\plugin.json") (Join-Path $PluginDir "plugin.json")
Copy-Item -Force (Join-Path $ScriptDir "plugin\ga-auto-router\hook.cmd") (Join-Path $PluginDir "hook.cmd")
Copy-Item -Force (Join-Path $ScriptDir "plugin\ga-auto-router\hook.mjs") (Join-Path $PluginDir "hook.mjs")
Copy-Item -Force (Join-Path $ScriptDir "VERSION") (Join-Path $PluginDir "VERSION")
Copy-Item -Force (Join-Path $ScriptDir "tools\update-check.mjs") (Join-Path $PluginDir "update-check.mjs")

# Save install metadata for `ag-turbo update`
$VerText = (Get-Content (Join-Path $TurboHome "VERSION") -Raw -Encoding UTF8).Trim()
$RepoDirMeta = if (Test-Path (Join-Path $ScriptDir ".git")) { $ScriptDir } else { "" }
$MetaObj = @{
  version = $VerText
  repoDir = $RepoDirMeta
  installedAt = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss")
} | ConvertTo-Json -Depth 3
[System.IO.File]::WriteAllText((Join-Path $TurboHome "install-meta.json"), $MetaObj + "`n", [System.Text.UTF8Encoding]::new($false))
$WinHooksJson = @'
{
  "ga-auto-router": {
    "enabled": true,
    "PreInvocation": [
      {
        "type": "command",
        "command": "cmd /c hook.cmd PreInvocation",
        "timeout": 8
      }
    ],
    "Stop": [
      {
        "type": "command",
        "command": "cmd /c hook.cmd Stop",
        "timeout": 8
      }
    ]
  }
}
'@
[System.IO.File]::WriteAllText((Join-Path $PluginDir "hooks.json"), $WinHooksJson + "`n", [System.Text.UTF8Encoding]::new($false))

# 5. Initialize configs & lossless merge mcp_config.json / config.json / GEMINI.md via Python (exact parity with install.sh)
$PyInstallScript = @'
import datetime, json, os, re, shutil, sys
from pathlib import Path

scratch = Path(sys.argv[1])
mcp_path = Path(sys.argv[2])
cfg_path = Path(sys.argv[3])
gemini_md = Path(sys.argv[4])
mcp_server = sys.argv[5]
python_exe = sys.argv[6]
bin_dir = sys.argv[7]
slots = sys.argv[8]
router_mode = sys.argv[9]
sidebar_lang = sys.argv[10]
install_rules = sys.argv[11] == "1"
rules_src = Path(sys.argv[12])
ts = sys.argv[13]

now = datetime.datetime.now().isoformat(timespec="seconds")

rcfg = scratch / "ga-router-config.json"
if not rcfg.exists():
    rcfg.write_text(json.dumps({"mode": router_mode, "highContextTokens": 60000, "updatedAt": now}, indent=2) + "\n", encoding="utf-8")

ccfg = scratch / "conv-cli-config.json"
if not ccfg.exists():
    ccfg.write_text(json.dumps({"lang": sidebar_lang, "updatedAt": now}, indent=2) + "\n", encoding="utf-8")

# mcp_config.json
mcp_data = {"mcpServers": {}}
if mcp_path.is_file():
    shutil.copy2(mcp_path, mcp_path.with_name(f"mcp_config.json.bak.{ts}"))
    try:
        raw = mcp_path.read_text(encoding="utf-8").strip()
        if raw:
            mcp_data = json.loads(raw)
    except Exception:
        mcp_data = {"mcpServers": {}}
mcp_data.setdefault("mcpServers", {})
py_dir = str(Path(python_exe).resolve().parent)
env_path = os.pathsep.join([bin_dir, py_dir, os.environ.get("PATH", "")])
mcp_data["mcpServers"]["gemini-app"] = {
    "command": python_exe,
    "args": [mcp_server],
    "env": {
        "PATH": env_path,
        "GEMINI_APP_RUN_MAX_IDLE_PER_MOUNT": str(slots),
        "PYTHONIOENCODING": "utf-8",
        "PYTHONUTF8": "1",
    },
}
mcp_path.parent.mkdir(parents=True, exist_ok=True)
mcp_path.write_text(json.dumps(mcp_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

# config.json
cfg_data = {}
if cfg_path.is_file():
    shutil.copy2(cfg_path, cfg_path.with_name(f"config.json.bak.{ts}"))
    try:
        raw = cfg_path.read_text(encoding="utf-8").strip()
        if raw:
            cfg_data = json.loads(raw)
    except Exception:
        cfg_data = {}
cfg_data.setdefault("plugins", {})
cfg_data["plugins"]["ga-auto-router"] = {"enabled": True}
cfg_path.parent.mkdir(parents=True, exist_ok=True)
cfg_path.write_text(json.dumps(cfg_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

# GEMINI.md marker block
if install_rules and rules_src.is_file():
    BEGIN = "<!-- BEGIN ANTIGRAVITY-TURBO -->"
    END = "<!-- END ANTIGRAVITY-TURBO -->"
    block = f"{BEGIN}\n{rules_src.read_text(encoding='utf-8').strip()}\n{END}\n"
    existing = ""
    if gemini_md.is_file():
        shutil.copy2(gemini_md, gemini_md.with_name(f"GEMINI.md.bak.{ts}"))
        existing = gemini_md.read_text(encoding="utf-8")
    pattern = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END) + r"\n?", re.DOTALL)
    if pattern.search(existing):
        updated = pattern.sub(block, existing, count=1)
    else:
        sep = "\n\n" if existing.strip() else ""
        updated = existing.rstrip() + sep + block
    gemini_md.parent.mkdir(parents=True, exist_ok=True)
    gemini_md.write_text(updated, encoding="utf-8")
'@

$RulesSrc = if ($Lang -eq "en" -and (Test-Path (Join-Path $TurboHome "prompts\antigravity-boost-rules.en.md"))) {
  Join-Path $TurboHome "prompts\antigravity-boost-rules.en.md"
} else {
  Join-Path $TurboHome "prompts\antigravity-boost-rules.md"
}
$InstallRulesFlag = if ($NoRules) { "0" } else { "1" }

$TmpPy = Join-Path ([System.IO.Path]::GetTempPath()) "ag-turbo-install-$PID.py"
[System.IO.File]::WriteAllText($TmpPy, $PyInstallScript, [System.Text.UTF8Encoding]::new($false))
try {
  & $PythonExe $TmpPy `
    $ScratchDir `
    (Join-Path $ConfigDir "mcp_config.json") `
    (Join-Path $ConfigDir "config.json") `
    (Join-Path $GeminiDir "GEMINI.md") `
    (Join-Path $TurboHome "core\mcp_server.py") `
    $PythonExe `
    $BinDir `
    "$Slots" `
    $Mode `
    $Lang `
    $InstallRulesFlag `
    $RulesSrc `
    $Ts
  if ($LASTEXITCODE -ne 0) { throw "Python config merge failed (exit $LASTEXITCODE)" }
} finally {
  Remove-Item -Force $TmpPy -ErrorAction SilentlyContinue
}
Write-Host "Updated mcp_config.json, config.json, and GEMINI.md safely (with .bak backups)." -ForegroundColor Green

# 6. Register optional WorkDir as UIA bridge root
if (-not [string]::IsNullOrWhiteSpace($WorkDir) -and (Test-Path $WorkDir) -and (Test-Path $HelperOut)) {
  & $HelperOut connect-folder --dir $WorkDir | Out-Null
}

# 7. Idempotently add BinDir to User PATH (skip in sandbox test mode)
if (-not $IsSandbox) {
  $UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
  $Parts = @()
  if ($UserPath) { $Parts = $UserPath.Split(";") | Where-Object { $_ -ne "" } }
  $HasBin = $Parts | Where-Object { $_.TrimEnd("\").ToLowerInvariant() -eq $BinDir.TrimEnd("\").ToLowerInvariant() }
  if (-not $HasBin) {
    $NewPath = ($Parts + $BinDir) -join ";"
    [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
    Write-Host "Added $BinDir to User PATH (effective in new terminals)." -ForegroundColor Cyan
  }
  if (-not (($env:Path.Split(";") | Where-Object { $_.TrimEnd("\").ToLowerInvariant() -eq $BinDir.TrimEnd("\").ToLowerInvariant() }))) {
    $env:Path = "$BinDir;$env:Path"
  }
}

Write-Host ""
Write-Host "Antigravity Turbo Windows installation complete!" -ForegroundColor Green
Write-Host "Tip: If your workspace is on a non-system drive (e.g. D:\ or E:\), Gemini Desktop may show 'Backup can''t be completed'." -ForegroundColor Yellow
Write-Host "     Open Gemini Settings -> Files and folders and turn off alerts for failed backups (safe to keep on-demand backup ON)." -ForegroundColor Yellow
if (-not $IsSandbox) {
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $TurboHome "doctor.ps1")
  Write-Host ""
  & $PythonExe (Join-Path $TurboHome "tools\smoke_test.py")
}
