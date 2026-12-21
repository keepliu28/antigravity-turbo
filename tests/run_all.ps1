<#
.SYNOPSIS
  Antigravity Turbo — Windows 全量自动化测试 + 沙盒安装/幂等重装/无痕卸载往返验证 + 隐私防泄密红线扫描
#>
$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"

$RepoDir = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$PyCmd = Get-Command python, python3 -All -ErrorAction SilentlyContinue |
  Where-Object { $_.Source -and ($_.Source -notmatch '\\Microsoft\\WindowsApps\\') } |
  Select-Object -First 1
if (-not $PyCmd) { throw "Python 3 not found in PATH (excluding WindowsApps stub)." }
$PythonExe = $PyCmd.Source

Write-Host "=== 1. ga-auto-router 双语分诊单元测试 (含 Windows 盘符与根路径) ===" -ForegroundColor Cyan
& node (Join-Path $RepoDir "plugin\ga-auto-router\test.mjs")
if ($LASTEXITCODE -ne 0) { throw "ga-auto-router tests failed" }

Write-Host "=== 2. conv-cli 中英双语看板单元测试 ===" -ForegroundColor Cyan
& node (Join-Path $RepoDir "tools\conv-cli\test.mjs")
if ($LASTEXITCODE -ne 0) { throw "conv-cli tests failed" }

Write-Host "=== 3. Windows UIA Helper (uia_helper.cs) 零依赖编译与自测 ===" -ForegroundColor Cyan
$WinDir = if ($env:WINDIR) { $env:WINDIR } else { "C:\Windows" }
$Fw64 = Join-Path $WinDir "Microsoft.NET\Framework64\v4.0.30319"
$Csc = Join-Path $Fw64 "csc.exe"
$Wpf = Join-Path $Fw64 "WPF"
if ((Test-Path $Csc) -and (Test-Path (Join-Path $Wpf "UIAutomationClient.dll"))) {
  $TmpExe = Join-Path ([System.IO.Path]::GetTempPath()) "gemini-uia-helper-test-$PID.exe"
  try {
    & $Csc /nologo /optimize+ /platform:anycpu /target:exe /utf8output `
      "/r:$Wpf\UIAutomationClient.dll" `
      "/r:$Wpf\UIAutomationTypes.dll" `
      "/r:$Wpf\WindowsBase.dll" `
      /r:System.Windows.Forms.dll `
      /r:System.Web.Extensions.dll `
      "/out:$TmpExe" `
      (Join-Path $RepoDir "core\uia_helper.cs")
    if ($LASTEXITCODE -ne 0) { throw "uia_helper.cs compile failed" }
    $stOut = & $TmpExe self-test-paths
    if ($LASTEXITCODE -ne 0) { throw "uia_helper self-test-paths failed: $stOut" }

    # Regression guard 1: no SendKeys.SendWait deadlock, no JavaScriptSerializer `as object[]` bug, try-wrapped Console encoding, and v2.5.0 Windows parity
    $uiaSrc = Get-Content (Join-Path $RepoDir "core\uia_helper.cs") -Raw -Encoding UTF8
    if ($uiaSrc -match "SendKeys\.SendWait") { throw "uia_helper.cs must use Win32 keybd_event instead of SendKeys.SendWait" }
    if ($uiaSrc -match "as object\[\]") { throw "uia_helper.cs must use `as System.Collections.IList` for JavaScriptSerializer arrays" }
    if ($uiaSrc -notmatch "try\s*\{\s*Console\.OutputEncoding") { throw "uia_helper.cs must try/catch Console.OutputEncoding for headless daemon launches" }
    if ($uiaSrc -notmatch "GetLastInputInfo") { throw "uia_helper.cs must implement Win32 GetLastInputInfo for user-idle-sec" }
    if ($uiaSrc -notmatch '"--force-new"') { throw "uia_helper.cs must support dispatch --force-new" }
    if ($uiaSrc -notmatch '"stale_conv_ids"') { throw "uia_helper.cs must report stale_conv_ids" }
    if ($uiaSrc -notmatch 'case "delete-conv":') { throw "uia_helper.cs must implement delete-conv subcommand" }
    if ($uiaSrc -notmatch "MaxAllowedServerInstances" -or $uiaSrc -notmatch "UiWriteLock") { throw "uia_helper.cs daemon must be non-blocking with UiWriteLock" }

    # Regression guard 1b: live execution of user-idle-sec and delete-conv validation
    $idleRaw = (& $TmpExe user-idle-sec) -join "`n"
    $idleObj = $idleRaw | ConvertFrom-Json
    if (-not $idleObj.ok -or $null -eq $idleObj.user_idle_sec -or $null -eq $idleObj.idle_sec) { throw "uia_helper user-idle-sec failed: $idleRaw" }
    $delOut = (& $TmpExe delete-conv) -join "`n"
    if ($LASTEXITCODE -ne 2 -or ($delOut -notmatch '"deleted"\s*:\s*false')) { throw "uia_helper delete-conv missing-arg guard failed: $delOut" }

    # Regression guard 1c: Named Pipe daemon non-blocking ping (with user_idle_sec) + user-idle-sec + clean shutdown
    $TestPipe = "ag-turbo-test-pipe-$PID"
    $daemonProc = Start-Process -FilePath $TmpExe -ArgumentList @("daemon", "--pipe", $TestPipe) -PassThru -WindowStyle Hidden
    try {
      Start-Sleep -Milliseconds 350
      $PyPipeTest = @'
import json, sys, time
pipe_path = r"\\.\pipe\\" + sys.argv[1]
def call_pipe(cmd):
    for _ in range(15):
        try:
            with open(pipe_path, "r+b", buffering=0) as f:
                f.write((json.dumps({"cmd": cmd, "args": [], "timeout_sec": 5}) + "\n").encode("utf-8"))
                line = f.readline().decode("utf-8", errors="replace").strip()
                return json.loads(line)
        except OSError:
            time.sleep(0.1)
    raise RuntimeError(f"pipe connect failed for {cmd}")
p1 = call_pipe("ping")
po = json.loads(p1["stdout"])
assert po["ok"] is True and "user_idle_sec" in po and "idle_sec" in po and "screen_locked" in po, po
p2 = call_pipe("user-idle-sec")
uo = json.loads(p2["stdout"])
assert uo["ok"] is True and float(uo["user_idle_sec"]) >= 0 and float(uo["idle_sec"]) >= 0, uo
p3 = call_pipe("shutdown")
assert p3["exit_code"] == 0, p3
print("DAEMON PIPE PING & USER-IDLE-SEC PASSED!")
'@
      $PyPipeTest | & $PythonExe - $TestPipe
      if ($LASTEXITCODE -ne 0) { throw "Named Pipe daemon test failed" }
    } finally {
      if ($daemonProc -and -not $daemonProc.HasExited) {
        $daemonProc.WaitForExit(2000) | Out-Null
        if (-not $daemonProc.HasExited) { Stop-Process -Id $daemonProc.Id -Force -ErrorAction SilentlyContinue }
      }
    }

    # Regression guard 2: ReadBridgeRoots roundtrip via temporary GEMINI_APP_RUN_STATE_DIR
    $TmpState = Join-Path ([System.IO.Path]::GetTempPath()) "ag-turbo-uia-state-$PID"
    New-Item -ItemType Directory -Force -Path $TmpState | Out-Null
    $oldState = $env:GEMINI_APP_RUN_STATE_DIR
    try {
      $env:GEMINI_APP_RUN_STATE_DIR = $TmpState
      $connOut = & $TmpExe connect-folder --dir $RepoDir
      if ($LASTEXITCODE -ne 0) { throw "uia_helper connect-folder failed: $connOut" }
      $rmOut = & $TmpExe resolve-mount --dir $RepoDir
      if ($LASTEXITCODE -ne 0 -or ($rmOut -notmatch '"ok"\s*:\s*true') -or ($rmOut -notmatch '"folder_mode"\s*:\s*"bridge"')) { throw "uia_helper resolve-mount failed to read bridge_roots.json: $rmOut" }
    } finally {
      if ($null -eq $oldState) { Remove-Item Env:GEMINI_APP_RUN_STATE_DIR -ErrorAction SilentlyContinue } else { $env:GEMINI_APP_RUN_STATE_DIR = $oldState }
      Remove-Item -Recurse -Force $TmpState -ErrorAction SilentlyContinue
    }

    # Regression guard 3: smoke_test.py must not pass invalid "run" subcommand to gemini-app-run
    $smokeSrc = Get-Content (Join-Path $RepoDir "tools\smoke_test.py") -Raw -Encoding UTF8
    if ($smokeSrc -match 'str\(ga_cli\),\s*"run"') { throw "smoke_test.py must invoke gemini-app-run without invalid 'run' positional arg" }

    Write-Host "UIA HELPER COMPILE & SELF-TEST PASSED! $stOut" -ForegroundColor Green
  } finally {
    Remove-Item -Force $TmpExe -ErrorAction SilentlyContinue
  }
} else {
  Write-Warning "Built-in .NET Framework csc.exe not found; skipped UIA helper compile test."
}

Write-Host "=== 4. mcp_server.py v2.0 异步双核协议测试 (Windows 跨平台) ===" -ForegroundColor Cyan
$PyMcpTest = @'
import json, os, subprocess, sys, tempfile, time
from pathlib import Path

mcp_server = sys.argv[1]
repo_dir = Path(sys.argv[2])

# Also validate platform_utils + run_status + cache_cleaner + auto_heal import cleanly on Windows (no fcntl crash)
sys.path.insert(0, str(repo_dir / "core"))
import platform_utils, run_status, cache_cleaner, auto_heal
assert platform_utils.pid_alive(os.getpid()) is True
assert platform_utils.pid_alive(99999999) is False
assert platform_utils.is_subpath(r"e:\code\app", r"E:\Code") is True
assert platform_utils.is_subpath(r"D:\other", r"E:\Code") is False

# Verify Windows age-ordered cache_cleaner preserves active project & user source files
with tempfile.TemporaryDirectory() as ctd:
    mount = Path(ctd)
    old_proj = mount / "old-app"
    (old_proj / "node_modules" / "pkg").mkdir(parents=True)
    (old_proj / "package.json").write_text("{}", encoding="utf-8")
    (old_proj / "src.txt").write_text("keep", encoding="utf-8")
    for i in range(60):
        (old_proj / "node_modules" / "pkg" / f"f{i}.js").write_text("1", encoding="utf-8")
    old_ts = time.time() - 12 * 86400
    for p in [old_proj, *old_proj.rglob("*")]:
        os.utime(p, (old_ts, old_ts))
    active_proj = mount / "active-app"
    (active_proj / "node_modules" / "pkg").mkdir(parents=True)
    (active_proj / "package.json").write_text("{}", encoding="utf-8")
    for i in range(60):
        (active_proj / "node_modules" / "pkg" / f"a{i}.js").write_text("1", encoding="utf-8")
    cres = cache_cleaner.ensure_mount_under_limit(
        active_proj,
        active_dir=active_proj,
        mount_override=mount,
        high_water=90,
        low_water=70,
        check_processes=False,
        state_dir=mount / ".state",
    )
    assert cres["action"] == "pruned" and not (old_proj / "node_modules").exists()
    assert (old_proj / "src.txt").is_file() and (active_proj / "node_modules").is_dir()
    st_bridge = mount / ".state-bridge"
    st_bridge.mkdir(parents=True)
    (st_bridge / "bridge_roots.json").write_text(json.dumps({"roots": [str(mount)]}), encoding="utf-8")
    assert cache_cleaner.resolve_mount_for_dir(active_proj, state_dir=st_bridge) is not None

with tempfile.TemporaryDirectory() as td:
    td_path = Path(td)
    fake_cli = td_path / "fake-gemini-app-run"
    result_file = td_path / "result.md"
    stats_file = td_path / "stats.jsonl"
    state_dir = td_path / "state"
    attempt_flag = td_path / "first_code13.flag"
    fake_cli.write_text(
        f"""import sys, time
from pathlib import Path
if "dismiss-backup-prompt" in sys.argv:
    print('{{"ok":true,"backup_skipped":true}}')
    sys.exit(0)
flag = Path({str(attempt_flag)!r})
if not flag.exists():
    flag.write_text("1", encoding="utf-8")
    sys.stderr.write("simulated code 13 busy\\n")
    sys.exit(13)
brief_idx = sys.argv.index("--brief") + 1
brief_text = Path(sys.argv[brief_idx]).read_text(encoding="utf-8")
time.sleep(0.1)
Path({str(result_file)!r}).write_text("状态: ok\\n结果: " + brief_text.splitlines()[0] + "\\nDONE\\n", encoding="utf-8")
print({str(result_file)!r})
""",
        encoding="utf-8",
    )

    env = os.environ.copy()
    env["GEMINI_APP_RUN_BIN"] = str(fake_cli)
    env["GEMINI_APP_RUN_STATE_DIR"] = str(state_dir)
    env["GA_ROUTER_STATS_FILE"] = str(stats_file)
    env["PYTHONIOENCODING"] = "utf-8"
    env["PYTHONUTF8"] = "1"

    proc = subprocess.Popen(
        [sys.executable, mcp_server],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        env=env,
    )
    def rpc(req):
        proc.stdin.write(json.dumps(req, ensure_ascii=False) + "\n")
        proc.stdin.flush()
        line = proc.stdout.readline()
        assert line, f"MCP server closed early; stderr={proc.stderr.read()}"
        return json.loads(line)

    tools = [t["name"] for t in rpc({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})["result"]["tools"]]
    assert set(["dispatch", "dispatch_async", "collect", "followup", "status", "stats", "heal"]).issubset(tools), tools

    t0 = time.monotonic()
    # Verify .ga-brain auto-discovery + profile pointer injection (v2.1)
    brain_dir = td_path / ".ga-brain"
    brain_dir.mkdir(parents=True, exist_ok=True)
    (brain_dir / "TASTE-IMAGE.md").write_text("# Test Taste\n", encoding="utf-8")
    (brain_dir / "PROTOCOL.md").write_text("# Test Protocol\n", encoding="utf-8")
    sub_dir = td_path / "sub" / "proj"
    sub_dir.mkdir(parents=True, exist_ok=True)

    r2 = rpc({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {
        "name": "dispatch_async",
        "arguments": {"dir": str(sub_dir), "brief_text": "Audit architecture", "heavy": True, "profile": "image", "label": "audit"}
    }})
    ms = (time.monotonic() - t0) * 1000
    d2 = json.loads(r2["result"]["content"][0]["text"])
    assert d2["status"] == "running" and d2["profile"] == "image" and ms < 2500, (d2, ms)

    d3 = json.loads(rpc({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {
        "name": "collect", "arguments": {"job_id": d2["job_id"], "wait_sec": 15}
    }})["result"]["content"][0]["text"])
    assert d3["status"] == "done" and d3["retries"] == 1 and "[重] [GA共享外脑·profile=image]" in d3["result"], d3

    d4 = json.loads(rpc({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {
        "name": "stats", "arguments": {"days": 7}
    }})["result"]["content"][0]["text"])
    assert d4["ga_jobs_total"] == 1 and d4["ga_jobs_ok"] == 1 and "watchdog" in d4 and "cache_guard" in d4, d4

    proc.terminate()
    proc.wait(timeout=5)
    print(f"ALL WINDOWS MCP V2 TESTS PASSED! dispatch_async={ms:.1f}ms")
'@
$TmpMcpPy = Join-Path ([System.IO.Path]::GetTempPath()) "ag-turbo-mcp-test-$PID.py"
[System.IO.File]::WriteAllText($TmpMcpPy, $PyMcpTest, [System.Text.UTF8Encoding]::new($false))
try {
  & $PythonExe $TmpMcpPy (Join-Path $RepoDir "core\mcp_server.py") $RepoDir
  if ($LASTEXITCODE -ne 0) { throw "MCP v2 tests failed" }
} finally {
  Remove-Item -Force $TmpMcpPy -ErrorAction SilentlyContinue
}

Write-Host "=== 5. Windows 沙盒安装 -> 幂等重装 -> CLI 验证 -> 无痕卸载往返测试 ===" -ForegroundColor Cyan
$TmpHome = Join-Path ([System.IO.Path]::GetTempPath()) "ag-turbo-sandbox-$PID"
New-Item -ItemType Directory -Force -Path (Join-Path $TmpHome ".gemini\config") | Out-Null
try {
  [System.IO.File]::WriteAllText((Join-Path $TmpHome ".gemini\GEMINI.md"), "# My Custom User Rules`n- Keep this rule untouched!`n", [System.Text.UTF8Encoding]::new($false))
  [System.IO.File]::WriteAllText((Join-Path $TmpHome ".gemini\config\mcp_config.json"), '{"mcpServers":{"my-other-mcp":{"command":"echo","args":["ok"]}}}', [System.Text.UTF8Encoding]::new($false))

  # First install + idempotent reinstall
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $RepoDir "install.ps1") -HomeDir $TmpHome -SkipCompile -Lang zh -Mode aggressive | Out-Null
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $RepoDir "install.ps1") -HomeDir $TmpHome -SkipCompile -Lang zh -Mode aggressive | Out-Null

  $PyVerifyInstall = @'
import json, sys
from pathlib import Path
h = Path(sys.argv[1])
gm = (h / ".gemini/GEMINI.md").read_text(encoding="utf-8")
assert "Keep this rule untouched!" in gm
assert gm.count("<!-- BEGIN ANTIGRAVITY-TURBO -->") == 1
assert gm.count("<!-- END ANTIGRAVITY-TURBO -->") == 1

mcp = json.loads((h / ".gemini/config/mcp_config.json").read_text(encoding="utf-8"))
assert "my-other-mcp" in mcp["mcpServers"] and "gemini-app" in mcp["mcpServers"]
assert mcp["mcpServers"]["gemini-app"]["env"]["GEMINI_APP_RUN_MAX_IDLE_PER_MOUNT"] == "4"

cfg = json.loads((h / ".gemini/config/config.json").read_text(encoding="utf-8"))
assert cfg["plugins"]["ga-auto-router"]["enabled"] is True

hooks = json.loads((h / ".gemini/config/plugins/ga-auto-router/hooks.json").read_text(encoding="utf-8"))
assert "hook.cmd" in hooks["ga-auto-router"]["PreInvocation"][0]["command"]
assert "hook.cmd Stop" in hooks["ga-auto-router"]["Stop"][0]["command"]
assert (h / ".agents/skills/gemini-app/SKILL.md").is_file()
assert not (h / ".gemini/config/skills/gemini-app").exists(), "Anti-recursion violated!"
print("SANDBOX INSTALL & IDEMPOTENCY PASSED!")
'@
  $PyVerifyInstall | & $PythonExe - $TmpHome
  if ($LASTEXITCODE -ne 0) { throw "Sandbox install verification failed" }

  # Verify ag-turbo.cmd CLI in sandbox
  $env:AG_TURBO_TEST_HOME = $TmpHome
  $env:AG_TURBO_HOME = Join-Path $TmpHome ".local\share\antigravity-turbo"
  $langOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") lang en) -join "`n"
  if ($langOut -notmatch "en \(English\)") { throw "ag-turbo lang en failed: $langOut" }
  $sandboxConvCfg = Get-Content (Join-Path $TmpHome ".gemini\antigravity\scratch\conv-cli-config.json") -Raw -Encoding UTF8
  if ($sandboxConvCfg -notmatch '"lang"\s*:\s*"en"') { throw "Sandbox conv-cli-config.json was not updated: $sandboxConvCfg" }
  $modeOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") mode balanced) -join "`n"
  if ($modeOut -notmatch "balanced") { throw "ag-turbo mode balanced failed: $modeOut" }
  $statsOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") stats) -join "`n"
  if ($statsOut -notmatch "Watchdog闭环") { throw "ag-turbo stats failed: $statsOut" }
  $cleanOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") clean-cache --dry-run --dir $TmpHome) -join "`n"
  if ($cleanOut -notmatch "挂载目录缓存巡检") { throw "ag-turbo clean-cache failed: $cleanOut" }
  $healOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") heal --dir $TmpHome) -join "`n"
  if ($healOut -notmatch "自动自愈完成") { throw "ag-turbo heal failed: $healOut" }
  $updOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") check-update --offline --json) -join "`n"
  if ($updOut -notmatch '"local_version"') { throw "ag-turbo check-update failed: $updOut" }

  # Intentionally inject anti-recursion bad dir & empty workspace to verify smoke --fix self-healing
  New-Item -ItemType Directory -Force -Path (Join-Path $TmpHome ".gemini\config\skills\gemini-app") | Out-Null
  $DemoWs = Join-Path $TmpHome "demo-ws"
  New-Item -ItemType Directory -Force -Path $DemoWs | Out-Null
  $smokeOut = (& (Join-Path $TmpHome ".local\bin\ag-turbo.cmd") smoke --fix --skip-compile --json --dir $DemoWs) -join "`n"
  $smokeObj = $smokeOut | ConvertFrom-Json
  if (-not $smokeObj.ok) { throw "ag-turbo smoke --fix failed: $smokeOut" }
  if (Test-Path (Join-Path $TmpHome ".gemini\config\skills\gemini-app")) { throw "smoke --fix did not remove bad anti-recursion dir" }
  if (-not (Test-Path (Join-Path $DemoWs ".ga-brain\PROTOCOL.md"))) { throw "smoke --fix did not seed .ga-brain/PROTOCOL.md" }
  Write-Host "SANDBOX SMOKE & SELF-HEAL PASSED!" -ForegroundColor Green
  Remove-Item Env:AG_TURBO_TEST_HOME, Env:AG_TURBO_HOME -ErrorAction SilentlyContinue

  # Verify hook.cmd fail-open JSON output (PreInvocation + Stop)
  $hookOut = ('{"invocationNum":0,"lastUserInput":"你好"}' | & cmd /c (Join-Path $TmpHome ".gemini\config\plugins\ga-auto-router\hook.cmd") PreInvocation) -join "`n"
  if ($hookOut -notmatch '"injectSteps"') { throw "hook.cmd PreInvocation failed: $hookOut" }
  $stopOut = ('{"hookEventName":"Stop"}' | & cmd /c (Join-Path $TmpHome ".gemini\config\plugins\ga-auto-router\hook.cmd") Stop) -join "`n"
  if ($stopOut -notmatch '"decision"') { throw "hook.cmd Stop failed: $stopOut" }
  Write-Host "SANDBOX CLI & HOOK.CMD PASSED!" -ForegroundColor Green

  # Clean uninstall & verify user files 100% preserved
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $RepoDir "uninstall.ps1") -HomeDir $TmpHome | Out-Null
  $PyVerifyUninstall = @'
import json, sys
from pathlib import Path
h = Path(sys.argv[1])
gm = (h / ".gemini/GEMINI.md").read_text(encoding="utf-8")
assert "Keep this rule untouched!" in gm
assert "ANTIGRAVITY-TURBO" not in gm

mcp = json.loads((h / ".gemini/config/mcp_config.json").read_text(encoding="utf-8"))
assert "my-other-mcp" in mcp["mcpServers"]
assert "gemini-app" not in mcp["mcpServers"]

cfg = json.loads((h / ".gemini/config/config.json").read_text(encoding="utf-8"))
assert "ga-auto-router" not in cfg.get("plugins", {})
assert not (h / ".local/share/antigravity-turbo").exists()
assert not (h / ".gemini/config/plugins/ga-auto-router").exists()
print("SANDBOX CLEAN UNINSTALL PASSED!")
'@
  $PyVerifyUninstall | & $PythonExe - $TmpHome
  if ($LASTEXITCODE -ne 0) { throw "Sandbox uninstall verification failed" }
} finally {
  Remove-Item Env:AG_TURBO_TEST_HOME, Env:AG_TURBO_HOME -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $TmpHome -ErrorAction SilentlyContinue
}

Write-Host "=== 6. 隐私与防泄密红线扫描 ===" -ForegroundColor Cyan
$PyPrivacy = @'
import re, sys
from pathlib import Path

repo = Path(sys.argv[1])
patterns = [
    ("local_username", re.compile("kanshan" + "28|" + "liukan" + "shan", re.I)),
    ("hardcoded_win_user_path", re.compile(r"[A-Za-z]:\\Users\\(?!<|demo|user|runneradmin|your|username|you\b)[A-Za-z0-9._-]+\\", re.I)),
    ("private_volume", re.compile("/Volumes/" + "work/" + "antigravity", re.I)),
    ("private_folder", re.compile("前沿" + "ai")),
    ("private_script", re.compile(r"vault-cli" + r"\.mjs")),
    ("bearer_token", re.compile(r"Bearer\s+[A-Za-z0-9_\-]{16,}")),
    ("github_pat", re.compile(r"\b(ghp|gho|ghu|ghs)_[A-Za-z0-9]{20,}\b")),
    ("gmail_addr", re.compile(r"[A-Za-z0-9._%+-]+@gmail\.com", re.I)),
]

hits = []
candidates = []
try:
    import subprocess as _sp
    ls_out = _sp.check_output(
        ["git", "-C", str(repo), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
        stderr=_sp.DEVNULL,
    )
    for raw_rel in ls_out.decode("utf-8", errors="replace").split("\0"):
        if raw_rel:
            candidates.append(repo / raw_rel)
except Exception:
    candidates = list(repo.rglob("*"))

for p in candidates:
    if not p.is_file():
        continue
    rel = p.relative_to(repo).as_posix()
    if (
        rel.startswith(".git/")
        or rel.startswith(".gemini-task/")
        or "/__pycache__/" in f"/{rel}"
        or "/node_modules/" in f"/{rel}"
        or rel in ("tests/run_all.sh", "tests/run_all.ps1")
    ):
        continue
    try:
        text = p.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        continue
    for label, rx in patterns:
        m = rx.search(text)
        if m:
            hits.append((rel, label, m.group(0)))

if hits:
    print("PRIVACY/SECRET LEAK DETECTED:", hits)
    sys.exit(1)
print("PRIVACY & SECRET SCAN PASSED (0 leaks)!")
'@
$PyPrivacy | & $PythonExe - $RepoDir
if ($LASTEXITCODE -ne 0) { throw "Privacy scan failed" }

Write-Host ""
Write-Host "ALL WINDOWS ANTIGRAVITY-TURBO CHECKS PASSED!" -ForegroundColor Green
