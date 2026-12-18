#!/usr/bin/env bash
# Antigravity Turbo — 全量自动化测试 + 沙盒安装/卸载往返验证 + 隐私防泄密红线扫描
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
echo "=== 1. ga-auto-router 双语分诊单元测试 ==="
node "$REPO_DIR/plugin/ga-auto-router/test.mjs"

echo "=== 2. conv-cli 中英双语看板单元测试 ==="
node "$REPO_DIR/tools/conv-cli/test.mjs"

echo "=== 3. cache_cleaner 按时间自动清缓存 + mcp_server v2.3 闭环自愈重试测试 ==="
python3 - "$REPO_DIR/core/mcp_server.py" "$REPO_DIR" <<'PY'
import json, os, subprocess, sys, tempfile, time
from pathlib import Path

mcp_server = sys.argv[1]
repo_dir = Path(sys.argv[2])
sys.path.insert(0, str(repo_dir / "core"))
import cache_cleaner, auto_heal

# 3a. Verify oldest-first cache_cleaner protects active project, .venv, and user files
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

    venv_dir = mount / "py-app" / ".venv" / "__pycache__"
    venv_dir.mkdir(parents=True)
    for i in range(55):
        (venv_dir / f"v{i}.pyc").write_text("1", encoding="utf-8")

    st_dir = mount / ".state"
    cres = cache_cleaner.ensure_mount_under_limit(
        active_proj,
        active_dir=active_proj,
        mount_override=mount,
        high_water=120,
        low_water=115,
        check_processes=False,
        state_dir=st_dir,
    )
    assert cres["action"] == "pruned", cres
    assert not (old_proj / "node_modules").exists(), "Old node_modules should be pruned"
    assert (old_proj / "src.txt").is_file(), "User source file must never be touched"
    assert (active_proj / "node_modules").is_dir(), "Active workspace node_modules must be protected"
    assert venv_dir.is_dir(), ".venv internal __pycache__ must be protected"

    # 3b. Verify auto_heal.reap_stale_pool_state resets last_outcome cleanly (no poison strings) & bridge_roots.json works
    pool_json = st_dir / "conv_pool.json"
    pool_json.write_text(json.dumps({
        "conversations": {
            "c1": {"mount_dir": str(mount), "status": "busy", "busy_pid": 99999991, "task_id": "t1", "last_outcome": "running", "last_done": False},
            "c2": {"mount_dir": str(mount), "status": "idle", "busy_pid": 0, "last_used_ts": 100.0, "last_outcome": "needs_attention", "last_done": False},
        }
    }), encoding="utf-8")
    reaped = auto_heal.reap_stale_pool_state(st_dir)
    assert reaped["reaped_leases"] == 1 and reaped["cleared_attention"] == 1, reaped
    healed_pool = json.loads(pool_json.read_text(encoding="utf-8"))["conversations"]
    assert healed_pool["c1"]["status"] == "idle" and healed_pool["c1"]["last_outcome"] == "" and healed_pool["c1"]["task_id"] == ""
    assert healed_pool["c2"]["last_outcome"] == "" and healed_pool["c2"]["last_done"] is None

    st_bridge = mount / ".state-bridge"
    st_bridge.mkdir(parents=True)
    (st_bridge / "bridge_roots.json").write_text(json.dumps({"roots": [str(mount)]}), encoding="utf-8")
    assert cache_cleaner.resolve_mount_for_dir(active_proj, state_dir=st_bridge) == mount.resolve() or cache_cleaner.resolve_mount_for_dir(active_proj, state_dir=st_bridge) == mount

with tempfile.TemporaryDirectory() as td:
    td_path = Path(td)
    fake_cli = td_path / "fake-gemini-app-run"
    result_file = td_path / "result.md"
    stats_file = td_path / "stats.jsonl"
    state_dir = td_path / "state"
    attempt_flag = td_path / "first_code13.flag"
    fake_cli.write_text(f"""#!/usr/bin/env python3
import sys, time
from pathlib import Path
if "dismiss-backup-prompt" in sys.argv:
    print('{{"ok":true,"backup_skipped":true}}')
    sys.exit(0)
flag = Path("{attempt_flag}")
if not flag.exists():
    flag.write_text("1", encoding="utf-8")
    sys.stderr.write("派发失败（退出码 13）：模拟并发槽位繁忙\\n")
    sys.exit(13)
brief_idx = sys.argv.index("--brief") + 1
brief_text = Path(sys.argv[brief_idx]).read_text(encoding="utf-8")
time.sleep(0.1)
Path("{result_file}").write_text("状态: ok\\n结果: " + brief_text.splitlines()[0] + "\\nDONE\\n", encoding="utf-8")
print("{result_file}")
""", encoding="utf-8")
    fake_cli.chmod(0o755)

    env = os.environ.copy()
    env["GEMINI_APP_RUN_BIN"] = str(fake_cli)
    env["GEMINI_APP_RUN_STATE_DIR"] = str(state_dir)
    env["GA_ROUTER_STATS_FILE"] = str(stats_file)

    proc = subprocess.Popen(["python3", mcp_server], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
    def rpc(req):
        proc.stdin.write(json.dumps(req) + "\n")
        proc.stdin.flush()
        return json.loads(proc.stdout.readline())

    tools = [t["name"] for t in rpc({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})["result"]["tools"]]
    assert set(["dispatch", "dispatch_async", "collect", "followup", "status", "stats", "heal"]).issubset(tools), tools

    t0 = time.monotonic()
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
    assert d2["status"] == "running" and d2["profile"] == "image" and ms < 1000, (d2, ms)
    assert (state_dir / "last_dispatch.json").is_file(), "Dispatch receipt missing"

    d3 = json.loads(rpc({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {
        "name": "collect", "arguments": {"job_id": d2["job_id"], "wait_sec": 12}
    }})["result"]["content"][0]["text"])
    assert d3["status"] == "done" and d3["retries"] == 1 and "[重] [GA共享外脑·profile=image]" in d3["result"], d3

    d4 = json.loads(rpc({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {
        "name": "stats", "arguments": {"days": 7}
    }})["result"]["content"][0]["text"])
    assert d4["ga_jobs_total"] == 1 and d4["ga_jobs_ok"] == 1 and "watchdog" in d4 and "cache_guard" in d4, d4

    d5 = json.loads(rpc({"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {
        "name": "heal", "arguments": {"dir": str(sub_dir)}
    }})["result"]["content"][0]["text"])
    assert "duration_ms" in d5, d5

    proc.terminate()
    print(f"ALL CACHE_CLEANER + MCP V2.3 RETRY/WATCHDOG TESTS PASSED! dispatch_async={ms:.1f}ms")

# 3c. Verify 1-Task-1-Blank-Sheet retirement, Retired-5 oldest-first GC & smart backup poll backoff
import importlib.machinery, importlib.util
loader = importlib.machinery.SourceFileLoader("ga_run_mod", str(repo_dir / "core" / "gemini-app-run"))
spec = importlib.util.spec_from_loader(loader.name, loader)
ga_run = importlib.util.module_from_spec(spec)
loader.exec_module(ga_run)

with tempfile.TemporaryDirectory() as rtd:
    rtd_p = Path(rtd)
    orig_state_dir = ga_run.STATE_DIR
    orig_tasks_dir = ga_run.TASKS_DIR
    ga_run.STATE_DIR = rtd_p
    ga_run.TASKS_DIR = rtd_p / "tasks"
    ga_run.TASKS_DIR.mkdir(parents=True, exist_ok=True)
    try:
        mnt = str(rtd_p / "ws")
        # Only 0-turn fresh blank sheets are eligible for independent tasks; >=1 turn or retired are strictly excluded
        pool = {
            "conversations": {
                "sidebar.conversation.c_aged": {"mount_dir": mnt, "status": "idle", "busy_pid": 0, "turns": 24, "last_used_ts": 900.0, "last_done": True, "last_outcome": "done"},
                "sidebar.conversation.c_retired": {"mount_dir": mnt, "status": "retired", "busy_pid": 0, "turns": 1, "retired_at": 800.0, "last_done": True, "last_outcome": "done"},
                "sidebar.conversation.c_fresh": {"mount_dir": mnt, "status": "idle", "busy_pid": 0, "turns": 0, "last_used_ts": 100.0, "last_done": True, "last_outcome": "done"},
            }
        }
        pref, excl = ga_run.pool_candidates_for_mount(pool, mnt)
        assert pref == ["sidebar.conversation.c_fresh"], f"Only 0-turn fresh blank sheet allowed: {pref}"
        assert "sidebar.conversation.c_aged" in excl and "sidebar.conversation.c_retired" in excl, excl

        # prune_idle_pool_entries must preserve retired entries for sidebar GC and only trim excess fresh slots
        pool_prune = {
            "conversations": {
                "sidebar.conversation.c_ret1": {"mount_dir": mnt, "status": "retired", "busy_pid": 0, "turns": 1, "retired_at": 100.0, "owned_by_pool": True},
                "sidebar.conversation.c_fresh1": {"mount_dir": mnt, "status": "idle", "busy_pid": 0, "turns": 0, "last_used_ts": 500.0, "last_done": True, "last_outcome": "done"},
                "sidebar.conversation.c_fresh2": {"mount_dir": mnt, "status": "idle", "busy_pid": 0, "turns": 0, "last_used_ts": 400.0, "last_done": True, "last_outcome": "done"},
            }
        }
        pruned_n = ga_run.prune_idle_pool_entries(pool_prune, max_idle_per_mount=1)
        assert pruned_n == 1 and "sidebar.conversation.c_ret1" in pool_prune["conversations"], pool_prune

        # select_retired_to_delete: <=5 retired -> delete nothing; 7 retired -> delete 2 oldest (ignoring busy & owned_by_pool=False)
        pool_gc5 = {"conversations": {
            f"sidebar.conversation.r{i}": {"mount_dir": mnt, "status": "retired", "turns": 1, "retired_at": 1000.0 + i, "owned_by_pool": True}
            for i in range(1, 6)
        }}
        assert ga_run.select_retired_to_delete(pool_gc5, max_keep=5) == []

        pool_gc7 = {"conversations": {
            f"sidebar.conversation.r{i}": {"mount_dir": mnt, "status": "retired", "turns": 1, "retired_at": 1000.0 + i, "owned_by_pool": True}
            for i in range(1, 8)
        }}
        pool_gc7["conversations"]["sidebar.conversation.user_chat"] = {"mount_dir": mnt, "status": "retired", "turns": 3, "retired_at": 1.0, "owned_by_pool": False}
        pool_gc7["conversations"]["sidebar.conversation.busy_now"] = {"mount_dir": mnt, "status": "busy", "busy_pid": os.getpid(), "turns": 1, "retired_at": 2.0, "owned_by_pool": True}
        victims = [cid for cid, _ in ga_run.select_retired_to_delete(pool_gc7, max_keep=5)]
        assert victims == ["sidebar.conversation.r1", "sidebar.conversation.r2"], f"Expected 2 oldest retired slots, got {victims}"

        (rtd_p / "mount_file_counts.json").write_text(json.dumps({
            mnt: {"mount_dir": mnt, "total_files": 18000},
            mnt + "_big": {"mount_dir": mnt + "_big", "total_files": 82000},
        }), encoding="utf-8")
        assert ga_run.get_backup_check_interval_sec(mnt) == ga_run.BACKUP_CHECK_LOW_RISK_INTERVAL_SEC
        assert ga_run.get_backup_check_interval_sec(mnt + "_big") == ga_run.BACKUP_CHECK_INTERVAL_SEC
        print("1-TASK-1-SHEET, RETIRED-5 GC & SMART BACKUP POLL TESTS PASSED!")
    finally:
        ga_run.STATE_DIR = orig_state_dir
        ga_run.TASKS_DIR = orig_tasks_dir
PY

echo "=== 4. 沙盒安装 → 幂等重装 → 无痕卸载往返验证 ==="
TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TMP_HOME"' EXIT

mkdir -p "$TMP_HOME/.gemini/config"
cat > "$TMP_HOME/.gemini/GEMINI.md" <<'EOF'
# My Custom User Rules
- Keep this rule untouched!
EOF
cat > "$TMP_HOME/.gemini/config/mcp_config.json" <<'EOF'
{
  "mcpServers": {
    "my-other-mcp": { "command": "echo", "args": ["ok"] }
  }
}
EOF

bash "$REPO_DIR/install.sh" --home "$TMP_HOME" --skip-compile --lang zh --mode aggressive >/dev/null
# 幂等重装一次，验证标记块绝不重复追加
bash "$REPO_DIR/install.sh" --home "$TMP_HOME" --skip-compile --lang zh --mode aggressive >/dev/null

python3 - "$TMP_HOME" <<'PY'
import json, sys
from pathlib import Path

h = Path(sys.argv[1])
gm = (h / ".gemini/GEMINI.md").read_text(encoding="utf-8")
assert "Keep this rule untouched!" in gm
assert gm.count("<!-- BEGIN ANTIGRAVITY-TURBO -->") == 1, gm.count("<!-- BEGIN ANTIGRAVITY-TURBO -->")
assert gm.count("<!-- END ANTIGRAVITY-TURBO -->") == 1

mcp = json.loads((h / ".gemini/config/mcp_config.json").read_text(encoding="utf-8"))
assert "my-other-mcp" in mcp["mcpServers"] and "gemini-app" in mcp["mcpServers"]
assert mcp["mcpServers"]["gemini-app"]["env"]["GEMINI_APP_RUN_MAX_IDLE_PER_MOUNT"] == "4"

cfg = json.loads((h / ".gemini/config/config.json").read_text(encoding="utf-8"))
assert cfg["plugins"]["ga-auto-router"]["enabled"] is True
assert (h / ".agents/skills/gemini-app/SKILL.md").is_file()
assert not (h / ".gemini/config/skills/gemini-app").exists(), "Anti-recursion violated!"
print("SANDBOX INSTALL & IDEMPOTENCY PASSED!")
PY

# 验证 ag-turbo CLI 在沙盒中正常切换语言、模式、版本检查与冒烟自愈
HOME="$TMP_HOME" "$TMP_HOME/.local/bin/ag-turbo" lang en | grep -q "en (English)"
HOME="$TMP_HOME" "$TMP_HOME/.local/bin/ag-turbo" mode balanced | grep -q "balanced"
HOME="$TMP_HOME" "$TMP_HOME/.local/bin/ag-turbo" stats | grep -q "Watchdog闭环"
HOME="$TMP_HOME" "$TMP_HOME/.local/bin/ag-turbo" clean-cache --dry-run --dir "$TMP_HOME" | grep -q "挂载目录缓存巡检"
HOME="$TMP_HOME" "$TMP_HOME/.local/bin/ag-turbo" heal --dir "$TMP_HOME" | grep -q "自动自愈完成"
printf '%s' '{"hookEventName":"Stop"}' | "$TMP_HOME/.gemini/config/plugins/ga-auto-router/hook.sh" Stop | grep -q '"decision":"allow"'
HOME="$TMP_HOME" "$TMP_HOME/.local/bin/ag-turbo" check-update --offline --json | grep -q '"local_version"'

# 故意制造防套娃冲突目录 + 缺失 .ga-brain，验证 ag-turbo smoke --fix 自动自愈
mkdir -p "$TMP_HOME/.gemini/config/skills/gemini-app" "$TMP_HOME/demo-ws"
HOME="$TMP_HOME" AG_TURBO_HOME="$TMP_HOME/.local/share/antigravity-turbo" \
  "$TMP_HOME/.local/bin/ag-turbo" smoke --fix --skip-compile --json --home "$TMP_HOME" --dir "$TMP_HOME/demo-ws" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["ok"] is True, d; assert len(d["applied_fixes"]) >= 2, d; print("SANDBOX SMOKE & SELF-HEAL PASSED!")'
test ! -d "$TMP_HOME/.gemini/config/skills/gemini-app"
test -f "$TMP_HOME/demo-ws/.ga-brain/PROTOCOL.md"

# 无痕卸载并验证原用户数据 100% 完好
bash "$REPO_DIR/uninstall.sh" --home "$TMP_HOME" >/dev/null
python3 - "$TMP_HOME" <<'PY'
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
PY

echo "=== 5. 隐私与防泄密红线扫描 ==="
python3 - "$REPO_DIR" <<'PY'
import re, sys
from pathlib import Path

repo = Path(sys.argv[1])
# 敏感词红线：本机用户名、特定私有盘符路径、私有工具名、密钥前缀
patterns = [
    ("local_username", re.compile(r"kanshan28", re.I)),
    ("private_volume", re.compile(r"/Volumes/work/antigravity", re.I)),
    ("private_folder", re.compile(r"前沿ai")),
    ("private_script", re.compile(r"vault-cli\.mjs")),
    ("bearer_token", re.compile(r"Bearer\s+[A-Za-z0-9_\-]{16,}")),
    ("github_pat", re.compile(r"\b(ghp|gho|ghu|ghs)_[A-Za-z0-9]{20,}\b")),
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
    print("❌ PRIVACY/SECRET LEAK DETECTED:", hits)
    sys.exit(1)
print("PRIVACY & SECRET SCAN PASSED (0 leaks)!")
PY

echo ""
echo "✅ ALL ANTIGRAVITY-TURBO CHECKS PASSED!"
