# Windows 实测与迭代交接单（AI Agent 必读）

> **用途**：本文件用于跨机器（macOS → Windows）无损交接项目上下文、产品共识、架构红线与实测重点。Windows 端的 AI 助手在开始更新、排错或改代码前，**请先完整通读本文件**，并在动手前用 3–5 句复述你的理解；拿不准产品方向时给简明选项让用户点头，确定性的技术/兼容问题直接修完实测再汇报。

---

## 1. 产品定位与不可妥协的红线

1. **零反代官方桌面双核驱动（最高安全红线）**：
   - Antigravity 负责前台展示、决策、浏览器登录态与特权命令（CPU）；本机官方 `Gemini.exe`（Windows 原生 `UIAutomation`）/ `Gemini.app`（macOS `AXUIElement`）负责后台 4 槽异步重活与全媒体生成（GPU）。
   - **严禁**引入 Cookie 提取、OAuth 抓包、Google 私有接口调用或 Chrome CDP 网页反代。
   - **零隐私泄密**：提交到 GitHub 的任何文件禁止包含本机用户名、私有路径、邮箱、Token 或个人隐私；推送前必须通过 `tests/run_all.ps1`（Windows）或 `tests/run_all.sh`（macOS）的隐私扫描。

2. **用户交互与产品共创共识（默认主动做全，无需用户逐条追问）**：
   - **极简无障碍·机器全包**：能脚本自动修的环境、路径、编码、权限探测、缓存清理全部自动闭环；只有必须用户点鼠标的 `Gemini.exe` 登录或挂载工作目录步骤，才用大白话一步步带用户点完。
   - **老用户平滑升级**：`ag-turbo update` / `install.ps1` 必须保持幂等，不覆盖用户原有自定义配置，并保留 24 小时静默版本提醒能力。
   - **实测驱动、不靠猜**：交付前必须跑通真实环境冒烟测试（`ag-turbo smoke --fix` 与 `--live`）；不确定的需求先复述理解让用户确认。

---

## 2. 当前版本更新重点（v2.5.0 · 含一任务一白纸 & 极速派发架构）

- **最新架构升级：一任务一白纸 + 空闲自动补满 3 张白纸 + 退役超 5 自动删最老**（macOS 端已全量实测落地，Windows 需补齐 `core/uia_helper.cs` 对等能力）：
  - **严格一任务一白纸（`MAX_TURNS_PER_CONV = 1`）**：每个独立任务只拿 `turns == 0` 的空白槽位，跑完立刻转 `status: "retired"`（记录 `retired_at` 与 `owned_by_pool: true`），严禁把多个无关项目堆进同一长对话导致二次方上下文雪球与 UI 卡死；仅显式 `followup` 允许续问（硬封顶 `MAX_FOLLOWUP_TURNS = 4`）。
  - **空闲静默自动补池（`TARGET_FRESH_SLOTS_PER_MOUNT = 3`）**：`mcp_server.py` 后台守护线程每 20s 巡检，检测用户键鼠静止 `≥ 15s`（`user-idle-sec`）且屏幕未锁时，无感调用 `gemini-app-run maintain-pool` 补满 3 张 0 轮白纸；白纸用完时 `dispatch` 自动开启 `--allow-folder-menu --force-new` 当场新建白纸，**无需用户手工维护池子**。
  - **退役超 5 自动删最老（`MAX_RETIRED_HISTORY = 5`）**：退役会话超过 5 个时，按 `retired_at` 从最老的开始通过 `delete-conv` 从侧边栏永久删除，只保留最近 5 个退役会话以便回头查历史；严格限定仅清理 `owned_by_pool == true` 的池子会话，绝不误删用户私聊或 `busy` 会话。
  - **派发耗时优化（macOS 从 11s–66s 降至 1.7s–2.1s）**：
    - 消除深层 UI 树 `O(N×D)` 嵌套遍历（输入区控件跳过聊天历史 `AXRow` 表、备份弹窗只扫最新 2 条消息）；
    - 常驻守护进程解耦 RPC 并发队列与 UI 串行队列，避免 `ping`/`list-sidebar`/`user-idle-sec` 被队头阻塞；
    - 自动剔除丢失文件夹挂载的幽灵槽位（`stale_conv_ids`）；挂载目录 `< 70,000` 文件时备份弹窗轮询退避到 30s。
- **5 项共享工具路由开关**（`plugin/ga-auto-router/hook.mjs` + `core/mcp_server.py`）：
  - 与姐妹项目 `magpie-gemini-desktop` 共享同一份配置文件：Windows 为 `%LOCALAPPDATA%\gemini-desktop\routing_config.json`（macOS 为 `~/.local/state/gemini-desktop/routing_config.json`）。
  - 5 个开关：`image`（Nano Banana 2K，默认开）、`music`（Lyria 3.5 / TTS，默认开）、`video_gif`（16:9 & 9:16 动效 MP4 / 2-pass GIF，默认开；桌面 Task 模式无原生 Veo，已如实标注）、`google_search`（Google 实时搜索，默认开）、`youtube`（YouTube 搜索与视频总结，**默认关闭**防提示词注入）。
- **新增 `.ga-brain` 外脑配方卡**：
  - `templates/ga-brain/TASTE-MEDIA.md`（补充 16:9/9:16 MP4 与 2-pass 调色板 GIF 规范）
  - `templates/ga-brain/TASTE-SEARCH.md`（Google 实时搜索引用规范）
  - `templates/ga-brain/TASTE-YOUTUBE.md`（YouTube 字幕/总结与防注入隔离规范）
- **保留与强化核心能力**：
  - 10 万文件备份超限自动按时间清理最旧纯缓存 + 解除卡死弹窗自愈；
  - `uia_helper.cs` 通过 `FindGeminiExe()` 定位 Windows 官方 `Gemini.exe`，内置 `.NET csc.exe` 零 SDK 编译；
  - `conv-cli` 左侧会话栏中英双语分段足迹与状态看板。

---

## 3. Windows 适配与实测清单（按顺序执行，遇兼容 Bug 直接修并补单测）

1. **拉取最新 `origin/main` 并合并已有 Windows 改动**：
   - 先 `git pull --rebase`（如有冲突保留 Windows 侧有效兼容修复，并确保不丢失 macOS 侧 `fac1bf9` / `b88559d` 的一任务一白纸、退役超 5 GC 与 `ax_helper.swift` 性能优化）。
2. **在 `core/uia_helper.cs` 中补齐 Windows 对等能力（同步到 `magpie-gemini-desktop/core/uia_helper.cs`）**：
   - **`user-idle-sec` 子命令（并在 `ping` 返回中附带 `user_idle_sec`）**：通过 Win32 `GetLastInputInfo`（`user32.dll`）计算用户键鼠静止秒数，返回 `{"ok": true, "idle_sec": <float>}`，供空闲 15s 自动补白纸与删旧会话判断。
   - **`dispatch --force-new` 支持**：收到 `--force-new` 时跳过侧边栏复用扫描，直接点新建对话并挂载目标目录，保证池空兜底必得 0 轮白纸。
   - **`delete-conv --conv-id <id>` 安全删侧边栏会话**：先检查非 `busy`，定位侧边栏对应会话条目触发删除菜单/按钮（中英文 `"删除"` / `"Delete"`）并确认弹窗，验证条目从侧边栏消失后返回 `{"ok": true, "deleted": true, "conv_id": ...}`。
   - **UIA 树扫描性能 + Named Pipe 守护进程防阻塞**：检查 `uia_helper.cs` 中找输入框/发送按钮/停止按钮/备份弹窗的遍历深度与范围，避免扫描长历史消息区造成 `O(N×D)` 卡顿；让 `ping` / `user-idle-sec` / `check` 等只读探针不被重型 UI 动作队头阻塞；`dispatch` 返回 `stale_conv_ids` 以便自动清理失效幽灵槽位。
3. **老版本升级 / 全新安装 & 全量测试与隐私扫描**：
   - 运行 `powershell -ExecutionPolicy Bypass -File tests/run_all.ps1`，确认新增 Windows 单测、双语分诊、共享 5 开关路径、UIA 编译、沙盒安装/卸载、隐私红线全部通过。
4. **真机冒烟与闭环验证**：
   - 运行 `ag-turbo smoke --fix` 与 `ag-turbo smoke --live`，验证 Windows `Gemini.exe` 唤起、一任务一白纸（跑完自动 `retired`）、空池 `--force-new`、空闲自动补满 3 张白纸、以及退役超 5 自动删最老一条的完整闭环。
5. **双项目联动验证**：
   - 将改好的 `core/uia_helper.cs` 同步到 `magpie-gemini-desktop/core/uia_helper.cs`，并在 Windows 上验证两仓共享 `%LOCALAPPDATA%\gemini-desktop\routing_config.json` 与 `conv_pool.json` 行为一致。

---

## 4. 改完回推规范

- 所有 Windows 兼容修复（路径、编码、PowerShell 引号、UIA 控件定位等）需补充对应单元测试并跑绿 `tests/run_all.ps1`。
- 推送 `origin main` 后确认 GitHub Actions `test-macos` 与 `test-windows` 双端全绿。
