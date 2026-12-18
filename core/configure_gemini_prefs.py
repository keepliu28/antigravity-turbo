#!/usr/bin/env python3
"""自动配置 macOS 版 Gemini Desktop 的「Files and folders」推荐开关（幂等、无损）。

通过官方 `defaults write com.google.GeminiMacOS` 写入（经由 cfprefsd 同步，不破坏二进制 plist）：
  - <userN>_allowFolderSearch = true                 # 保持「允许 Gemini 搜索文件和文件夹名称」开启
  - <userN>_backup_warning_suppressed_for_all = true # 关闭「备份失败时发出提醒」
  - <userN>_preventSleepDuringTasks = true           # 任务执行期间防止系统休眠

仅处理已存在的 `user<N>_` 账号槽位；未安装 Gemini Desktop 或非 macOS 环境时安全跳过。
沙盒测试可传 `--plist <path>`（仅改写该测试文件，不触碰真实系统偏好）。
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import subprocess
import sys
from pathlib import Path

GEMINI_DOMAIN = "com.google.GeminiMacOS"
DEFAULT_PLIST = Path.home() / "Library" / "Preferences" / f"{GEMINI_DOMAIN}.plist"
DESIRED_TRUE_SUFFIXES = (
    "allowFolderSearch",
    "backup_warning_suppressed_for_all",
    "preventSleepDuringTasks",
)
USER_PREFIX_RE = re.compile(r"^(user\d+)_")


def discover_user_prefixes(data: dict) -> list[str]:
    prefixes = {m.group(1) for k in data.keys() if (m := USER_PREFIX_RE.match(str(k)))}
    return sorted(prefixes, key=lambda s: int(s[4:]))


def configure_gemini_prefs(
    plist_path: Path | None = None,
    *,
    dry_run: bool = False,
    sandbox_only: bool = False,
) -> dict:
    if not sandbox_only and sys.platform != "darwin":
        return {"ok": True, "skipped": "non_macos", "updated": [], "prefixes": []}

    target = Path(plist_path) if plist_path else DEFAULT_PLIST
    if not target.is_file():
        return {"ok": True, "skipped": "plist_missing", "plist": str(target), "updated": [], "prefixes": []}

    try:
        with target.open("rb") as f:
            data = plistlib.load(f)
    except Exception as exc:
        return {"ok": False, "error": f"failed_to_read_plist: {exc}", "plist": str(target), "updated": [], "prefixes": []}

    if not isinstance(data, dict):
        return {"ok": False, "error": "plist_root_not_dict", "plist": str(target), "updated": [], "prefixes": []}

    prefixes = discover_user_prefixes(data)
    if not prefixes:
        return {"ok": True, "skipped": "no_user_prefix", "plist": str(target), "updated": [], "prefixes": []}

    to_set: list[str] = []
    for pref in prefixes:
        for suf in DESIRED_TRUE_SUFFIXES:
            key = f"{pref}_{suf}"
            if data.get(key) is not True:
                to_set.append(key)

    if dry_run or not to_set:
        return {
            "ok": True,
            "dry_run": dry_run,
            "plist": str(target),
            "prefixes": prefixes,
            "updated": to_set,
            "already_configured": len(to_set) == 0,
        }

    if sandbox_only:
        for key in to_set:
            data[key] = True
        with target.open("wb") as f:
            plistlib.dump(data, f, fmt=plistlib.FMT_BINARY)
        return {"ok": True, "sandbox": True, "plist": str(target), "prefixes": prefixes, "updated": to_set}

    updated: list[str] = []
    errors: list[str] = []
    for key in to_set:
        res = subprocess.run(
            ["defaults", "write", GEMINI_DOMAIN, key, "-bool", "true"],
            capture_output=True,
            text=True,
            check=False,
        )
        if res.returncode == 0:
            updated.append(key)
        else:
            errors.append(f"{key}: {res.stderr.strip() or res.stdout.strip() or res.returncode}")

    return {
        "ok": len(errors) == 0,
        "plist": str(target),
        "prefixes": prefixes,
        "updated": updated,
        "errors": errors,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Configure recommended Gemini Desktop preferences on macOS")
    parser.add_argument("--plist", default="", help="Sandbox plist path (writes directly via plistlib, skips defaults)")
    parser.add_argument("--dry-run", action="store_true", help="Inspect only without writing changes")
    parser.add_argument("--json", action="store_true", help="Output structured JSON")
    args = parser.parse_args(argv)

    sandbox = bool(args.plist)
    result = configure_gemini_prefs(Path(args.plist) if sandbox else None, dry_run=args.dry_run, sandbox_only=sandbox)

    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    elif result.get("ok"):
        if result.get("skipped"):
            print(f"ℹ️  跳过自动配置 Gemini 偏好（{result['skipped']}）")
        elif result.get("already_configured"):
            print(f"✅ Gemini Desktop 偏好已是最优状态（账号槽位：{', '.join(result['prefixes'])}）")
        elif args.dry_run:
            print(f"[dry-run] 待写入 {len(result['updated'])} 项：{', '.join(result['updated'])}")
        else:
            print(f"✅ 已自动配置 Gemini Desktop 偏好（{len(result['updated'])} 项，覆盖：{', '.join(result['prefixes'])}）")
            print("   若 Gemini 桌面端正在运行，重启一次即可在界面看到最新开关状态。")
    else:
        print(f"⚠️  自动配置 Gemini Desktop 偏好失败：{result.get('error') or result.get('errors')}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
