#!/usr/bin/env bash
# Antigravity Turbo — 一键无损自动化安装器（支持幂等重跑、自动备份、全脱敏通用路径）
# 用法:
#   bash install.sh [--mode aggressive|balanced|off] [--lang zh|en] [--slots 4] [--no-rules] [--skip-compile] [--home <DIR>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_HOME="${HOME}"
ROUTER_MODE="aggressive"
SIDEBAR_LANG="zh"
POOL_SLOTS="4"
INSTALL_RULES=1
SKIP_COMPILE=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode) ROUTER_MODE="${2:-aggressive}"; shift 2 ;;
    --lang) SIDEBAR_LANG="${2:-zh}"; shift 2 ;;
    --slots) POOL_SLOTS="${2:-4}"; shift 2 ;;
    --no-rules) INSTALL_RULES=0; shift ;;
    --skip-compile) SKIP_COMPILE=1; shift ;;
    --home) TARGET_HOME="${2:-$HOME}"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

TURBO_HOME="$TARGET_HOME/.local/share/antigravity-turbo"
BIN_DIR="$TARGET_HOME/.local/bin"
GEMINI_DIR="$TARGET_HOME/.gemini"
CONFIG_DIR="$GEMINI_DIR/config"
PLUGIN_DIR="$CONFIG_DIR/plugins/ga-auto-router"
SKILL_DIR="$TARGET_HOME/.agents/skills/gemini-app"
SCRATCH_DIR="$GEMINI_DIR/antigravity/scratch"
TS="$(date +%Y%m%d-%H%M%S)"

echo "⚡ 开始安装 Antigravity Turbo → $TURBO_HOME"

mkdir -p "$TURBO_HOME"/{core,plugin/ga-auto-router,tools/conv-cli,prompts,skills/gemini-app,templates/ga-brain} \
         "$BIN_DIR" "$CONFIG_DIR/plugins" "$PLUGIN_DIR" "$SKILL_DIR" "$SCRATCH_DIR"

# 1. 复制核心引擎、模板与冒烟/更新工具
cp "$SCRIPT_DIR/VERSION" "$TURBO_HOME/VERSION"
cp "$SCRIPT_DIR/core/gemini-app-run" "$TURBO_HOME/core/gemini-app-run"
cp "$SCRIPT_DIR/core/ax_helper.swift" "$TURBO_HOME/core/ax_helper.swift"
cp "$SCRIPT_DIR/core/platform_utils.py" "$TURBO_HOME/core/platform_utils.py"
cp "$SCRIPT_DIR/core/daemon_client.py" "$TURBO_HOME/core/daemon_client.py"
cp "$SCRIPT_DIR/core/cache_cleaner.py" "$TURBO_HOME/core/cache_cleaner.py"
cp "$SCRIPT_DIR/core/auto_heal.py" "$TURBO_HOME/core/auto_heal.py"
cp "$SCRIPT_DIR/core/configure_gemini_prefs.py" "$TURBO_HOME/core/configure_gemini_prefs.py"
cp "$SCRIPT_DIR/core/run_status.py" "$TURBO_HOME/core/run_status.py"
cp "$SCRIPT_DIR/core/mcp_server.py" "$TURBO_HOME/core/mcp_server.py"
cp "$SCRIPT_DIR/ag-turbo" "$TURBO_HOME/ag-turbo"
cp "$SCRIPT_DIR/doctor.sh" "$TURBO_HOME/doctor.sh"
cp "$SCRIPT_DIR/uninstall.sh" "$TURBO_HOME/uninstall.sh"
cp "$SCRIPT_DIR/tools/conv-cli/conv-cli.mjs" "$TURBO_HOME/tools/conv-cli/conv-cli.mjs"
cp "$SCRIPT_DIR/tools/smoke_test.py" "$TURBO_HOME/tools/smoke_test.py"
cp "$SCRIPT_DIR/tools/update-check.mjs" "$TURBO_HOME/tools/update-check.mjs"
cp "$SCRIPT_DIR/prompts/"*.md "$TURBO_HOME/prompts/"
if [ -d "$SCRIPT_DIR/templates/ga-brain" ]; then
  cp "$SCRIPT_DIR/templates/ga-brain/"*.md "$TURBO_HOME/templates/ga-brain/"
fi
cp "$SCRIPT_DIR/skills/gemini-app/SKILL.md" "$TURBO_HOME/skills/gemini-app/SKILL.md"
cp "$SCRIPT_DIR/skills/gemini-app/SKILL.md" "$SKILL_DIR/SKILL.md"

chmod +x "$TURBO_HOME/core/gemini-app-run" "$TURBO_HOME/core/mcp_server.py" \
         "$TURBO_HOME/core/cache_cleaner.py" "$TURBO_HOME/core/auto_heal.py" \
         "$TURBO_HOME/core/configure_gemini_prefs.py" \
         "$TURBO_HOME/ag-turbo" "$TURBO_HOME/doctor.sh" "$TURBO_HOME/uninstall.sh" \
         "$TURBO_HOME/tools/conv-cli/conv-cli.mjs" "$TURBO_HOME/tools/smoke_test.py" \
         "$TURBO_HOME/tools/update-check.mjs"

# 2. 本机编译 gemini-ax-helper（免 Gatekeeper 隔离弹窗）
if [ "$SKIP_COMPILE" -eq 0 ]; then
  if command -v swiftc >/dev/null 2>&1; then
    echo "🔨 正在使用本机 swiftc 编译原生辅助助手 gemini-ax-helper ..."
    TMP_BIN="$TURBO_HOME/core/.gemini-ax-helper.tmp.$$"
    swiftc -O -framework Cocoa -framework ApplicationServices \
      "$TURBO_HOME/core/ax_helper.swift" -o "$TMP_BIN"
    chmod +x "$TMP_BIN"
    mv "$TMP_BIN" "$TURBO_HOME/core/gemini-ax-helper"
    echo "✅ gemini-ax-helper 编译完成"
  else
    echo "⚠️  未检测到 swiftc（请安装 Xcode Command Line Tools: xcode-select --install），跳过编译。"
  fi
fi

# 3. 写入命令软链
ln -sf "$TURBO_HOME/ag-turbo" "$BIN_DIR/ag-turbo"
ln -sf "$TURBO_HOME/core/gemini-app-run" "$BIN_DIR/gemini-app-run"
ln -sf "$TURBO_HOME/core/gemini-app-run" "$BIN_DIR/geminidock"

# 4. 安装 ga-auto-router PreInvocation 插件（附带 VERSION 与静默更新检查脚本）
cp "$SCRIPT_DIR/plugin/ga-auto-router/plugin.json" "$PLUGIN_DIR/plugin.json"
cp "$SCRIPT_DIR/plugin/ga-auto-router/hooks.json" "$PLUGIN_DIR/hooks.json"
cp "$SCRIPT_DIR/plugin/ga-auto-router/hook.sh" "$PLUGIN_DIR/hook.sh"
cp "$SCRIPT_DIR/plugin/ga-auto-router/hook.mjs" "$PLUGIN_DIR/hook.mjs"
cp "$SCRIPT_DIR/VERSION" "$PLUGIN_DIR/VERSION"
cp "$SCRIPT_DIR/tools/update-check.mjs" "$PLUGIN_DIR/update-check.mjs"
chmod +x "$PLUGIN_DIR/hook.sh" "$PLUGIN_DIR/hook.mjs" "$PLUGIN_DIR/update-check.mjs"

# 记录安装来源元数据（供 ag-turbo update 自动定位本地仓库）
python3 - "$TURBO_HOME/install-meta.json" "$SCRIPT_DIR" "$TURBO_HOME/VERSION" <<'PY'
import datetime, json, sys
from pathlib import Path
meta_path = Path(sys.argv[1])
src_dir = Path(sys.argv[2]).resolve()
ver = Path(sys.argv[3]).read_text(encoding="utf-8").strip() if Path(sys.argv[3]).is_file() else "unknown"
data = {
    "version": ver,
    "repoDir": str(src_dir) if (src_dir / ".git").exists() else "",
    "installedAt": datetime.datetime.now().isoformat(timespec="seconds"),
}
meta_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY

# 5. 初始化双核路由器与双语会话偏好（仅在尚未配置时写入默认值）
python3 - "$SCRATCH_DIR" "$ROUTER_MODE" "$SIDEBAR_LANG" <<'PY'
import datetime, json, sys
from pathlib import Path

scratch = Path(sys.argv[1])
mode = sys.argv[2]
lang = sys.argv[3]
now = datetime.datetime.now().isoformat(timespec="seconds")

rcfg = scratch / "ga-router-config.json"
if not rcfg.exists():
    rcfg.write_text(json.dumps({"mode": mode, "highContextTokens": 60000, "updatedAt": now}, indent=2) + "\n", encoding="utf-8")

ccfg = scratch / "conv-cli-config.json"
if not ccfg.exists():
    ccfg.write_text(json.dumps({"lang": lang, "updatedAt": now}, indent=2) + "\n", encoding="utf-8")
PY

# 6. 无损合并 mcp_config.json 与 config.json（自动留 .bak 备份）
python3 - "$CONFIG_DIR/mcp_config.json" "$CONFIG_DIR/config.json" "$TURBO_HOME/core/mcp_server.py" "$BIN_DIR" "$POOL_SLOTS" "$TS" <<'PY'
import json, shutil, sys
from pathlib import Path

mcp_path = Path(sys.argv[1])
cfg_path = Path(sys.argv[2])
mcp_server = sys.argv[3]
bin_dir = sys.argv[4]
slots = sys.argv[5]
ts = sys.argv[6]

# 6a. mcp_config.json
mcp_data = {"mcpServers": {}}
if mcp_path.is_file():
    shutil.copy2(mcp_path, mcp_path.with_name(f"mcp_config.json.bak.{ts}"))
    try:
        mcp_data = json.loads(mcp_path.read_text(encoding="utf-8"))
    except Exception:
        mcp_data = {"mcpServers": {}}
mcp_data.setdefault("mcpServers", {})
mcp_data["mcpServers"]["gemini-app"] = {
    "command": "/usr/bin/python3",
    "args": [mcp_server],
    "env": {
        "PATH": f"/opt/homebrew/bin:/usr/local/bin:{bin_dir}:/usr/bin:/bin:/usr/sbin:/sbin",
        "GEMINI_APP_RUN_MAX_IDLE_PER_MOUNT": str(slots),
    },
}
mcp_path.write_text(json.dumps(mcp_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

# 6b. config.json (enable ga-auto-router plugin)
cfg_data = {}
if cfg_path.is_file():
    shutil.copy2(cfg_path, cfg_path.with_name(f"config.json.bak.{ts}"))
    try:
        cfg_data = json.loads(cfg_path.read_text(encoding="utf-8"))
    except Exception:
        cfg_data = {}
cfg_data.setdefault("plugins", {})
cfg_data["plugins"]["ga-auto-router"] = {"enabled": True}
cfg_path.write_text(json.dumps(cfg_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
echo "✅ 已无损写入 MCP 与 ga-auto-router 插件配置（原文件已自动备份 .bak）"

# 7. 无损标记块注入反重力增效规则（可选）
if [ "$INSTALL_RULES" -eq 1 ]; then
  RULES_SRC="$TURBO_HOME/prompts/antigravity-boost-rules.md"
  if [ "$SIDEBAR_LANG" = "en" ] && [ -f "$TURBO_HOME/prompts/antigravity-boost-rules.en.md" ]; then
    RULES_SRC="$TURBO_HOME/prompts/antigravity-boost-rules.en.md"
  fi
  python3 - "$GEMINI_DIR/GEMINI.md" "$RULES_SRC" "$TS" <<'PY'
import re, shutil, sys
from pathlib import Path

target = Path(sys.argv[1])
src = Path(sys.argv[2])
ts = sys.argv[3]

BEGIN = "<!-- BEGIN ANTIGRAVITY-TURBO -->"
END = "<!-- END ANTIGRAVITY-TURBO -->"
block = f"{BEGIN}\n{src.read_text(encoding='utf-8').strip()}\n{END}\n"

existing = ""
if target.is_file():
    shutil.copy2(target, target.with_name(f"GEMINI.md.bak.{ts}"))
    existing = target.read_text(encoding="utf-8")

pattern = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END) + r"\n?", re.DOTALL)
if pattern.search(existing):
    updated = pattern.sub(block, existing, count=1)
else:
    sep = "\n\n" if existing.strip() else ""
    updated = existing.rstrip() + sep + block

target.parent.mkdir(parents=True, exist_ok=True)
target.write_text(updated, encoding="utf-8")
PY
  echo "✅ 已以标记块方式无损注入反重力增效规则到 $GEMINI_DIR/GEMINI.md（绝不覆盖你的原有规则）"
fi

# 8. PATH 提醒
case ":${PATH:-}:" in
  *":$BIN_DIR:"*) ;;
  *)
    echo "ℹ️  提示：请确保 $BIN_DIR 在你的 PATH 中（可在 ~/.zshrc 添加：export PATH=\"\$HOME/.local/bin:\$PATH\"）"
    ;;
esac

echo ""
echo "🎉 Antigravity Turbo 自动化部分安装完成！"
if [ "$TARGET_HOME" = "$HOME" ] && [ "$(uname -s)" = "Darwin" ]; then
  python3 "$TURBO_HOME/core/configure_gemini_prefs.py" || true
fi
echo "💡 小贴士：若工作目录放在副卷/外置盘（如 /Volumes/...）或文件较多，Gemini 桌面端会弹「Backup can't be completed」。"
echo "   建议在 Gemini 桌面端「设置 → Files and folders」里关闭「备份失败时发出提醒」（可保留「使用按需文件备份」开启），以免任务被打断。"
if [ "$TARGET_HOME" = "$HOME" ]; then
  echo ""
  bash "$TURBO_HOME/doctor.sh" || true
  echo ""
  python3 "$TURBO_HOME/tools/smoke_test.py" || true
fi
