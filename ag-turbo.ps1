<#
.SYNOPSIS
  ag-turbo: Antigravity Turbo Windows 统一控制总入口（与 macOS ag-turbo 完全对等）
#>
param(
  [Parameter(Position = 0)]
  [string]$Command = "help",
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$RestArgs
)

$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$HomeDir = if ($env:AG_TURBO_TEST_HOME) { $env:AG_TURBO_TEST_HOME } else { $env:USERPROFILE }
$LocalApp = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $HomeDir "AppData\Local" }
$TurboHome = if ($env:AG_TURBO_HOME) { $env:AG_TURBO_HOME } else { Join-Path $LocalApp "antigravity-turbo" }

if (Test-Path (Join-Path $ScriptDir "tools\conv-cli\conv-cli.mjs")) {
  $BaseDir = $ScriptDir
} elseif (Test-Path (Join-Path $TurboHome "tools\conv-cli\conv-cli.mjs")) {
  $BaseDir = $TurboHome
} else {
  Write-Error "Cannot locate antigravity-turbo installation."
  exit 1
}

$ConvCli = Join-Path $BaseDir "tools\conv-cli\conv-cli.mjs"
$SmokePy = Join-Path $BaseDir "tools\smoke_test.py"
$UpdateCheck = Join-Path $BaseDir "tools\update-check.mjs"
$DoctorPs1 = Join-Path $BaseDir "doctor.ps1"
$GaCli = Join-Path $BaseDir "core\gemini-app-run"
$ScratchDir = Join-Path $HomeDir ".gemini\antigravity\scratch"
$RouterCfg = if ($env:GA_ROUTER_CONFIG_FILE) { $env:GA_ROUTER_CONFIG_FILE } else { Join-Path $ScratchDir "ga-router-config.json" }
$StatsFile = if ($env:GA_ROUTER_STATS_FILE) { $env:GA_ROUTER_STATS_FILE } else { Join-Path $ScratchDir "ga-router-stats.jsonl" }
$StateDir = if ($env:GEMINI_APP_RUN_STATE_DIR) { $env:GEMINI_APP_RUN_STATE_DIR } else { Join-Path $LocalApp "antigravity-turbo\state" }
$PoolFile = Join-Path $StateDir "conv_pool.json"

$PyCmd = Get-Command python, python3 -All -ErrorAction SilentlyContinue |
  Where-Object { $_.Source -and ($_.Source -notmatch '\\Microsoft\\WindowsApps\\') } |
  Select-Object -First 1
$PythonExe = if ($PyCmd) { $PyCmd.Source } else { "python" }

switch ($Command.ToLowerInvariant()) {
  "doctor" {
    $dArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $DoctorPs1)
    if ($env:AG_TURBO_TEST_HOME) { $dArgs += @("-HomeDir", $env:AG_TURBO_TEST_HOME) }
    if ($RestArgs) { $dArgs += $RestArgs }
    & powershell @dArgs
    exit $LASTEXITCODE
  }
  "smoke" {
    $sArgs = @($SmokePy, "--base-dir", $BaseDir)
    if ($env:AG_TURBO_TEST_HOME) { $sArgs += @("--home", $env:AG_TURBO_TEST_HOME) }
    if ($RestArgs) {
      foreach ($a in $RestArgs) {
        if ($a -eq "-Live") { $sArgs += "--live" }
        elseif ($a -eq "-Fix") { $sArgs += "--fix" }
        elseif ($a -eq "-Json") { $sArgs += "--json" }
        elseif ($a -eq "-Dir") { $sArgs += "--dir" }
        else { $sArgs += $a }
      }
    }
    & $PythonExe @sArgs
    exit $LASTEXITCODE
  }
  { $_ -in @("version", "check-update") } {
    $verFile = Join-Path $BaseDir "VERSION"
    $ver = if (Test-Path $verFile) { (Get-Content $verFile -Raw -Encoding UTF8).Trim() } else { "unknown" }
    if ($Command.ToLowerInvariant() -eq "version" -and (-not $RestArgs -or $RestArgs.Count -eq 0)) {
      Write-Host "Antigravity Turbo v$ver"
    }
    $uArgs = @($UpdateCheck, "--local-dir", $BaseDir)
    if ($RestArgs) { $uArgs += $RestArgs }
    & node @uArgs
    exit $LASTEXITCODE
  }
  "update" {
    $runLive = $false
    $runSmoke = $true
    $targetDir = ""
    for ($i = 0; $i -lt $RestArgs.Count; $i++) {
      $a = $RestArgs[$i]
      if ($a -eq "--live" -or $a -eq "-Live") { $runLive = $true }
      elseif ($a -eq "--no-smoke" -or $a -eq "-NoSmoke") { $runSmoke = $false }
      elseif (($a -eq "--dir" -or $a -eq "-Dir") -and $i + 1 -lt $RestArgs.Count) {
        $targetDir = $RestArgs[$i + 1]; $i++
      }
    }
    $metaFile = Join-Path $BaseDir "install-meta.json"
    $repoDir = Join-Path $LocalApp "antigravity-turbo-src"
    if (Test-Path $metaFile) {
      try {
        $meta = Get-Content $metaFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($meta.repoDir -and (Test-Path (Join-Path $meta.repoDir ".git"))) {
          $repoDir = $meta.repoDir
        }
      } catch {}
    }
    Write-Host "Updating Antigravity Turbo (repo: $repoDir) ..." -ForegroundColor Cyan
    if (Test-Path (Join-Path $repoDir ".git")) {
      & git -C $repoDir pull --ff-only
      if ($LASTEXITCODE -ne 0) {
        Write-Error "git pull --ff-only failed (local changes?). Inspect `git -C `"$repoDir`" status` or ask Antigravity to resolve."
        exit 1
      }
    } else {
      & git clone https://github.com/keepliu28/antigravity-turbo.git $repoDir
      if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $curLang = "zh"
    $convCfg = Join-Path $ScratchDir "conv-cli-config.json"
    if (Test-Path $convCfg) {
      try {
        $cObj = Get-Content $convCfg -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cObj.lang -in @("zh", "en")) { $curLang = $cObj.lang }
      } catch {}
    }
    $curMode = "aggressive"
    if (Test-Path $RouterCfg) {
      try {
        $rObj = Get-Content $RouterCfg -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($rObj.mode -in @("aggressive", "balanced", "off")) { $curMode = $rObj.mode }
      } catch {}
    }
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoDir "install.ps1") -Lang $curLang -Mode $curMode
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($runSmoke) {
      Write-Host ""
      Write-Host "Running post-update smoke test & self-healing check ..." -ForegroundColor Cyan
      $sArgs = @((Join-Path $TurboHome "tools\smoke_test.py"), "--base-dir", $TurboHome, "--fix")
      if ($runLive) { $sArgs += "--live" }
      if ($targetDir) { $sArgs += @("--dir", $targetDir) }
      & $PythonExe @sArgs
      if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    Write-Host ""
    Write-Host "Update complete! Restart Antigravity completely so new MCP tools & hooks take effect." -ForegroundColor Green
    exit 0
  }
  { $_ -in @("lang", "list", "set", "stage", "append", "add", "status", "dump") } {
    if ($env:AG_TURBO_TEST_HOME) {
      $env:AG_TURBO_CONV_CONFIG = Join-Path $ScratchDir "conv-cli-config.json"
    }
    & node $ConvCli $Command @RestArgs
    exit $LASTEXITCODE
  }
  "mode" {
    $nextMode = if ($RestArgs -and $RestArgs.Count -gt 0) { $RestArgs[0] } else { "" }
    $pyCode = @'
import datetime, json, sys
from pathlib import Path
cfg_path = Path(sys.argv[1])
next_mode = sys.argv[2].strip().lower()
valid = ("aggressive", "balanced", "off")
data = {}
if cfg_path.is_file():
    try:
        data = json.loads(cfg_path.read_text(encoding="utf-8"))
    except Exception:
        data = {}
if not next_mode:
    cur = data.get("mode", "aggressive")
    print(f"当前双核自动分流模式 / Current GA auto-router mode: {cur}")
    print("可选 / Options: aggressive (激进省反重力额度) | balanced (均衡) | off (关闭自动分流)")
    sys.exit(0)
if next_mode not in valid:
    print(f"无效模式 '{next_mode}'，仅支持：aggressive | balanced | off", file=sys.stderr)
    sys.exit(2)
cfg_path.parent.mkdir(parents=True, exist_ok=True)
data["mode"] = next_mode
data["updatedAt"] = datetime.datetime.now().isoformat(timespec="seconds")
cfg_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
labels = {
    "aggressive": "激进省反重力额度（能丢 GA 就尽量自动丢）",
    "balanced": "均衡模式（仅明确重活自动丢 GA）",
    "off": "已暂停自动分流（仍可口语显式指定丢后台）",
}
print(f"已切换双核分流模式：{next_mode} — {labels[next_mode]}（即刻生效，无需重启）")
'@
    $pyCode | & $PythonExe - $RouterCfg $nextMode
    exit $LASTEXITCODE
  }
  "stats" {
    $days = "7"
    for ($i = 0; $i -lt $RestArgs.Count; $i++) {
      if ($RestArgs[$i] -eq "--days" -and $i + 1 -lt $RestArgs.Count) {
        $days = $RestArgs[$i + 1]; $i++
      } elseif ($RestArgs[$i] -match '^\d+(\.\d+)?$') {
        $days = $RestArgs[$i]
      }
    }
    $pyStats = @'
import json, sys, time
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[5]) / "core"))
from auto_heal import summarize_watchdog_telemetry
from platform_utils import pid_alive

stats_file = Path(sys.argv[1])
pool_file = Path(sys.argv[2])
cfg_file = Path(sys.argv[3])
days = float(sys.argv[4] or 7)
cutoff = (time.time() - days * 86400.0) if days > 0 else 0.0

rows = []
if stats_file.is_file():
    for ln in stats_file.read_text(encoding="utf-8", errors="replace").splitlines():
        ln = ln.strip()
        if not ln: continue
        try:
            item = json.loads(ln)
            if float(item.get("ts") or 0) >= cutoff:
                rows.append(item)
        except Exception:
            pass

total = len(rows)
ok_rows = [r for r in rows if r.get("ok")]
async_cnt = sum(1 for r in rows if r.get("mode") == "async")
heavy_cnt = sum(1 for r in rows if r.get("heavy"))
dur_sec = sum(float(r.get("duration_sec") or 0) for r in rows)
saved = sum(int(r.get("saved_tokens_est") or 0) for r in ok_rows)
rate = (len(ok_rows) / total * 100.0) if total else 0.0

mode = "aggressive"
if cfg_file.is_file():
    try:
        mode = json.loads(cfg_file.read_text(encoding="utf-8")).get("mode", mode)
    except Exception:
        pass

idle = busy = 0
mounts = []
if pool_file.is_file():
    try:
        p = json.loads(pool_file.read_text(encoding="utf-8"))
        mset = set()
        for e in (p.get("conversations") or {}).values():
            if not isinstance(e, dict): continue
            if e.get("mount_dir"): mset.add(e["mount_dir"])
            pid = int(e.get("busy_pid") or 0)
            if e.get("status") == "busy" and pid_alive(pid):
                busy += 1
            else:
                idle += 1
        mounts = sorted(mset)
    except Exception:
        pass

wd = summarize_watchdog_telemetry(days=days)
cg = wd.get("cache_guard") or {}

win = f"近 {int(days)} 天" if days > 0 else "全部历史"
print("+----------------------------------------------------------+")
print(f"|  Antigravity Turbo · 双核算力战报 ({win})")
print("+----------------------------------------------------------+")
print(f"|  分流模式     : {mode}")
print(f"|  GA 并发槽位  : 空闲 {idle} / 运行 {busy} / 总计 {idle + busy}")
print(f"|  GA 累计接单  : {total} 单（成功 {len(ok_rows)} / 成功率 {rate:.1f}%）")
print(f"|  Watchdog闭环 : 触发 {wd['triggers_total']} / 命中 {wd['triggers_dispatched']} / 漏跑 {wd['triggers_missed']}（命中率 {wd['dispatch_hit_rate_pct']:.1f}%）")
print(f"|  自愈与清缓存 : 自愈 {wd['auto_heal_effective']}/{wd['auto_heal_runs']} 次 | 释放纯缓存 {cg.get('files_freed', 0):,} 文件 (~{cg.get('mb_freed', 0)} MB)")
print(f"|  异步 / 重挡  : 异步并发 {async_cnt} 单 | [重]思考档 {heavy_cnt} 单")
print(f"|  后台总算力   : {dur_sec:.1f} 秒（{dur_sec/60.0:.1f} 分钟）")
print(f"|  估算省流额度 : ~{saved:,} Tokens（从反重力主会话卸载）")
if mounts:
    print(f"|  已挂父目录   : {', '.join(mounts)}")
print("+----------------------------------------------------------+")
'@
    $pyStats | & $PythonExe - $StatsFile $PoolFile $RouterCfg $days $BaseDir
    exit $LASTEXITCODE
  }
  "clean" {
    & $PythonExe $GaCli clean-junk --repair-titles @RestArgs
    exit $LASTEXITCODE
  }
  "clean-junk" {
    & $PythonExe $GaCli clean-junk --repair-titles @RestArgs
    exit $LASTEXITCODE
  }
  "clean-cache" {
    $normArgs = @()
    foreach ($a in $RestArgs) {
      if ($a -match '^-(DryRun|Force|Json|Dir)$') {
        $map = @{ "-DryRun"="--dry-run"; "-Force"="--force"; "-Json"="--json"; "-Dir"="--dir" }
        $normArgs += $map[$a]
      } else {
        $normArgs += $a
      }
    }
    & $PythonExe (Join-Path $BaseDir "core\cache_cleaner.py") @normArgs
    exit $LASTEXITCODE
  }
  "heal" {
    $normArgs = @()
    foreach ($a in $RestArgs) {
      if ($a -match '^-(ForceCache|Unpause|Summary|Json|Dir)$') {
        $map = @{ "-ForceCache"="--force-cache"; "-Unpause"="--unpause"; "-Summary"="--summary"; "-Json"="--json"; "-Dir"="--dir" }
        $normArgs += $map[$a]
      } else {
        $normArgs += $a
      }
    }
    & $PythonExe (Join-Path $BaseDir "core\auto_heal.py") @normArgs
    exit $LASTEXITCODE
  }
  "connect" {
    $targetDir = if ($RestArgs -and $RestArgs.Count -gt 0) { $RestArgs[0] } else { (Get-Location).Path }
    & $PythonExe $GaCli connect-folder --dir $targetDir
    exit $LASTEXITCODE
  }
  "pool" {
    $count = ""
    $targetDir = ""
    for ($i = 0; $i -lt $RestArgs.Count; $i++) {
      if ($RestArgs[$i] -eq "--dir" -and $i + 1 -lt $RestArgs.Count) {
        $targetDir = $RestArgs[$i + 1]; $i++
      } elseif (-not $count) {
        $count = $RestArgs[$i]
      }
    }
    if (-not $count) {
      & $PythonExe $GaCli pool-status
      exit $LASTEXITCODE
    }
    if (-not $targetDir) {
      $probe = & $PythonExe $GaCli resolve-mount --dir $HomeDir --json 2>$null
      try {
        $parsed = $probe | ConvertFrom-Json
        if ($parsed.connected_folders -and $parsed.connected_folders.Count -gt 0) {
          $targetDir = $parsed.connected_folders[0]
        } else {
          $targetDir = (Get-Location).Path
        }
      } catch {
        $targetDir = (Get-Location).Path
      }
    }
    Write-Host "Preparing $count background pool slot(s) for $targetDir ..." -ForegroundColor Cyan
    $env:GEMINI_APP_RUN_MAX_IDLE_PER_MOUNT = "$count"
    & $PythonExe $GaCli prepare-pool --dir $targetDir --count $count
    & $PythonExe $GaCli pool-status
    exit $LASTEXITCODE
  }
  default {
    Write-Host @"
Antigravity Turbo (Windows) — 反重力 × Gemini Desktop App 双核涡轮增效工具

常用命令 / Commands:
  ag-turbo doctor [--json] [--open-settings]   全面体检 Windows 环境与 Gemini UIA 状态
  ag-turbo smoke [--fix] [--live] [--json]     跨平台冒烟自检与自动修复（--live 真机端到端校验）
  ag-turbo update [--live] [--no-smoke]        拉取最新版本、无损重装并自动跑冒烟测试
  ag-turbo check-update [--json]               检测 GitHub 是否有新版本
  ag-turbo stats [--days 7]                    打印双核省流战报卡片（含 Watchdog 漏跑与缓存自愈）
  ag-turbo clean-cache [--dry-run] [--dir <P>] 按最久未动自动清理纯缓存（防 GA 100,000 文件备份弹窗）
  ag-turbo heal [--force-cache] [--unpause]    一键自愈死进程槽位锁、备份超限弹窗与陈旧缓存
  ag-turbo mode [aggressive|balanced|off]      查看/切换自动分流灵敏度（秒生效）
  ag-turbo lang [zh|en]                        查看/切换左侧会话栏中英文模式
  ag-turbo list [--group] [--all]              查看左侧全部会话状态与统计
  ag-turbo set <id|self> <status> <title>      更新会话状态与标题（多阶段默认防误覆盖）
  ag-turbo stage <id|self> <status> <stage>    同窗口切新任务时追加阶段简称（A | B | C）
  ag-turbo connect [工作目录]                   登记顶层工作目录供自动分流与槽位复用
  ag-turbo pool [4] [--dir <工作目录>]          查看或预热 GA 后台并发槽位池
"@
  }
}
