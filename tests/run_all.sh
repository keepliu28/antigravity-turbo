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

        # 3d. Verify zero pre-warm default, smart tail-preserving title truncation & 1:1 session binding + parallel queue + deleted-window self-heal
        assert ga_run.TARGET_FRESH_SLOTS_PER_MOUNT == 0, "Default pre-warm slots must be 0"
        long_title = "🔄 初始大架构调研与选型 | 数据库分表方案 | 鉴权网关升级 | 支付对账流水线 | 当前正在跑的灰度监控看板"
        trunc = ga_run.smart_truncate_conv_title(long_title, 42)
        assert trunc.startswith("🔄 ") and "…" in trunc and "灰度监控看板" in trunc and len(trunc) <= 42, trunc

        # Verify session-bound conversation is protected from pool GC and idle pruning
        ga_run.upsert_session_binding("agy:sess-1", mnt, "u1", "sidebar.conversation.c_bound_1", desired_title="🔄 任务一", synced_title="🔄 任务一", inc_turn=True)
        _, bfound = ga_run.lookup_session_binding("agy:sess-1", mnt, "u1")
        assert bfound["conv_id"] == "sidebar.conversation.c_bound_1" and bfound["turns"] == 1

        pool_with_bound = {
            "conversations": {
                "sidebar.conversation.c_bound_1": {"mount_dir": mnt, "user_alias": "u1", "owned_by_pool": False, "bound_session": "agy:sess-1", "status": "idle", "turns": 8, "retired_at": 1.0},
            }
        }
        assert ga_run.select_retired_to_delete(pool_with_bound, max_keep=0) == [], "Bound session must NEVER be GC-deleted"
        assert ga_run.prune_idle_pool_entries(pool_with_bound, max_idle_per_mount=0) == 0, "Bound session must NEVER be pruned"

        # Verify multi-account binding isolation: switching from u1 to u2 must NEVER match or delete u1's binding
        ga_run.upsert_session_binding("agy:acct-test", mnt, "", "sidebar.conversation.c_u1_init", desired_title="🔄 U1")
        ga_run.upsert_session_binding("agy:acct-test", mnt, "u1", "sidebar.conversation.c_u1_init", desired_title="🔄 U1")
        _, miss_u2 = ga_run.lookup_session_binding("agy:acct-test", mnt, "u2")
        assert miss_u2 is None, f"Account u2 must NOT see u1's binding: {miss_u2}"
        ga_run.remove_session_binding_by_conv("sidebar.conversation.c_u1_init", "u2")
        _, still_u1 = ga_run.lookup_session_binding("agy:acct-test", mnt, "u1")
        assert still_u1 and still_u1["conv_id"] == "sidebar.conversation.c_u1_init", "u1 binding must survive u2 removal"

        # Verify multi-window beacon path boundary isolation (/work/app vs /work/app-v2 & unrelated active window + degenerate root rejection)
        import mcp_server as mcp_mod, sqlite3
        orig_mcp_state = mcp_mod.STATE_DIR
        orig_db_env = os.environ.get("GEMINI_APP_AGY_SUMMARIES_DB")
        b_state = rtd_p / "beacon_state"
        (b_state / "agy_sessions").mkdir(parents=True, exist_ok=True)
        now_b = time.time()
        (b_state / "agy_sessions" / "win-A.json").write_text(json.dumps({"conv_id": "win-A", "title": "🔄 项目A", "cwd": str(rtd_p / "app"), "ts": now_b - 60}), encoding="utf-8")
        (b_state / "agy_sessions" / "win-B.json").write_text(json.dumps({"conv_id": "win-B", "title": "🔄 项目B", "cwd": str(rtd_p / "app-v2"), "ts": now_b}), encoding="utf-8")
        (b_state / "agy_active_session.json").write_text(json.dumps({"conv_id": "win-B", "title": "🔄 项目B", "cwd": str(rtd_p / "app-v2"), "ts": now_b}), encoding="utf-8")
        mock_db = b_state / "mock_summaries.db"
        conn = sqlite3.connect(str(mock_db))
        conn.execute("CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, workspace_uris TEXT, nesting_depth INT, last_user_input_time REAL)")
        conn.execute("INSERT INTO conversation_summaries VALUES (?, ?, ?, 0, ?)", ("win-root", "BroadRoot", '["file:///"]', now_b + 10))
        conn.execute("INSERT INTO conversation_summaries VALUES (?, ?, ?, 0, ?)", ("win-db", "🔄 数据库项目", f'["file://{rtd_p / "db-proj"}"]', now_b))
        conn.commit()
        conn.close()
        mcp_mod.STATE_DIR = b_state
        os.environ["GEMINI_APP_AGY_SUMMARIES_DB"] = str(mock_db)
        try:
            sk_a, ttl_a = mcp_mod._resolve_antigravity_session(str(rtd_p / "app" / "sub"), "子模块")
            sk_b, ttl_b = mcp_mod._resolve_antigravity_session(str(rtd_p / "app-v2" / "sub"), "子模块")
            sk_db, ttl_db = mcp_mod._resolve_antigravity_session(str(rtd_p / "db-proj" / "pkg"), "子包")
            sk_none, _ = mcp_mod._resolve_antigravity_session(str(rtd_p / "unrelated"), "独立目录")
            assert sk_a == "agy:win-A" and ttl_a == "🔄 项目A", (sk_a, ttl_a)
            assert sk_b == "agy:win-B" and ttl_b == "🔄 项目B", (sk_b, ttl_b)
            assert sk_db == "agy:win-db" and ttl_db == "🔄 数据库项目", (sk_db, ttl_db)
            assert sk_none == "", f"Unrelated workspace must NOT hijack recent active window or broad '/' root: {sk_none}"
        finally:
            mcp_mod.STATE_DIR = orig_mcp_state
            if orig_db_env is None:
                os.environ.pop("GEMINI_APP_AGY_SUMMARIES_DB", None)
            else:
                os.environ["GEMINI_APP_AGY_SUMMARIES_DB"] = orig_db_env

        # End-to-end Grief-Swarm concurrency test: 2 simultaneous dispatches in same Antigravity window MUST serialize onto 1 Gemini conversation (0 extra windows!), and recreate cleanly if deleted
        ws_dir = rtd_p / "ws"
        ws_dir.mkdir(parents=True, exist_ok=True)
        brief1 = rtd_p / "b1.md"; brief1.write_text("Task 1\n", encoding="utf-8")
        brief2 = rtd_p / "b2.md"; brief2.write_text("Task 2\n", encoding="utf-8")
        brief3 = rtd_p / "b3.md"; brief3.write_text("Task 3 after user deleted chat\n", encoding="utf-8")
        p1_flag = rtd_p / "p1_entered_dispatch.flag"
        mock_state_file = rtd_p / "mock_helper_state.json"
        mock_state_file.write_text(json.dumps({"created_count": 0, "continued_count": 0, "deleted_cids": [], "renamed": {}}), encoding="utf-8")
        mock_helper = rtd_p / "mock-ax-helper"
        mock_helper.write_text(f"""#!/usr/bin/env python3
import fcntl, json, re, sys, time
from pathlib import Path

st_path = Path("{mock_state_file}")
lk_path = Path("{mock_state_file}.lock")
args = sys.argv[1:]
cmd = args[0] if args else ""
def get_arg(flag):
    return args[args.index(flag) + 1] if flag in args and args.index(flag) + 1 < len(args) else ""

with lk_path.open("a+") as lf:
    fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
    st = json.loads(st_path.read_text(encoding="utf-8"))
    if cmd == "resolve-mount":
        d = get_arg("--dir")
        out = {{"ok": True, "code": 0, "folder_mode": "exact", "mount_dir": "{ws_dir}", "connected_folders": ["{ws_dir}"], "active_user_alias": "u1"}}
    elif cmd == "check":
        out = {{"ok": True, "code": 0, "trusted": True, "gemini_running": True, "gemini_installed": True, "connected_folders": ["{ws_dir}"], "active_user_alias": "u1"}}
    elif cmd == "dispatch":
        st["created_count"] += 1
        cid = f"sidebar.conversation.c_bound_{{st['created_count']}}"
        prompt = get_arg("--prompt")
        m = re.search(r"\\.gemini-task/([^/\\s]+)/result\\.md", prompt)
        if not m:
            m = re.search(r"\\.gemini-task/([^/\\s]+)/brief\\.md", prompt)
        if m:
            res_p = Path("{ws_dir}") / ".gemini-task" / m.group(1) / "result.md"
            res_p.parent.mkdir(parents=True, exist_ok=True)
            Path("{p1_flag}").write_text("1", encoding="utf-8")
            # Hold busy briefly on first task so concurrent second task deterministically hits TOCTOU & busy queue!
            time.sleep(0.35)
            res_p.write_text("状态: ok\\nDONE\\n", encoding="utf-8")
        st_path.write_text(json.dumps(st), encoding="utf-8")
        out = {{"ok": True, "code": 0, "conv_id": cid, "mount_dir": "{ws_dir}", "active_user_alias": "u1", "dispatch_mode": "new_menu"}}
    elif cmd == "conv-status":
        cid = get_arg("--conv-id")
        gone = cid in st.get("deleted_cids", [])
        out = {{"ok": True, "code": 0, "conv_found": not gone, "in_progress": False, "needs_attention": False, "sidebar_desc": st.get("renamed", {{}}).get(cid, "stub")}}
    elif cmd == "continue-conv":
        cid = get_arg("--conv-id")
        if cid in st.get("deleted_cids", []):
            out = {{"ok": False, "code": 13, "conv_found": False, "continued": False, "error": "not found"}}
        else:
            st["continued_count"] += 1
            prompt = get_arg("--prompt")
            m = re.search(r"\\.gemini-task/([^/\\s]+)/result\\.md", prompt)
            if m:
                res_p = Path("{ws_dir}") / ".gemini-task" / m.group(1) / "result.md"
                res_p.parent.mkdir(parents=True, exist_ok=True)
                res_p.write_text("状态: ok\\ncontinued\\nDONE\\n", encoding="utf-8")
            st_path.write_text(json.dumps(st), encoding="utf-8")
            out = {{"ok": True, "code": 0, "conv_id": cid, "conv_found": True, "continued": True, "mount_dir": "{ws_dir}"}}
    elif cmd == "rename-conv":
        cid = get_arg("--conv-id")
        st.setdefault("renamed", {{}})[cid] = get_arg("--title")
        st_path.write_text(json.dumps(st), encoding="utf-8")
        out = {{"ok": True, "code": 0, "conv_id": cid, "renamed": True}}
    elif cmd == "list-sidebar":
        items = [
            {{"id": "sidebar.conversation.c_junk_0", "desc": "初始化后台会话槽位", "busy": False, "needs_attention": False}},
            {{"id": "sidebar.conversation.c_smoke_0", "desc": "快速系统冒烟测试", "busy": False, "needs_attention": False}},
            {{"id": "sidebar.conversation.c_bound_1", "desc": "初始化后台复用会话", "busy": False, "needs_attention": False}},
            {{"id": "sidebar.conversation.c_real_user", "desc": "制作 Helium 视频", "busy": False, "needs_attention": False}},
        ]
        items = [x for x in items if x["id"] not in st.get("deleted_cids", [])]
        out = {{"ok": True, "code": 0, "trusted": True, "gemini_running": True, "gemini_installed": True, "connected_folders": ["{ws_dir}"], "sidebar_ids": [x["id"] for x in items], "sidebar_items": items, "active_user_alias": "u1"}}
    elif cmd == "delete-conv":
        cid = get_arg("--conv-id")
        st.setdefault("deleted_cids", []).append(cid)
        st_path.write_text(json.dumps(st), encoding="utf-8")
        out = {{"ok": True, "code": 0, "conv_id": cid, "deleted": True}}
    else:
        out = {{"ok": True, "code": 0}}
print(json.dumps(out))
""", encoding="utf-8")
        mock_helper.chmod(0o755)

        e2e_state = rtd_p / "e2e_state"
        e2e_env = os.environ.copy()
        e2e_env["GEMINI_APP_RUN_STATE_DIR"] = str(e2e_state)
        e2e_env["GEMINI_APP_RUN_HELPER_BIN"] = str(mock_helper)
        cli_script = str(repo_dir / "core" / "gemini-app-run")

        # Fire Task 1 and wait deterministically for p1_flag so p1 is guaranteed first, then fire Task 2 concurrently!
        p1 = subprocess.Popen(["python3", cli_script, "--dir", str(ws_dir), "--brief", str(brief1), "--session-key", "agy:win-A", "--conv-title", "🔄 并发压测窗口"], env=e2e_env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        wait_f0 = time.monotonic()
        while not p1_flag.exists() and time.monotonic() - wait_f0 < 5.0:
            time.sleep(0.02)
        p2 = subprocess.Popen(["python3", cli_script, "--dir", str(ws_dir), "--brief", str(brief2), "--session-key", "agy:win-A", "--conv-title", "🔄 并发压测窗口 | 第二步"], env=e2e_env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        out1, err1 = p1.communicate(timeout=20)
        out2, err2 = p2.communicate(timeout=20)
        assert p1.returncode == 0 and p2.returncode == 0, (p1.returncode, err1, p2.returncode, err2)
        mst = json.loads(mock_state_file.read_text(encoding="utf-8"))
        assert mst["created_count"] == 1 and mst["continued_count"] == 1, f"Expected 1 window created + 1 continued on same window, got {mst}"
        assert mst["renamed"]["sidebar.conversation.c_bound_1"] == "🔄 并发压测窗口 | 第二步", mst["renamed"]

        # Test clean-junk: must delete c_junk_0 & c_smoke_0, NEVER delete bound c_bound_1 or user chat c_real_user!
        cj = subprocess.run(["python3", cli_script, "clean-junk", "--repair-titles", "--json"], env=e2e_env, capture_output=True, text=True, check=True)
        cj_data = json.loads(cj.stdout)
        del_ids = sorted(x["id"] for x in cj_data["deleted"])
        assert del_ids == ["sidebar.conversation.c_junk_0", "sidebar.conversation.c_smoke_0"], cj_data

        # Simulate user manually deleting c_bound_1 in Gemini.app -> Task 3 in agy:win-A must self-heal and create c_bound_2!
        mst = json.loads(mock_state_file.read_text(encoding="utf-8"))
        mst["deleted_cids"].append("sidebar.conversation.c_bound_1")
        mock_state_file.write_text(json.dumps(mst), encoding="utf-8")
        r3 = subprocess.run(["python3", cli_script, "--dir", str(ws_dir), "--brief", str(brief3), "--session-key", "agy:win-A", "--conv-title", "✅ 自愈重建窗口"], env=e2e_env, capture_output=True, text=True)
        assert r3.returncode == 0, (r3.returncode, r3.stderr)
        mst2 = json.loads(mock_state_file.read_text(encoding="utf-8"))
        assert mst2["created_count"] == 2 and mst2["renamed"]["sidebar.conversation.c_bound_2"] == "✅ 自愈重建窗口", mst2

        # Verify automatic summary handover + same-title inheritance on 2x latency doubling & timeout!
        res_sample = rtd_p / "sample_res.md"
        res_sample.write_text("状态: ok\n完成接口鉴权改造与单测\nDONE\n", encoding="utf-8")
        ga_run.upsert_session_binding("agy:roll-1", str(ws_dir), "u1", "sidebar.conversation.c_slow_1", desired_title="🔄 鉴权模块 | 压测调优", synced_title="🔄 鉴权模块 | 压测调优", inc_turn=True)
        b_t1 = ga_run.record_session_turn_outcome("agy:roll-1", str(ws_dir), "u1", conv_id="sidebar.conversation.c_slow_1", task_id="t1", outcome="done", elapsed_sec=18.0, result_path=res_sample)
        assert b_t1["rollover_needed"] is False and b_t1["baseline_elapsed_sec"] == 18.0, b_t1
        b_t2 = ga_run.record_session_turn_outcome("agy:roll-1", str(ws_dir), "u1", conv_id="sidebar.conversation.c_slow_1", task_id="t2", outcome="done", elapsed_sec=42.0, result_path=res_sample)
        assert b_t2["rollover_needed"] is True and "耗时翻倍" in b_t2["rollover_reason"], b_t2

        # Also verify timeout immediately flags rollover_needed
        ga_run.upsert_session_binding("agy:roll-to", str(ws_dir), "u1", "sidebar.conversation.c_to_1", desired_title="🔄 超时换窗测试", inc_turn=True)
        b_to = ga_run.record_session_turn_outcome("agy:roll-to", str(ws_dir), "u1", conv_id="sidebar.conversation.c_to_1", task_id="t_to", outcome="timeout", elapsed_sec=900.0)
        assert b_to["rollover_needed"] is True and "超时" in b_to["rollover_reason"], b_to

        # End-to-end CLI rollover test: c_bound_2 in agy:win-A flagged with latency doubling -> next run WITHOUT --conv-title must open c_bound_3, inject carryover summary into brief.md, and inherit exact title "✅ 自愈重建窗口"!
        e2e_sb_file = e2e_state / "session_bindings.json"
        e2e_sb = json.loads(e2e_sb_file.read_text(encoding="utf-8"))
        for _k, _v in e2e_sb.get("bindings", {}).items():
            if _v.get("session_key") == "agy:win-A":
                _v["rollover_needed"] = True
                _v["rollover_reason"] = "单窗耗时翻倍(65.0s vs 基线22.0s)"
                _v["recent_summaries"] = [{"task_id": "20261221-01", "conv_id": "sidebar.conversation.c_bound_2", "outcome": "done", "elapsed_sec": 65.0, "result_path": "/tmp/r1.md", "summary": "已完成前序核心状态机重构"}]
        e2e_sb_file.write_text(json.dumps(e2e_sb, ensure_ascii=False, indent=2), encoding="utf-8")
        brief4 = rtd_p / "b4.md"; brief4.write_text("Execute Phase 4 cleanly\n", encoding="utf-8")
        r4 = subprocess.run(["python3", cli_script, "--dir", str(ws_dir), "--brief", str(brief4), "--session-key", "agy:win-A"], env=e2e_env, capture_output=True, text=True)
        assert r4.returncode == 0, (r4.returncode, r4.stderr)
        r4_res_path = Path(r4.stdout.strip())
        r4_brief_copy = (r4_res_path.parent / "brief.md").read_text(encoding="utf-8")
        assert "【同项目前序窗口自动结转摘要】" in r4_brief_copy and "已完成前序核心状态机重构" in r4_brief_copy and "Execute Phase 4 cleanly" in r4_brief_copy, r4_brief_copy
        mst3 = json.loads(mock_state_file.read_text(encoding="utf-8"))
        assert mst3["created_count"] == 3 and mst3["renamed"]["sidebar.conversation.c_bound_3"] == "✅ 自愈重建窗口", mst3
        e2e_sb_after = json.loads(e2e_sb_file.read_text(encoding="utf-8"))
        win_a_after = [v for v in e2e_sb_after["bindings"].values() if v.get("session_key") == "agy:win-A"][0]
        assert win_a_after["conv_id"] == "sidebar.conversation.c_bound_3" and win_a_after["turns"] == 1 and win_a_after["rollover_needed"] is False and win_a_after["rollover_count"] == 1, win_a_after

        print("1-TASK-1-SHEET, RETIRED-5 GC, SMART BACKUP POLL & 1:1 SESSION AFFINITY + SUMMARY ROLLOVER TESTS PASSED!")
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
    ("local_username", re.compile("kanshan" + "28", re.I)),
    ("private_volume", re.compile("/Volumes/" + "work/" + "antigravity", re.I)),
    ("private_folder", re.compile("前沿" + "ai")),
    ("private_script", re.compile(r"vault-cli" + r"\.mjs")),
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
