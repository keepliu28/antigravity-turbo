<#
.SYNOPSIS
  Antigravity Turbo — Windows 环境与 Gemini Desktop App 机械体检器
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File doctor.ps1
  powershell -ExecutionPolicy Bypass -File doctor.ps1 --json
  powershell -ExecutionPolicy Bypass -File doctor.ps1 --open-settings
#>
param(
  [Alias("json")]
  [switch]$JsonMode,
  [Alias("open-settings")]
  [switch]$OpenSettings,
  [string]$HomeDir = "",
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$ExtraArgs
)

$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"

foreach ($a in $ExtraArgs) {
  if ($a -eq "--json") { $JsonMode = $true }
  if ($a -eq "--open-settings") { $OpenSettings = $true }
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$TargetHome = if ($HomeDir) { $HomeDir } else { $env:USERPROFILE }
$LocalApp = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $TargetHome "AppData\Local" }
$DefaultTurbo = if ($env:AG_TURBO_HOME) { $env:AG_TURBO_HOME } else { Join-Path $LocalApp "antigravity-turbo" }
$BaseDir = if (Test-Path (Join-Path $DefaultTurbo "core\gemini-app-run")) { $DefaultTurbo } else { $ScriptDir }

$PyCmd = Get-Command python, python3 -All -ErrorAction SilentlyContinue |
  Where-Object { $_.Source -and ($_.Source -notmatch '\\Microsoft\\WindowsApps\\') } |
  Select-Object -First 1
if (-not $PyCmd) {
  Write-Error "Python 3 not found in PATH."
  exit 1
}

if ($OpenSettings) {
  $GeminiExeCandidates = @(
    (Join-Path $LocalApp "Google\Gemini\Gemini.exe"),
    (Join-Path $LocalApp "Programs\Gemini\Gemini.exe")
  )
  $GeminiExe = $GeminiExeCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
  $RunningProc = Get-Process -Name Gemini -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $RunningProc -and $GeminiExe) {
    Start-Process $GeminiExe
    if (-not $JsonMode) { Write-Host "Started Gemini Desktop App. Press Ctrl+, inside Gemini to review Desktop Settings." -ForegroundColor Green }
  } elseif ($RunningProc) {
    Add-Type -Namespace AgDoctor -Name Win32 -MemberDefinition @"
      [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr hWnd);
      [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
"@ -ErrorAction SilentlyContinue
    [AgDoctor.Win32]::ShowWindow($RunningProc.MainWindowHandle, 9) | Out-Null
    [AgDoctor.Win32]::SetForegroundWindow($RunningProc.MainWindowHandle) | Out-Null
    if (-not $JsonMode) { Write-Host "Brought Gemini Desktop App to foreground. Press Ctrl+, to open Settings." -ForegroundColor Green }
  } else {
    Start-Process "https://gemini.google.com/app/download?entry_point=top_bar_desktop_button"
    if (-not $JsonMode) { Write-Host "Gemini Desktop App not found. Opened official download page." -ForegroundColor Yellow }
  }
}

$PyDoctor = @'
import json, os, platform, shutil, subprocess, sys
from pathlib import Path

base_dir = Path(sys.argv[1])
home_dir = Path(sys.argv[2])
json_mode = sys.argv[3] == "1"

sys.path.insert(0, str(base_dir / "core"))
from platform_utils import default_state_dir, find_windows_gemini_exe, is_gemini_app_running

win_ver = platform.version()
arch = platform.machine()
node_bin = shutil.which("node") or ""
py_ver = platform.python_version()
win_dir = Path(os.environ.get("WINDIR", r"C:\Windows"))
csc_ok = (
    (win_dir / "Microsoft.NET/Framework64/v4.0.30319/csc.exe").is_file()
    or (win_dir / "Microsoft.NET/Framework/v4.0.30319/csc.exe").is_file()
)
helper_bin = base_dir / "core" / "gemini-uia-helper.exe"
gemini_exe = find_windows_gemini_exe()
gemini_installed = gemini_exe is not None
gemini_running = is_gemini_app_running()

mcp_cfg_path = home_dir / ".gemini" / "config" / "mcp_config.json"
agy_cfg_path = home_dir / ".gemini" / "config" / "config.json"
plugin_dir = home_dir / ".gemini" / "config" / "plugins" / "ga-auto-router"
skill_path = home_dir / ".agents" / "skills" / "gemini-app" / "SKILL.md"
anti_loop_bad_skill = home_dir / ".gemini" / "config" / "skills" / "gemini-app"

mcp_ok = False
if mcp_cfg_path.is_file():
    try:
        m = json.loads(mcp_cfg_path.read_text(encoding="utf-8"))
        mcp_ok = "gemini-app" in (m.get("mcpServers") or {})
    except Exception:
        pass

plugin_enabled = False
if agy_cfg_path.is_file():
    try:
        c = json.loads(agy_cfg_path.read_text(encoding="utf-8"))
        plugin_enabled = bool((c.get("plugins") or {}).get("ga-auto-router", {}).get("enabled"))
    except Exception:
        pass

uia_ready = False
composer_ready = False
backend_mode = "uia_bridge"
connected_folders = []
native_folders = []
bridge_roots = []
check_msg = ""

if helper_bin.is_file():
    try:
        res = subprocess.run(
            [str(helper_bin), "check"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=15,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        raw = (res.stdout or "").strip()
        for ln in reversed(raw.splitlines()):
            if ln.strip().startswith("{"):
                d = json.loads(ln.strip())
                uia_ready = bool(d.get("uia_ready"))
                composer_ready = bool(d.get("composer_ready"))
                backend_mode = str(d.get("backend_mode") or "uia_bridge")
                native_folders = d.get("native_connected_folders") or []
                bridge_roots = d.get("bridge_roots") or []
                connected_folders = d.get("connected_folders") or []
                check_msg = str(d.get("message") or "")
                break
    except Exception as exc:
        check_msg = str(exc)

pool_file = default_state_dir() / "conv_pool.json"
state_dir_path = pool_file.parent
pool_slots = 0
if pool_file.is_file():
    try:
        pool_slots = len((json.loads(pool_file.read_text(encoding="utf-8")).get("conversations") or {}))
    except Exception:
        pass

watchdog_stop_hook = False
hooks_json_path = plugin_dir / "hooks.json"
if hooks_json_path.is_file():
    try:
        hj = json.loads(hooks_json_path.read_text(encoding="utf-8"))
        watchdog_stop_hook = "Stop" in (hj.get("ga-auto-router") or {})
    except Exception:
        pass

mount_files_ok = True
mount_file_counts = {}
mfc_file = state_dir_path / "mount_file_counts.json"
if mfc_file.is_file():
    try:
        for v in (json.loads(mfc_file.read_text(encoding="utf-8")) or {}).values():
            if isinstance(v, dict) and v.get("mount_dir"):
                fc = int(v.get("total_files") or 0)
                mount_file_counts[v["mount_dir"]] = fc
                if fc >= 100000:
                    mount_files_ok = False
    except Exception:
        pass

manual_steps = []
if not gemini_installed:
    manual_steps.append({
        "id": "install_gemini_app",
        "title": "安装并登录 Google 官方 Windows 版 Gemini 桌面客户端",
        "detail": "下载地址: https://gemini.google.com/app/download?entry_point=top_bar_desktop_button ，安装后登录账号并确认可见「任务」模式。",
    })
elif not gemini_running:
    manual_steps.append({
        "id": "launch_gemini_app",
        "title": "启动 Gemini 桌面客户端并保持登录态",
        "detail": "运行 ag-turbo doctor --open-settings 或手动打开 Gemini 桌面软件，按 Ctrl+, 确认「登录时打开」已开启。",
    })
elif not uia_ready:
    manual_steps.append({
        "id": "unlock_gemini_window",
        "title": "确保 Gemini 主窗口可见（未最小化到托盘且已完成登录）",
        "detail": "点击任务栏里的 Gemini 图标打开主界面，确认输入框与「任务」按钮可见。",
    })

ver_file = base_dir / "VERSION"
local_version = ver_file.read_text(encoding="utf-8").strip() if ver_file.is_file() else "unknown"
update_cache_path = home_dir / ".gemini" / "antigravity" / "scratch" / "ag-turbo-update-cache.json"
latest_version = local_version
update_available = False
if update_cache_path.is_file():
    try:
        uc = json.loads(update_cache_path.read_text(encoding="utf-8"))
        cand = str(uc.get("latestVersion") or "").strip()
        def _sv(v):
            parts = [int(x) for x in v.lstrip("vV").split(".")[:3] if x.isdigit()]
            return tuple(parts + [0] * (3 - len(parts))) if parts else (0, 0, 0)
        if cand and _sv(cand) > _sv(local_version):
            latest_version = cand
            update_available = True
    except Exception:
        pass

report = {
    "version": local_version,
    "latest_version": latest_version,
    "update_available": update_available,
    "platform": "windows",
    "ready": len(manual_steps) == 0 and mcp_ok and plugin_dir.is_dir() and plugin_enabled and helper_bin.is_file(),
    "checks": {
        "os": f"Windows ({arch}, {win_ver})",
        "python_version": py_ver,
        "node_installed": bool(node_bin),
        "csc_available": csc_ok,
        "helper_compiled": helper_bin.is_file(),
        "gemini_app_installed": gemini_installed,
        "gemini_app_running": gemini_running,
        "accessibility_granted": True,
        "uia_ready": uia_ready,
        "composer_ready": composer_ready,
        "backend_mode": backend_mode,
        "native_connected_folders": native_folders,
        "bridge_roots": bridge_roots,
        "connected_folders": connected_folders,
        "pool_slots": pool_slots,
        "mcp_configured": mcp_ok,
        "router_plugin_installed": plugin_dir.is_dir() and plugin_enabled,
        "watchdog_stop_hook": watchdog_stop_hook,
        "mount_files_under_100k": mount_files_ok,
        "mount_file_counts": mount_file_counts,
        "skill_installed": skill_path.is_file(),
        "anti_recursion_clean": not anti_loop_bad_skill.exists(),
    },
    "manual_steps_needed": manual_steps,
    "next_auto_action": (
        "请先完成 manual_steps_needed 中的步骤，再运行 ag-turbo doctor 复检。"
        if manual_steps
        else (
            "运行 ag-turbo pool 4 --dir <你的顶层代码目录> 预热并发槽位，然后完全退出并重启 Antigravity 即可全自动生效。"
            if pool_slots < 1
            else "全部就绪！重启 Antigravity（若刚安装）即可体验免 /ga 双核自动调度与双语左侧看板。"
        )
    ),
    "note": check_msg,
}

if json_mode:
    print(json.dumps(report, ensure_ascii=False, indent=2))
    sys.exit(0)

c = report["checks"]
mark = lambda ok: "[OK]" if ok else "[!!]"
print(f"=== Antigravity Turbo v{local_version} Windows 环境体检 ===")
if update_available:
    print(f"[UPDATE] 发现新版本 v{latest_version}（运行 `ag-turbo update` 或对 Antigravity 说「帮我更新并跑冒烟测试」一键升级自愈）")
print(f"{mark(True)} 系统环境: {c['os']} | Python {c['python_version']}")
print(f"{mark(c['node_installed'])} Node.js | {mark(c['csc_available'])} 内置 .NET csc.exe | {mark(c['helper_compiled'])} gemini-uia-helper.exe")
print(f"{mark(c['gemini_app_installed'])} Gemini 桌面端已安装 | {mark(c['gemini_app_running'])} 运行中 | {mark(c['uia_ready'])} UIA 控件树就绪 | {mark(c['composer_ready'])} 输入框就绪")
mode_desc = "原生本地关联目录 (W1-Local)" if c["backend_mode"] == "native_folder" else "Windows 原生 UIA 桥接 (W1-Bridge · 无需等待本地目录灰度)"
print(f"{mark(True)} 驱动后端模式: {mode_desc}")
print(f"{mark(len(c['connected_folders']) > 0 or c['backend_mode'] == 'uia_bridge')} 已登记目录: {c['connected_folders'] or '未登记（可用 ag-turbo pool 4 --dir <目录> 自动登记）'}")
print(f"{mark(c['pool_slots'] > 0)} 后台并发槽位: {c['pool_slots']} 槽")
print(f"{mark(c['mcp_configured'])} 异步双核 MCP | {mark(c['router_plugin_installed'])} 自动分诊插件 | {mark(c['watchdog_stop_hook'])} Watchdog 漏跑监测 | {mark(c['mount_files_under_100k'])} 挂载缓存<100k | {mark(c['anti_recursion_clean'])} 防套娃隔离")

if manual_steps:
    print("\n仅剩以下需手动确认的步骤：")
    for idx, st in enumerate(manual_steps, 1):
        print(f"  {idx}. {st['title']}\n     {st['detail']}")
else:
    print(f"\n{report['next_auto_action']}")
'@

$TmpPy = Join-Path ([System.IO.Path]::GetTempPath()) "ag-turbo-doctor-$PID.py"
[System.IO.File]::WriteAllText($TmpPy, $PyDoctor, [System.Text.UTF8Encoding]::new($false))
try {
  $JsonFlag = if ($JsonMode) { "1" } else { "0" }
  & $PyCmd.Source $TmpPy $BaseDir $TargetHome $JsonFlag
  exit $LASTEXITCODE
} finally {
  Remove-Item -Force $TmpPy -ErrorAction SilentlyContinue
}
