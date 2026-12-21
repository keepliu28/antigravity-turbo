#!/usr/bin/env python3
"""
Antigravity Turbo — Cross-Platform Smoke Test & Self-Healing Verifier (macOS + Windows)

Layer 1 (Default, Offline, ~1-2s, 0 quota):
  1. Installed layout & VERSION integrity
  2. MCP Server v2.1 JSON-RPC handshake + profile + .ga-brain upward discovery + UTF-8 check
  3. ga-auto-router PreInvocation Hook live stdin check (Tier A / B-image / C + fail-open)
  4. conv-cli multi-stage breadcrumb & bilingual config health
  5. Platform native driver check (macOS swiftc/ax-helper | Windows csc.exe/uia-helper + platform_utils)
  6. Config & anti-recursion guard (mcp_config.json, config.json, SKILL.md, no ~/.gemini/config/skills/gemini-app)
  7. .ga-brain shared taste brain check (auto-seed from templates/ga-brain/ when --fix is enabled)

Layer 2 (Optional, --live):
  Dispatches a minimal real task through gemini-app-run to verify end-to-end
  Antigravity -> Native Driver -> Gemini App -> Local Disk Writeback round-trip,
  then cleans up the temporary stamp file automatically.
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

IS_WIN = sys.platform == "win32"
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0) if IS_WIN else 0


def _run(cmd: list[str], *, input_text: str | None = None, env: dict[str, str] | None = None, timeout: int = 15, cwd: str | None = None) -> subprocess.CompletedProcess[str]:
    merged_env = os.environ.copy()
    if env:
        merged_env.update(env)
    merged_env.setdefault("PYTHONUTF8", "1")
    merged_env.setdefault("PYTHONIOENCODING", "utf-8")
    return subprocess.run(
        cmd,
        input=input_text,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
        env=merged_env,
        cwd=cwd,
        creationflags=CREATE_NO_WINDOW,
    )


def _find_base_dir(script_path: Path, home_dir: Path, override: str | None) -> Path:
    if override:
        return Path(override).expanduser().resolve()
    env_home = os.environ.get("AG_TURBO_HOME")
    if env_home and (Path(env_home) / "core" / "mcp_server.py").is_file():
        return Path(env_home).resolve()
    if IS_WIN:
        local_app = Path(os.environ.get("LOCALAPPDATA") or (home_dir / "AppData" / "Local"))
        cand = local_app / "antigravity-turbo"
        if (cand / "core" / "mcp_server.py").is_file():
            return cand
    cand_unix = home_dir / ".local" / "share" / "antigravity-turbo"
    if (cand_unix / "core" / "mcp_server.py").is_file():
        return cand_unix
    # Fallback to repo root containing tools/smoke_test.py
    return script_path.resolve().parent.parent


def _find_brain_upward(start_dir: Path) -> Path | None:
    try:
        cur = start_dir.resolve()
    except Exception:
        cur = start_dir
    for p in [cur, *cur.parents]:
        cand = p / ".ga-brain"
        if cand.is_dir():
            return cand
    return None


def _seed_ga_brain(base_dir: Path, target_dir: Path) -> list[str]:
    tpl_dir = base_dir / "templates" / "ga-brain"
    if not tpl_dir.is_dir():
        return []
    dest = target_dir / ".ga-brain"
    dest.mkdir(parents=True, exist_ok=True)
    copied: list[str] = []
    for src in sorted(tpl_dir.glob("*.md")):
        dst = dest / src.name
        if not dst.exists():
            shutil.copy2(src, dst)
            copied.append(src.name)
    return copied


def _auto_recompile_helper(base_dir: Path) -> tuple[bool, str]:
    core_dir = base_dir / "core"
    if IS_WIN:
        src = core_dir / "uia_helper.cs"
        out = core_dir / "gemini-uia-helper.exe"
        if not src.is_file():
            return False, f"Missing source {src}"
        win_dir = Path(os.environ.get("WINDIR", r"C:\Windows"))
        fw_dir = None
        for cand in (
            win_dir / "Microsoft.NET" / "Framework64" / "v4.0.30319",
            win_dir / "Microsoft.NET" / "Framework" / "v4.0.30319",
        ):
            if (cand / "csc.exe").is_file() and (cand / "WPF" / "UIAutomationClient.dll").is_file():
                fw_dir = cand
                break
        if not fw_dir:
            return False, "Built-in .NET Framework csc.exe / UIAutomationClient.dll not found"
        tmp = core_dir / f".gemini-uia-helper.tmp.{os.getpid()}.exe"
        wpf = fw_dir / "WPF"
        cmd = [
            str(fw_dir / "csc.exe"),
            "/nologo",
            "/optimize+",
            "/platform:anycpu",
            "/target:exe",
            "/utf8output",
            f"/r:{wpf / 'UIAutomationClient.dll'}",
            f"/r:{wpf / 'UIAutomationTypes.dll'}",
            f"/r:{wpf / 'WindowsBase.dll'}",
            "/r:System.Windows.Forms.dll",
            "/r:System.Web.Extensions.dll",
            f"/out:{tmp}",
            str(src),
        ]
        res = _run(cmd, timeout=45)
        if res.returncode != 0:
            tmp.unlink(missing_ok=True)
            return False, (res.stdout + "\n" + res.stderr).strip()[:400]
        shutil.move(str(tmp), str(out))
        return True, f"Recompiled {out}"
    else:
        src = core_dir / "ax_helper.swift"
        out = core_dir / "gemini-ax-helper"
        if not src.is_file():
            return False, f"Missing source {src}"
        swiftc = shutil.which("swiftc")
        if not swiftc:
            return False, "swiftc not found (install Xcode Command Line Tools: xcode-select --install)"
        tmp = core_dir / f".gemini-ax-helper.tmp.{os.getpid()}"
        res = _run(
            [swiftc, "-O", "-framework", "Cocoa", "-framework", "ApplicationServices", str(src), "-o", str(tmp)],
            timeout=60,
        )
        if res.returncode != 0:
            tmp.unlink(missing_ok=True)
            return False, (res.stdout + "\n" + res.stderr).strip()[:400]
        tmp.chmod(0o755)
        shutil.move(str(tmp), str(out))
        return True, f"Recompiled {out}"


def check_layout_and_version(base_dir: Path) -> dict[str, Any]:
    ver_file = base_dir / "VERSION"
    version = ver_file.read_text(encoding="utf-8").strip() if ver_file.is_file() else "unknown"
    required = [
        "core/mcp_server.py",
        "core/gemini-app-run",
        "core/platform_utils.py",
        "core/cache_cleaner.py",
        "core/auto_heal.py",
        "core/run_status.py",
        "tools/conv-cli/conv-cli.mjs",
        "skills/gemini-app/SKILL.md",
    ]
    missing = [rel for rel in required if not (base_dir / rel).is_file()]
    ok = len(missing) == 0
    return {
        "id": "layout_version",
        "name": "核心文件与版本完整性",
        "status": "pass" if ok else "fail",
        "blocking": True,
        "detail": f"v{version} @ {base_dir}" if ok else f"缺少核心文件: {', '.join(missing)}",
        "hint": "" if ok else "重新运行 install.sh (macOS) 或 install.ps1 (Windows) 补齐核心文件。",
    }


def check_mcp_v21(base_dir: Path) -> dict[str, Any]:
    mcp_server = base_dir / "core" / "mcp_server.py"
    if not mcp_server.is_file():
        return {
            "id": "mcp_protocol",
            "name": "MCP v2.1 异步协议与 .ga-brain 注入",
            "status": "fail",
            "blocking": True,
            "detail": f"未找到 {mcp_server}",
            "hint": "运行 ag-turbo update 或重新执行安装脚本。",
        }

    try:
        with tempfile.TemporaryDirectory() as td:
            td_path = Path(td)
            fake_cli = td_path / "fake-gemini-app-run"
            result_file = td_path / "result.md"
            stats_file = td_path / "stats.jsonl"
            state_dir = td_path / "state"
            fake_cli.write_text(
                f"import sys\n"
                f"from pathlib import Path\n"
                f"brief_idx = sys.argv.index('--brief') + 1\n"
                f"brief_text = Path(sys.argv[brief_idx]).read_text(encoding='utf-8')\n"
                f"Path({str(result_file)!r}).write_text('状态: ok\\n' + brief_text.splitlines()[0] + '\\n', encoding='utf-8')\n"
                f"print({str(result_file)!r})\n",
                encoding="utf-8",
            )
            if not IS_WIN:
                fake_cli.chmod(0o755)
                # Prepend python shebang for POSIX direct execution
                fake_cli.write_text("#!/usr/bin/env python3\n" + fake_cli.read_text(encoding="utf-8"), encoding="utf-8")
                fake_cli.chmod(0o755)

            brain_dir = td_path / ".ga-brain"
            brain_dir.mkdir(parents=True, exist_ok=True)
            (brain_dir / "TASTE-IMAGE.md").write_text("# Smoke Taste\n", encoding="utf-8")
            (brain_dir / "PROTOCOL.md").write_text("# Smoke Protocol\n", encoding="utf-8")
            sub_dir = td_path / "sub" / "demo"
            sub_dir.mkdir(parents=True, exist_ok=True)

            env = os.environ.copy()
            env["GEMINI_APP_RUN_BIN"] = str(fake_cli)
            env["GEMINI_APP_RUN_STATE_DIR"] = str(state_dir)
            env["GA_ROUTER_STATS_FILE"] = str(stats_file)
            env["PYTHONUTF8"] = "1"
            env["PYTHONIOENCODING"] = "utf-8"

            proc = subprocess.Popen(
                [sys.executable, str(mcp_server)],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
                errors="replace",
                env=env,
                creationflags=CREATE_NO_WINDOW,
            )
            try:
                def rpc(req: dict[str, Any]) -> dict[str, Any]:
                    assert proc.stdin and proc.stdout
                    proc.stdin.write(json.dumps(req, ensure_ascii=False) + "\n")
                    proc.stdin.flush()
                    line = proc.stdout.readline()
                    if not line:
                        err = proc.stderr.read() if proc.stderr else ""
                        raise RuntimeError(f"MCP server closed early: {err[:300]}")
                    return json.loads(line)

                tools = [t["name"] for t in rpc({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})["result"]["tools"]]
                required_tools = {"dispatch", "dispatch_async", "collect", "followup", "status", "stats", "heal"}
                if not required_tools.issubset(tools):
                    raise AssertionError(f"Missing MCP tools: {required_tools - set(tools)}")

                t0 = time.monotonic()
                r2 = rpc({
                    "jsonrpc": "2.0",
                    "id": 2,
                    "method": "tools/call",
                    "params": {
                        "name": "dispatch_async",
                        "arguments": {
                            "dir": str(sub_dir),
                            "brief_text": "中文冒烟验证 Smoke check",
                            "heavy": True,
                            "profile": "image",
                            "label": "smoke",
                        },
                    },
                })
                ms = (time.monotonic() - t0) * 1000
                d2 = json.loads(r2["result"]["content"][0]["text"])
                if d2.get("status") != "running" or d2.get("profile") != "image":
                    raise AssertionError(f"Unexpected dispatch_async reply: {d2}")

                r3 = rpc({
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "tools/call",
                    "params": {"name": "collect", "arguments": {"job_id": d2["job_id"], "wait_sec": 10}},
                })
                d3 = json.loads(r3["result"]["content"][0]["text"])
                if d3.get("status") != "done" or "[GA共享外脑·profile=image]" not in str(d3.get("result", "")):
                    raise AssertionError(f"Unexpected collect reply: {d3}")
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=4)
                except Exception:
                    proc.kill()

        return {
            "id": "mcp_protocol",
            "name": "MCP v2.1 异步协议与 .ga-brain 注入",
            "status": "pass",
            "blocking": True,
            "detail": f"7 个工具齐备，dispatch_async={ms:.0f}ms，.ga-brain 向上自动发现与中文 UTF-8 正常",
            "hint": "",
        }
    except Exception as exc:
        return {
            "id": "mcp_protocol",
            "name": "MCP v2.1 异步协议与 .ga-brain 注入",
            "status": "fail",
            "blocking": True,
            "detail": f"MCP 冒烟失败: {exc}",
            "hint": "检查 Python 版本 (>=3.9)、PYTHONUTF8=1 环境变量及 core/mcp_server.py 是否为最新版本；AI 可直接查看报错并修复编码或路径兼容问题。",
        }


def check_router_hook(home_dir: Path, base_dir: Path) -> dict[str, Any]:
    node = shutil.which("node")
    if not node:
        return {
            "id": "router_hook",
            "name": "ga-auto-router 自动分诊插件",
            "status": "fail",
            "blocking": True,
            "detail": "未检测到 Node.js（需要 Node.js 18+）",
            "hint": "请先安装 Node.js 18+ 并确保 node 在 PATH 中。",
        }

    plugin_dir = home_dir / ".gemini" / "config" / "plugins" / "ga-auto-router"
    hook_mjs = plugin_dir / "hook.mjs"
    if not hook_mjs.is_file():
        hook_mjs = base_dir / "plugin" / "ga-auto-router" / "hook.mjs"
    if not hook_mjs.is_file():
        return {
            "id": "router_hook",
            "name": "ga-auto-router 自动分诊插件",
            "status": "fail",
            "blocking": True,
            "detail": f"未找到 hook.mjs（检查 {plugin_dir}）",
            "hint": "重新运行 install.sh / install.ps1 安装 ga-auto-router 插件。",
        }

    try:
        with tempfile.TemporaryDirectory() as td:
            td_path = Path(td)
            pool_file = td_path / "conv_pool.json"
            mount_dir = str(td_path)
            pool_file.write_text(
                json.dumps({"conversations": {"slot1": {"status": "idle", "mount_dir": mount_dir}}}),
                encoding="utf-8",
            )
            env = {
                "GEMINI_APP_RUN_STATE_DIR": str(td_path),
                "AG_TURBO_NO_UPDATE_CHECK": "1",
            }
            # 1) Small talk fail-open check via node hook.mjs
            payload_a = json.dumps({"invocationNum": 0, "lastUserInput": "你好", "cwd": mount_dir})
            t0 = time.monotonic()
            r_a = _run([node, str(hook_mjs)], input_text=payload_a, env=env, timeout=8)
            ms = (time.monotonic() - t0) * 1000
            if r_a.returncode != 0:
                raise RuntimeError(f"hook.mjs exited {r_a.returncode}: {r_a.stderr[:200]}")
            parsed_a = json.loads(r_a.stdout.strip() or "{}")
            if "injectSteps" not in parsed_a:
                raise AssertionError(f"Invalid hook JSON: {r_a.stdout[:200]}")

            # 2) Stop Watchdog hook fail-open JSON check
            payload_stop = json.dumps({"hookEventName": "Stop", "conversationId": "smoke-conv", "cwd": mount_dir})
            r_stop = _run([node, str(hook_mjs), "Stop"], input_text=payload_stop, env=env, timeout=8)
            if r_stop.returncode != 0:
                raise RuntimeError(f"hook.mjs Stop exited {r_stop.returncode}: {r_stop.stderr[:200]}")
            parsed_stop = json.loads(r_stop.stdout.strip() or "{}")
            if parsed_stop.get("decision") != "allow":
                raise AssertionError(f"Invalid Stop hook JSON: {r_stop.stdout[:200]}")

            # 3) Windows hook.cmd wrapper check (PreInvocation + Stop)
            extra_note = " + Watchdog Stop 闭环正常"
            if IS_WIN and (plugin_dir / "hook.cmd").is_file():
                r_cmd = _run(
                    ["cmd", "/c", str(plugin_dir / "hook.cmd"), "PreInvocation"],
                    input_text=payload_a,
                    env=env,
                    timeout=8,
                )
                if r_cmd.returncode != 0 or '"injectSteps"' not in r_cmd.stdout:
                    raise RuntimeError(f"hook.cmd PreInvocation failed (rc={r_cmd.returncode}): {r_cmd.stdout} {r_cmd.stderr}")
                r_cmd_stop = _run(
                    ["cmd", "/c", str(plugin_dir / "hook.cmd"), "Stop"],
                    input_text=payload_stop,
                    env=env,
                    timeout=8,
                )
                if r_cmd_stop.returncode != 0 or '"decision"' not in r_cmd_stop.stdout:
                    raise RuntimeError(f"hook.cmd Stop failed (rc={r_cmd_stop.returncode}): {r_cmd_stop.stdout} {r_cmd_stop.stderr}")
                extra_note += " + hook.cmd 双事件通道通过"

        return {
            "id": "router_hook",
            "name": "ga-auto-router 自动分诊插件",
            "status": "pass",
            "blocking": True,
            "detail": f"hook.mjs 响应 {ms:.0f}ms，JSON 协议正常{extra_note}",
            "hint": "",
        }
    except Exception as exc:
        return {
            "id": "router_hook",
            "name": "ga-auto-router 自动分诊插件",
            "status": "fail",
            "blocking": True,
            "detail": f"Hook 冒烟失败: {exc}",
            "hint": "检查 Node.js >= 18、hook.mjs/hook.cmd 路径和 UTF-8 编码；AI 可直接对照 plugin/ga-auto-router/test.mjs 修复。",
        }


def check_conv_cli(home_dir: Path, base_dir: Path) -> dict[str, Any]:
    node = shutil.which("node")
    cli = base_dir / "tools" / "conv-cli" / "conv-cli.mjs"
    if not node or not cli.is_file():
        return {
            "id": "conv_cli",
            "name": "conv-cli 分段足迹与双语看板",
            "status": "fail",
            "blocking": True,
            "detail": f"缺少 node 或 {cli}",
            "hint": "确认 Node.js 已安装且 conv-cli.mjs 存在于安装目录。",
        }
    try:
        cfg_file = home_dir / ".gemini" / "antigravity" / "scratch" / "conv-cli-config.json"
        res = _run([node, str(cli), "lang"], env={"AG_TURBO_CONV_CONFIG": str(cfg_file)}, timeout=8)
        if res.returncode != 0:
            raise RuntimeError(res.stderr.strip() or res.stdout.strip())
        src_text = cli.read_text(encoding="utf-8", errors="replace")
        has_stage = "stage" in src_text and "extractConversation" in src_text
        if not has_stage:
            return {
                "id": "conv_cli",
                "name": "conv-cli 分段足迹与双语看板",
                "status": "warn",
                "blocking": False,
                "detail": "conv-cli 可运行，但似乎仍是旧版（缺少多阶段分段足迹）",
                "hint": "运行 ag-turbo update 升级到最新版本。",
            }
        return {
            "id": "conv_cli",
            "name": "conv-cli 分段足迹与双语看板",
            "status": "pass",
            "blocking": True,
            "detail": f"已支持多阶段 A | B | C 足迹（{res.stdout.strip().splitlines()[0]}）",
            "hint": "",
        }
    except Exception as exc:
        return {
            "id": "conv_cli",
            "name": "conv-cli 分段足迹与双语看板",
            "status": "fail",
            "blocking": True,
            "detail": f"conv-cli 运行异常: {exc}",
            "hint": "检查 Node.js 版本及 ~/.gemini/antigravity/scratch 目录写权限。",
        }


def check_platform_driver(base_dir: Path, *, auto_fix: bool, skip_compile: bool = False) -> dict[str, Any]:
    fixes: list[str] = []
    # Validate platform_utils import
    try:
        sys.path.insert(0, str(base_dir / "core"))
        import platform_utils  # type: ignore

        if not platform_utils.pid_alive(os.getpid()):
            raise RuntimeError("platform_utils.pid_alive(self) returned False")
    except Exception as exc:
        return {
            "id": "platform_driver",
            "name": "原生系统驱动助手",
            "status": "fail",
            "blocking": True,
            "detail": f"platform_utils 导入/自检失败: {exc}",
            "hint": "检查 core/platform_utils.py 是否存在且与当前操作系统兼容。",
        }

    if IS_WIN:
        helper = base_dir / "core" / "gemini-uia-helper.exe"
        if not helper.is_file():
            if auto_fix and not skip_compile:
                ok, msg = _auto_recompile_helper(base_dir)
                if ok:
                    fixes.append(msg)
                else:
                    return {
                        "id": "platform_driver",
                        "name": "Windows UIA 原生驱动助手",
                        "status": "fail",
                        "blocking": True,
                        "detail": f"gemini-uia-helper.exe 缺失且自动编译失败: {msg}",
                        "hint": "确认系统存在 C:\\Windows\\Microsoft.NET\\Framework64\\v4.0.30319\\csc.exe，或运行 install.ps1 重编。",
                    }
            else:
                return {
                    "id": "platform_driver",
                    "name": "Windows UIA 原生驱动助手",
                    "status": "warn" if skip_compile else "fail",
                    "blocking": not skip_compile,
                    "detail": f"未找到已编译的 {helper}",
                    "hint": "运行 ag-turbo smoke --fix 自动使用系统内置 csc.exe 重新编译。",
                }
        if helper.is_file():
            st = _run([str(helper), "self-test-paths"], timeout=10)
            if st.returncode != 0:
                return {
                    "id": "platform_driver",
                    "name": "Windows UIA 原生驱动助手",
                    "status": "fail",
                    "blocking": True,
                    "detail": f"gemini-uia-helper.exe self-test-paths 失败: {(st.stdout + st.stderr).strip()[:240]}",
                    "hint": "可能是旧版编译产物或杀毒软件拦截，尝试运行 ag-turbo smoke --fix 重新编译并加入白名单。",
                }
            return {
                "id": "platform_driver",
                "name": "Windows UIA 原生驱动助手",
                "status": "pass",
                "blocking": True,
                "detail": "gemini-uia-helper.exe 路径自检通过" + (f"（已自愈: {'; '.join(fixes)}）" if fixes else ""),
                "hint": "",
                "fixes": fixes,
            }
    else:
        helper = base_dir / "core" / "gemini-ax-helper"
        if not helper.is_file():
            if auto_fix and not skip_compile:
                ok, msg = _auto_recompile_helper(base_dir)
                if ok:
                    fixes.append(msg)
                else:
                    return {
                        "id": "platform_driver",
                        "name": "macOS AX 原生驱动助手",
                        "status": "fail",
                        "blocking": True,
                        "detail": f"gemini-ax-helper 缺失且自动编译失败: {msg}",
                        "hint": "先运行 xcode-select --install 安装 swiftc，再执行 ag-turbo smoke --fix。",
                    }
            else:
                return {
                    "id": "platform_driver",
                    "name": "macOS AX 原生驱动助手",
                    "status": "warn" if skip_compile else "fail",
                    "blocking": not skip_compile,
                    "detail": f"未找到已编译的 {helper}",
                    "hint": "运行 ag-turbo smoke --fix 自动重新编译 gemini-ax-helper。",
                }
        if helper.is_file() and not os.access(helper, os.X_OK):
            if auto_fix:
                helper.chmod(0o755)
                fixes.append("已修复 gemini-ax-helper 可执行权限")
        return {
            "id": "platform_driver",
            "name": "macOS AX 原生驱动助手",
            "status": "pass",
            "blocking": True,
            "detail": f"gemini-ax-helper 就绪 ({platform.machine()})" + (f"（已自愈: {'; '.join(fixes)}）" if fixes else ""),
            "hint": "",
            "fixes": fixes,
        }
    return {
        "id": "platform_driver",
        "name": "原生系统驱动助手",
        "status": "pass",
        "blocking": True,
        "detail": "驱动检查跳过编译（沙盒模式）",
        "hint": "",
    }


def check_configs_and_antirecursion(home_dir: Path, base_dir: Path, *, auto_fix: bool) -> dict[str, Any]:
    cfg_dir = home_dir / ".gemini" / "config"
    mcp_path = cfg_dir / "mcp_config.json"
    agy_cfg_path = cfg_dir / "config.json"
    skill_path = home_dir / ".agents" / "skills" / "gemini-app" / "SKILL.md"
    bad_skill_dir = cfg_dir / "skills" / "gemini-app"

    issues: list[str] = []
    fixes: list[str] = []

    # 1. Anti-recursion guard
    if bad_skill_dir.exists():
        if auto_fix:
            shutil.rmtree(bad_skill_dir, ignore_errors=True)
            fixes.append("已清理防套娃违规目录 ~/.gemini/config/skills/gemini-app")
        else:
            issues.append("检测到防套娃冲突目录 ~/.gemini/config/skills/gemini-app（可能导致 Gemini App 递归调自己）")

    # 2. mcp_config.json
    if mcp_path.is_file():
        try:
            mcp_data = json.loads(mcp_path.read_text(encoding="utf-8"))
            ga_srv = (mcp_data.get("mcpServers") or {}).get("gemini-app")
            if not ga_srv:
                issues.append("mcp_config.json 中缺少 gemini-app MCP 配置")
            elif IS_WIN:
                env_map = ga_srv.get("env") or {}
                if env_map.get("PYTHONUTF8") != "1" or env_map.get("PYTHONIOENCODING") != "utf-8":
                    if auto_fix:
                        env_map["PYTHONUTF8"] = "1"
                        env_map["PYTHONIOENCODING"] = "utf-8"
                        ga_srv["env"] = env_map
                        mcp_path.write_text(json.dumps(mcp_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
                        fixes.append("已为 Windows mcp_config.json 补齐 PYTHONUTF8=1 / PYTHONIOENCODING=utf-8")
                    else:
                        issues.append("Windows mcp_config.json 缺少 PYTHONUTF8=1（中文可能乱码）")
        except Exception as exc:
            issues.append(f"mcp_config.json 解析失败: {exc}")
    else:
        issues.append(f"未找到 {mcp_path}")

    # 3. config.json plugin enabled
    if agy_cfg_path.is_file():
        try:
            cfg_data = json.loads(agy_cfg_path.read_text(encoding="utf-8"))
            enabled = bool((cfg_data.get("plugins") or {}).get("ga-auto-router", {}).get("enabled"))
            if not enabled:
                if auto_fix:
                    cfg_data.setdefault("plugins", {})["ga-auto-router"] = {"enabled": True}
                    agy_cfg_path.write_text(json.dumps(cfg_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
                    fixes.append("已在 config.json 重新启用 ga-auto-router 插件")
                else:
                    issues.append("config.json 中 ga-auto-router 插件未启用")
        except Exception as exc:
            issues.append(f"config.json 解析失败: {exc}")
    else:
        issues.append(f"未找到 {agy_cfg_path}")

    # 4. SKILL.md
    if not skill_path.is_file():
        src_skill = base_dir / "skills" / "gemini-app" / "SKILL.md"
        if auto_fix and src_skill.is_file():
            skill_path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_skill, skill_path)
            fixes.append("已自动补装 ~/.agents/skills/gemini-app/SKILL.md")
        else:
            issues.append(f"缺少宿主技能文件 {skill_path}")

    ok = len(issues) == 0
    return {
        "id": "configs_antirecursion",
        "name": "MCP / 插件配置与防套娃红线",
        "status": "pass" if ok else "fail",
        "blocking": True,
        "detail": (
            "全部配置就绪且防套娃隔离干净" + (f"（已自愈: {'; '.join(fixes)}）" if fixes else "")
            if ok
            else "；".join(issues)
        ),
        "hint": "" if ok else "运行 ag-turbo smoke --fix 自动修复，或重新执行安装脚本。",
        "fixes": fixes,
    }


def check_ga_brain(base_dir: Path, target_dir: Path | None, *, auto_fix: bool) -> dict[str, Any]:
    tpl_ok = (base_dir / "templates" / "ga-brain" / "PROTOCOL.md").is_file()
    if target_dir and target_dir.is_dir():
        found = _find_brain_upward(target_dir)
        if found:
            files = sorted(p.name for p in found.glob("*.md"))
            return {
                "id": "ga_brain",
                "name": ".ga-brain 共享外脑模板",
                "status": "pass",
                "blocking": False,
                "detail": f"已发现共享外脑 {found}（{len(files)} 份规范: {', '.join(files[:5])}）",
                "hint": "",
            }
        if auto_fix and tpl_ok:
            copied = _seed_ga_brain(base_dir, target_dir)
            if copied:
                return {
                    "id": "ga_brain",
                    "name": ".ga-brain 共享外脑模板",
                    "status": "pass",
                    "blocking": False,
                    "detail": f"已在 {target_dir / '.ga-brain'} 自动初始化脱敏模板（{', '.join(copied)}）",
                    "hint": "",
                    "fixes": [f"已初始化 {target_dir / '.ga-brain'}"],
                }
        return {
            "id": "ga_brain",
            "name": ".ga-brain 共享外脑模板",
            "status": "warn",
            "blocking": False,
            "detail": f"在 {target_dir} 及其父目录暂未发现 .ga-brain/（不影响基础运行，但补上后生图/UI/音乐免贴长提示词）",
            "hint": f"运行 ag-turbo smoke --fix --dir \"{target_dir}\" 一键从模板初始化 .ga-brain/。",
        }
    return {
        "id": "ga_brain",
        "name": ".ga-brain 共享外脑模板",
        "status": "pass" if tpl_ok else "warn",
        "blocking": False,
        "detail": "内置脱敏模板 templates/ga-brain/ 齐备" if tpl_ok else "未找到 templates/ga-brain/ 模板目录",
        "hint": "" if tpl_ok else "运行 ag-turbo update 拉取最新模板。",
    }


def check_live_ga_roundtrip(base_dir: Path, target_dir: Path | None) -> dict[str, Any]:
    ga_cli = base_dir / "core" / "gemini-app-run"
    if not ga_cli.is_file():
        return {
            "id": "live_ga_roundtrip",
            "name": "真机端到端 GA 闭环冒烟 (--live)",
            "status": "fail",
            "blocking": True,
            "detail": f"未找到 {ga_cli}",
            "hint": "运行 ag-turbo update 重新安装。",
        }

    # Resolve mounted dir if target_dir not supplied
    work_dir = target_dir
    if not work_dir:
        probe_cmd = [sys.executable, str(ga_cli), "resolve-mount", "--dir", str(Path.home()), "--json"]
        res = _run(probe_cmd, timeout=15)
        try:
            data = json.loads((res.stdout or "").strip() or "{}")
            folders = data.get("connected_folders") or []
            if folders and folders[0] != "*":
                work_dir = Path(folders[0])
        except Exception:
            pass
    if not work_dir or not work_dir.is_dir():
        work_dir = Path.cwd()

    stamp_name = f".ag-turbo-smoke-{os.getpid()}.txt"
    stamp_path = work_dir / stamp_name
    brief_path = work_dir / f".ag-turbo-smoke-brief-{os.getpid()}.md"
    token = f"AG-TURBO-SMOKE-OK-{int(time.time())}"
    brief_path.write_text(
        f"这是一次 5 秒极速冒烟测试（不需要联网或深度分析）。\n"
        f"1. 如果当前支持本地文件写入，请在目录 `{work_dir}` 下创建文件 `{stamp_name}`，文件内容只需一行：`{token}`。\n"
        f"2. 无论如何，请在 result.md 只回复 2 行：\n"
        f"状态: ok\n"
        f"回执: {token}\n",
        encoding="utf-8",
    )
    t0 = time.monotonic()
    smoke_conv_id = ""
    try:
        res = _run(
            [
                sys.executable,
                str(ga_cli),
                "--dir",
                str(work_dir),
                "--brief",
                str(brief_path),
                "--conv-title",
                "🧪 AG-Turbo 冒烟自检",
                "--timeout",
                "3",
            ],
            timeout=140,
        )
        elapsed = time.monotonic() - t0
        # Capture created smoke conversation ID so finally block auto-deletes it from Gemini sidebar
        st_dir = Path(os.environ.get("GEMINI_APP_RUN_STATE_DIR", "/tmp/gemini-app-run-state"))
        if (st_dir / "tasks").is_dir():
            for tf in sorted((st_dir / "tasks").glob("*.json"), key=lambda x: x.stat().st_mtime, reverse=True)[:8]:
                try:
                    td = json.loads(tf.read_text(encoding="utf-8"))
                    if str(brief_path.name) in str(td.get("brief_src") or ""):
                        smoke_conv_id = str(td.get("conv_id") or "").strip()
                        break
                except Exception:
                    continue
        disk_ok = stamp_path.is_file() and token in stamp_path.read_text(encoding="utf-8", errors="replace")
        if not disk_ok and res.returncode == 0:
            for line in reversed((res.stdout or "").splitlines()):
                cand = Path(line.strip())
                if cand.is_file() and cand.name == "result.md":
                    if token in cand.read_text(encoding="utf-8", errors="replace"):
                        disk_ok = True
                    break
        if res.returncode == 0 and disk_ok:
            return {
                "id": "live_ga_roundtrip",
                "name": "真机端到端 GA 闭环冒烟 (--live)",
                "status": "pass",
                "blocking": True,
                "detail": f"真机全链路打通（耗时 {elapsed:.1f}s）：Antigravity → 驱动 → Gemini App → 本地落盘校验成功",
                "hint": "",
            }
        err_snip = ((res.stderr or "") + "\n" + (res.stdout or "")).strip()[:320]
        return {
            "id": "live_ga_roundtrip",
            "name": "真机端到端 GA 闭环冒烟 (--live)",
            "status": "fail",
            "blocking": True,
            "detail": f"真机闭环未通过（rc={res.returncode}, disk_ok={disk_ok}, {elapsed:.1f}s）：{err_snip}",
            "hint": (
                "Windows 常见排查：确认 Gemini.exe 主窗口未最小化到托盘、首次弹窗已点「继续」、已运行 ag-turbo connect 登记目录、或尝试重编 uia_helper.cs。"
                if IS_WIN
                else "macOS 常见排查：确认 Gemini.app 已登录且关联该父目录、已授予 gemini-ax-helper 辅助功能权限（ag-turbo doctor --open-settings）。"
            ),
        }
    except Exception as exc:
        return {
            "id": "live_ga_roundtrip",
            "name": "真机端到端 GA 闭环冒烟 (--live)",
            "status": "fail",
            "blocking": True,
            "detail": f"真机闭环异常: {exc}",
            "hint": "检查 Gemini App 是否在线并已登录 Task 模式，然后重试 ag-turbo smoke --live。",
        }
    finally:
        stamp_path.unlink(missing_ok=True)
        brief_path.unlink(missing_ok=True)
        if smoke_conv_id:
            try:
                _run([sys.executable, str(ga_cli), "delete-conv", "--conv-id", smoke_conv_id], timeout=20)
            except Exception:
                pass


def main() -> int:
    parser = argparse.ArgumentParser(description="Antigravity Turbo Cross-Platform Smoke Test & Self-Healer")
    parser.add_argument("--json", action="store_true", dest="json_mode", help="Output structured JSON for AI self-healing")
    parser.add_argument("--fix", action="store_true", help="Auto-heal deterministic issues (recompile helper, fix configs, seed .ga-brain)")
    parser.add_argument("--live", action="store_true", help="Run real end-to-end GA round-trip smoke test")
    parser.add_argument("--dir", default="", help="Workspace directory for .ga-brain check and --live smoke test")
    parser.add_argument("--home", default="", help="Override user home directory (for sandbox testing)")
    parser.add_argument("--base-dir", default="", help="Override antigravity-turbo installation directory")
    parser.add_argument("--skip-compile", action="store_true", help="Do not require compiled native helper (sandbox CI)")
    args = parser.parse_args()

    home_dir = Path(args.home).expanduser().resolve() if args.home else Path.home()
    base_dir = _find_base_dir(Path(__file__), home_dir, args.base_dir or None)
    target_dir = Path(args.dir).expanduser().resolve() if args.dir else None

    checks = [
        check_layout_and_version(base_dir),
        check_mcp_v21(base_dir),
        check_router_hook(home_dir, base_dir),
        check_conv_cli(home_dir, base_dir),
        check_platform_driver(base_dir, auto_fix=args.fix, skip_compile=args.skip_compile),
        check_configs_and_antirecursion(home_dir, base_dir, auto_fix=args.fix),
        check_ga_brain(base_dir, target_dir, auto_fix=args.fix),
    ]
    if args.live:
        checks.append(check_live_ga_roundtrip(base_dir, target_dir))

    failed_blocking = [c for c in checks if c["status"] == "fail" and c.get("blocking", True)]
    warnings = [c for c in checks if c["status"] == "warn"]
    applied_fixes = [f for c in checks for f in (c.get("fixes") or [])]
    ver_file = base_dir / "VERSION"
    version = ver_file.read_text(encoding="utf-8").strip() if ver_file.is_file() else "unknown"

    report = {
        "ok": len(failed_blocking) == 0,
        "version": version,
        "platform": "windows" if IS_WIN else platform.system().lower(),
        "base_dir": str(base_dir),
        "live_tested": bool(args.live),
        "applied_fixes": applied_fixes,
        "checks": checks,
        "failed_count": len(failed_blocking),
        "warning_count": len(warnings),
        "ai_self_heal_hints": [
            {"id": c["id"], "detail": c["detail"], "hint": c["hint"]}
            for c in checks
            if c["status"] in ("fail", "warn") and c.get("hint")
        ],
    }

    if args.json_mode:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        icon_map = {"pass": "[OK]" if IS_WIN else "✅", "warn": "[WARN]" if IS_WIN else "⚠️ ", "fail": "[FAIL]" if IS_WIN else "❌"}
        print(f"=== Antigravity Turbo v{version} 冒烟自检 ({report['platform']}) ===")
        for c in checks:
            print(f"{icon_map[c['status']]} {c['name']}: {c['detail']}")
            if c["status"] != "pass" and c.get("hint"):
                print(f"   -> 建议: {c['hint']}")
        if applied_fixes:
            print("\n已自动修复 / Auto-fixed:")
            for fx in applied_fixes:
                print(f"  - {fx}")
        if report["ok"]:
            extra = "" if args.live else "（如需实测本机 Gemini App 端到端落盘，可加 --live 再跑一遍）"
            print(f"\n{'[PASS]' if IS_WIN else '🎉'} 冒烟自检全部通过！{extra}")
        else:
            print(f"\n{'[FAIL]' if IS_WIN else '❌'} 发现 {len(failed_blocking)} 项阻断问题。可把上面结果直接发给 Antigravity，或先试 `ag-turbo smoke --fix` 自动修复。")

    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
