#!/usr/bin/env bash
# Antigravity Turbo — 环境与权限机械体检器
# 支持:
#   bash doctor.sh                 人类可读体检报告
#   bash doctor.sh --json          供 AI 自动解析的 JSON 报告（精确列出还差哪几步人工点击）
#   bash doctor.sh --open-settings 自动打开 macOS 辅助功能设置并在 Finder 中高亮 gemini-ax-helper

set -euo pipefail

JSON_MODE=0
OPEN_SETTINGS=0
for arg in "$@"; do
  case "$arg" in
    --json) JSON_MODE=1 ;;
    --open-settings) OPEN_SETTINGS=1 ;;
  esac
done

HOME_DIR="${HOME}"
TURBO_HOME="${AG_TURBO_HOME:-$HOME_DIR/.local/share/antigravity-turbo}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$TURBO_HOME/core/gemini-app-run" ]; then
  BASE_DIR="$TURBO_HOME"
else
  BASE_DIR="$SCRIPT_DIR"
fi

HELPER_BIN="$BASE_DIR/core/gemini-ax-helper"
GA_CLI="$BASE_DIR/core/gemini-app-run"

if [ "$OPEN_SETTINGS" -eq 1 ]; then
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" >/dev/null 2>&1 || true
  if [ -f "$HELPER_BIN" ]; then
    open -R "$HELPER_BIN" >/dev/null 2>&1 || true
  fi
  [ "$JSON_MODE" -eq 0 ] && echo "✅ 已自动打开 macOS「辅助功能」设置页并在 Finder 高亮 gemini-ax-helper。"
fi

python3 - "$BASE_DIR" "$HOME_DIR" "$JSON_MODE" <<'PY'
import json, os, platform, shutil, subprocess, sys
from pathlib import Path

base_dir = Path(sys.argv[1])
home_dir = Path(sys.argv[2])
json_mode = sys.argv[3] == "1"

arch = platform.machine()
mac_ver = platform.mac_ver()[0] or "unknown"
mac_major = int(mac_ver.split(".")[0]) if mac_ver.split(".")[0].isdigit() else 0

gemini_app_exists = Path("/Applications/Gemini.app").exists()
gemini_app_running = subprocess.run(["pgrep", "-x", "Gemini"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
node_bin = shutil.which("node") or ""
swiftc_bin = shutil.which("swiftc") or ""
helper_bin = base_dir / "core" / "gemini-ax-helper"
ga_cli = base_dir / "core" / "gemini-app-run"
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

ax_ok = False
connected_folders = []
pool_slots = 0
check_msg = ""

if ga_cli.is_file() and helper_bin.is_file() and gemini_app_exists:
    try:
        res = subprocess.run([str(ga_cli), "resolve-mount", "--dir", str(home_dir), "--json"], capture_output=True, text=True, timeout=15)
        raw = (res.stdout or "").strip()
        if raw.startswith("{"):
            d = json.loads(raw)
            connected_folders = d.get("connected_folders") or []
            ax_ok = d.get("code") != 10
            check_msg = d.get("message") or ""
        else:
            check_msg = (res.stderr or raw).strip()
            ax_ok = res.returncode != 10
    except Exception as exc:
        check_msg = str(exc)

pool_file = Path(os.environ.get("GEMINI_APP_RUN_STATE_DIR", "/tmp/gemini-app-run-state")) / "conv_pool.json"
state_dir_path = pool_file.parent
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
if arch != "arm64":
    manual_steps.append({"id": "arch", "title": "硬件架构不兼容", "detail": f"当前为 {arch}，/Applications/Gemini.app 原生任务模式仅支持 Apple Silicon (arm64)。"})
if mac_major and mac_major < 15:
    manual_steps.append({"id": "macos", "title": "系统版本过低", "detail": f"当前 macOS {mac_ver}，官方 Gemini.app 要求 macOS 15 (Sequoia)+。"})
if not gemini_app_exists:
    manual_steps.append({"id": "install_gemini_app", "title": "安装 Google 官方 Gemini 桌面版", "detail": "请先安装并登录 /Applications/Gemini.app，并确认账号具备「任务 / Task」模式。"})
if gemini_app_exists and not ax_ok:
    manual_steps.append({
        "id": "accessibility_permission",
        "title": "授予 macOS 辅助功能权限（只需点一次）",
        "detail": f"打开「系统设置 → 隐私与安全性 → 辅助功能」，添加并开启：{helper_bin} 以及 /Applications/Antigravity.app（可运行 ag-turbo doctor --open-settings 自动弹出窗口）。",
    })
if gemini_app_exists and ax_ok and len(connected_folders) == 0:
    manual_steps.append({
        "id": "connect_folder",
        "title": "在 Gemini App 里关联你的顶层工作目录（只需点一次）",
        "detail": "打开 Gemini.app → 设置 → 任务 → 关联的文件夹，添加你的顶层工作目录（如 ~/work 或你的项目总盘），下面所有子项目都会自动命中。",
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
    "ready": len(manual_steps) == 0 and mcp_ok and plugin_dir.is_dir() and plugin_enabled and pool_slots > 0,
    "checks": {
        "arch_arm64": arch == "arm64",
        "macos_version": mac_ver,
        "node_installed": bool(node_bin),
        "swiftc_installed": bool(swiftc_bin),
        "gemini_app_installed": gemini_app_exists,
        "gemini_app_running": gemini_app_running,
        "helper_compiled": helper_bin.is_file(),
        "accessibility_granted": ax_ok,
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
        "请先完成 manual_steps_needed 中的人工开关，再运行 ag-turbo pool 4 预热 4 槽。"
        if manual_steps
        else (
            "运行 ag-turbo pool 4 预热 4 个并发槽位，然后按 Cmd+Q 重启 Antigravity 即可全自动生效。"
            if pool_slots < 4
            else "全部就绪！按 Cmd+Q 重启 Antigravity（若刚安装）即可体验免 /ga 双核自动调度与双语左侧看板。"
        )
    ),
    "note": check_msg,
}

if json_mode:
    print(json.dumps(report, ensure_ascii=False, indent=2))
    sys.exit(0)

c = report["checks"]
mark = lambda ok: "✅" if ok else "❌"
print(f"=== ⚡ Antigravity Turbo v{local_version} 环境体检 ===")
if update_available:
    print(f"🔔 发现新版本 v{latest_version}（运行 `ag-turbo update` 或对 Antigravity 说「帮我更新并跑冒烟测试」一键升级自愈）")
print(f"{mark(c['arch_arm64'])} 芯片架构: {arch} | macOS {mac_ver}")
print(f"{mark(c['node_installed'])} Node.js | {mark(c['swiftc_installed'])} swiftc | {mark(c['helper_compiled'])} gemini-ax-helper")
print(f"{mark(c['gemini_app_installed'])} Gemini.app 已安装 | {mark(c['gemini_app_running'])} 运行中")
print(f"{mark(c['accessibility_granted'])} macOS 辅助功能权限")
print(f"{mark(len(c['connected_folders']) > 0)} 已关联父目录: {c['connected_folders'] or '无'}")
print(f"{mark(c['pool_slots'] > 0)} 后台并发槽位: {c['pool_slots']} 槽")
print(f"{mark(c['mcp_configured'])} 异步双核 MCP | {mark(c['router_plugin_installed'])} 自动分诊插件 | {mark(c['watchdog_stop_hook'])} Watchdog 漏跑监测 | {mark(c['mount_files_under_100k'])} 挂载缓存<100k | {mark(c['anti_recursion_clean'])} 防套娃隔离")

if manual_steps:
    print("\n⚠️  仅剩以下必须由你手动点击的步骤：")
    for idx, st in enumerate(manual_steps, 1):
        print(f"  {idx}. {st['title']}\n     {st['detail']}")
else:
    print(f"\n🎉 {report['next_auto_action']}")
PY
