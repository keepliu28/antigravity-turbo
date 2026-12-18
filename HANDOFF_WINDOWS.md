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

## 2. 当前版本更新重点（v2.5.0）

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

## 3. Windows 实测清单（按顺序执行，遇兼容 Bug 直接修并补单测）

1. **老版本升级 / 全新安装实测**：
   - 执行 `ag-turbo update` 或重新运行 `install.ps1`，确认 `VERSION` 更新为 `2.5.0`，且 `templates/ga-brain/TASTE-SEARCH.md`、`TASTE-YOUTUBE.md` 已同步到安装目录与 `.ga-brain/`。
2. **全量单元测试与隐私扫描**：
   - 运行 `powershell -ExecutionPolicy Bypass -File tests/run_all.ps1`，确认双语分诊、共享 5 开关路径、UIA 编译、沙盒安装/卸载、隐私红线全部通过。
3. **真机冒烟与闭环验证**：
   - 运行 `ag-turbo smoke --fix` 与 `ag-turbo smoke --live`，验证 Windows `Gemini.exe` 唤起、4 槽并发池状态、真实落盘回执。
4. **双项目联动验证**：
   - 在 Windows 上验证同时装有 `antigravity-turbo` 与 `magpie-gemini-desktop` 时：
     - 两者读写同一份 `%LOCALAPPDATA%\gemini-desktop\routing_config.json` 开关实时同步；
     - `magpie-gemini-desktop wire` 自动跳过 Antigravity，不产生双路由冲突。

---

## 4. 改完回推规范

- 所有 Windows 兼容修复（路径、编码、PowerShell 引号、UIA 控件定位等）需补充对应单元测试并跑绿 `tests/run_all.ps1`。
- 推送 `origin main` 后确认 GitHub Actions `test-macos` 与 `test-windows` 双端全绿。
