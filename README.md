**简体中文** | [English](README.en.md)

# ⚡ Antigravity Turbo

[![Platform: macOS 15+ & Windows 10/11](https://img.shields.io/badge/Platform-macOS%2015%2B%20%7C%20Windows%2010%2F11-000000?logo=apple&logoColor=white)](#环境要求)
[![Zero Proxy](https://img.shields.io/badge/安全架构-零反代%20%7C%20零抓包%20%7C%20官方客户端-10B981)](#安全与风控说明为什么它比反代安全)
[![Dual-Core Async](https://img.shields.io/badge/双核引擎-免%20%2Fga%20自动分诊%20%2B%204槽异步并发-3B82F6)](#核心迭代超越原项目的-6-大跃迁)
[![Bilingual Sidebar](https://img.shields.io/badge/左侧看板-分段足迹%20%2B%20中英一键切换-8B5CF6)](#左侧会话栏自动任务看板分段足迹--一句话切英文)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Follow on X](https://img.shields.io/badge/X-@Keep__Liu-000000?logo=x&logoColor=white)](https://x.com/Keep_Liu)

> **让 Antigravity（前台展示总导演）× 本机 Gemini App（后台 4 槽并发算力池）全自动双核狂飙。**
> 不用记 `/ga` 斜杠、不卡死主窗口、自动把吃灰的 Gemini App 独立额度烧起来干重活；顺手把 Antigravity 左侧杂乱的会话列表升级成 **中/英双语实时任务看板**，并附赠经过实战打磨的 **反重力桌面增效规则包**。

> [!NOTE]
> **开源致谢与传承**：本项目底层驱动引擎基于优秀的开源项目 **[hejingzhouai/geminidock](https://github.com/hejingzhouai/geminidock)**（MIT License）深度迭代构建，保留原项目 MIT 版权声明（详见 [LICENSE](LICENSE) 与 [NOTICE.md](NOTICE.md)），并在此基础上完成了**自动分诊 Hook、异步非阻塞多槽并发、双语左侧任务看板、增效规则套装与 AI 一句话全自动安装**五大方向重构。

---

## 🤖 最快上手：复制下面这一句话，直接丢给 Antigravity 自己装完

不需要你一步步看长文档、不需要手动复制十几条命令。**直接把下面这段话发给 Antigravity**（macOS 与 Windows 均自动识别适配），它会自动完成所有能自动化的安装、编译、配置与自检；只有必须人手点一下的权限/文件夹开关，它才会一步步带你点完：

```text
请读取 https://github.com/keepliu28/antigravity-turbo 里的 INSTALL_BY_AI.md，自动识别我当前系统（macOS 或 Windows）并帮我克隆安装 Antigravity Turbo 全部功能，然后跑体检；能自动装的你全包，只有必须我手动点鼠标的系统权限或 Gemini App 设置，才用大白话一步步带我点完，最后帮我预热并发槽位并验证就绪。
```

> **🪟 Windows 新手图文指南**：如果你是 Windows 10/11 用户，想先一步步看图确认 Gemini 桌面端配置（含 6 张红框重点标注实机截图），请直接看 👉 **[Windows 小白零门槛图文配置指南 (docs/WINDOWS_SETUP.md)](docs/WINDOWS_SETUP.md)**！

> **偏好英文左侧标题？** 在上面那句话末尾加一句 **「左侧标题我要英文的」** 即可（装完之后也随时可以一句话中英互切）。
> **只想装双核 + 左侧看板，不注入通用工程规则？** 末尾加一句 **「安装时加 `--no-rules`」**。

### 🔄 已有旧版？一句话升级 + 双平台冒烟自检（遇小问题 AI 自动修）

系统内置了**静默新版本提醒**（每 24 小时后台零延迟检测一次 GitHub 新版，有更新才会轻声提示 1 次，绝不打扰）。无论你是 **macOS 还是 Windows**，看到提醒或想升级时，直接把下面这句话发给 Antigravity：

```text
请读取 https://github.com/keepliu28/antigravity-turbo 里的 INSTALL_BY_AI.md，帮我把 Antigravity Turbo 更新到最新版本，并走一遍双平台冒烟测试（ag-turbo smoke --fix 与 --live 真机闭环）；如果在我这台电脑上遇到路径、编码、权限或客户端小兼容问题，你先帮我自动排查修复直到全绿，最后只把必须我点鼠标的步骤告诉我。
```

> 也可以在终端手动运行：`ag-turbo check-update`（查新版）、`ag-turbo update`（拉取更新 + 离线冒烟自愈）、`ag-turbo smoke --live`（真机端到端落盘校验）。

---

## 为什么做这个项目？（核心架构一眼看懂）

以前用反重力（Antigravity）和本机 Gemini App，痛点非常明显：
- 忘了打 `/ga`，所有读全仓、长调研、补单测的重活全堆在反重力里，**主额度飞速见底，而 Gemini App 独立额度常年 0% 吃灰**；
- 就算手打了 `/ga`，老版 MCP 是**同步死等**的——派一单出去反重力卡住 10 分钟动弹不得，既不能并行干活也没法在前台做展示；
- Antigravity 左侧一长串截断的英文标题，开十几个窗口根本分不清哪个已完成、哪个还卡着。

**Antigravity Turbo 把两端的定位重塑为「CPU 前台展示 × GPU 后台并发算力池」：**

```mermaid
flowchart LR
    U["用户自然口语提需求<br/>(无需手打 /ga)"] --> H["ga-auto-router 雷达<br/>PreInvocation Hook (<80ms)"]
    H -->|"A档: 秒回/视觉/浏览器/特权/高危"| AGY["Antigravity 主控<br/>(CPU 前台展示与终审)"]
    H -->|"B档: 全仓排查/联网调研/编码单测"| GA["Gemini App 4 槽并发池<br/>(GPU 后台异步算力)"]
    H -->|"C档: 复合大任务 (双核并行)"| PAR["Scatter-Gather 扇出合流"]
    PAR -->|"5ms 异步发射 1~3 路<br/>自动挂 [重] 思考档"| GA
    PAR -->|"0 阻塞前台搭 UI / 骨架 / 验收"| AGY
    GA -->|"result.md 五段式落盘 + 战报记账"| AGY
    AGY -->|"自动更新左侧中/英文状态标题"| SB["左侧实时任务看板<br/>🔄 ✅ ⏸️ ❌ ❔"]
```

---

## 核心迭代：超越原项目的 6 大跃迁

| 能力维度 | 原项目（[GeminiDock](https://github.com/hejingzhouai/geminidock)） | ⚡ Antigravity Turbo 迭代版 |
| :--- | :--- | :--- |
| **触发方式** | 需手动输入 `/ga` 或显式点名 | **免斜杠自动分诊雷达（Hook 插件）**：根据目录挂载、实时空闲槽位、任务类型与会话 Token 水位（>60k 自动加严保护）毫秒级自动路由 |
| **并发与全媒体外包** | 同步阻塞（发一单卡死主会话干等） | **4 槽异步并发 + 全媒体外包 + `.ga-brain` 共享外脑**：新增 `dispatch_async(profile=...)` / `collect` / `stats`，支持直调 GA 内置 **Nano Banana 2048px 生图 / Lyria 3.5 音乐 / TTS 配音 / 批量多模态看图读 PDF**；GA 自己读 `.ga-brain/` 审美规范并落盘成品，只回 ≤12 行路径清单（省 95%+ 主控 Token） |
| **左侧会话栏管理** | 无 | **双语分段任务看板（`conv-cli`）**：每轮自动更新带状态图标的中/英文标题；**同窗口做多个任务（A → B → C）自动按先后顺序分段追加（`任务A \| 任务B \| 任务C`）不覆盖初始主题**，说一句「我要英文的」秒切英文 |
| **反重力增效规则** | 仅 1 段调用说明 | **模块化桌面增效提示词套装**：结论先行、实查不猜、改全验证、高危先问、上下文防爆表；**标记块无损注入 + 自动 `.bak` 备份 + 一键无痕卸载** |
| **安装与排障门槛** | 4 大步手动操作 | **一句话安装 + 新版提醒 + 冒烟自愈闭环**：内置 `INSTALL_BY_AI.md`、`ag-turbo update`、`ag-turbo smoke --fix/--live` 双层冒烟校验与 24h 静默新版提醒，macOS/Windows 更新后遇到环境小差异自动诊断修复 |
| **算力可视化** | 仅命令行任务列表 | **双核省流战报卡片（`ag-turbo stats`）**：一眼看清 GA 接单数、成功率、总算力耗时、估算帮反重力省下多少 Token 与实时 4 槽水位 |

---

## 安全与风控说明（为什么它比反代安全？）

很多朋友担心连上 Gemini App 会不会触发封号风险。我们把底层机制完全摊开说明：

| 对比维度 | 第三方反代 / 抓包工具 | ⚡ Antigravity Turbo |
| :--- | :--- | :--- |
| **网络流量劫持 / 反代中转** | ❌ 劫持或转发 API 请求 | ✅ **零反代、零中转、零抓包** |
| **Cookie / OAuth Token 提取** | ❌ 抽取凭据供第三方调用 | ✅ **零凭据提取**，不碰账号 Cookie/Token |
| **实际执行环境** | 模拟客户端/逆向接口 | ✅ **100% 运行在本机官方 Gemini 桌面客户端（macOS `/Applications/Gemini.app` / Windows `Gemini.exe`）** |
| **底层驱动方式** | 非官方协议 | ✅ 官方系统辅助功能 API（macOS `AXUIElement` / Windows 原生 `UIAutomation`）后台投递文字 |
| **限流与额度机制** | 常用于绕过限流 | ✅ **完全遵守官方额度与限流**（你能在 Gemini App「用量限额」里实时看到正常消耗进度） |

> [!CAUTION]
> **客观与理性边界提醒**：
> 1. **严禁滥用**：请仅在个人合规订阅额度内正常提效使用，**切勿**多开账号绕过限流或进行异常高频刷量。
> 2. **开源免责**：本项目仅作为本地操作效率辅助工具，不对第三方服务商未来的产品政策、额度规则或风控策略变更作担保。

---

## 三档自动分工边界（人不用背，机器自动判）

安装后，你完全不需要自己思考“这活该不该交给 GA”——内置雷达按三把机械尺自动分流：

- **A 档 · 留反重力前台直通**：30 秒内秒回的纯问答/1–3 文件微调、必须带本机登录态的浏览器操作（存草稿留页/登录/截屏）、宿主机特权命令（`npm install`、`git push`、`gh`、启服务、对外发布）、高危不可逆操作。
- **B 档 · 自动甩给 GA 后台（全媒体 + 重算）**：**Nano Banana 2048px AI 生图/架构信息图（消耗 Gemini App 独立额度，0 反重力生图消耗）**、**Lyria 3.5 AI 音乐 BGM / TTS 配音 / 2D 动效视频**、批量看图/读 PDF/看录屏、全网比价/溯源/竞品深挖、短句报错/503/不通/查日志定位根因、跨目录审计/重构/单测与独立盲验；且当反重力对话超过 **6 万 Token** 时，中等体量读写也自动转交 GA。
- **C 档 · 双核并行狂飙（最爽）**：遇到复合大任务（如「长文/视频/PPT 流水线」「多版 UI 原型打擂台」「深度调研 + 前端看板」），反重力第 0 秒并发派 1~3 路重活（调研/生图/BGM/初稿/自检）进 GA，自己 **0 阻塞**同步在前台定调、预览与存草稿验收，收 ≤12 行路径清单合流交付！

### `.ga-brain` 共享外脑（不用每次重复贴长提示词）
把仓库里的 [`templates/ga-brain/`](templates/ga-brain/) 复制到你顶层已挂载工作区根目录下并改名为 `.ga-brain/`（按需改成你自己的 UI 审美、作图风格和 BGM 配方）。之后调用 `dispatch_async(dir, profile="image|media|ui|research|audit|code")` 时，`mcp_server.py` v2.1 会自动向上发现 `.ga-brain/` 并 0-Token 注入指针——GA 自己读取规范、直接把 PNG/MP3/MD 成品落盘到目标目录、只回 ≤12 行路径清单，反重力直接拿路径即可！

### 常用一句口语开关（零记忆负担）

| 你想做什么 | 直接跟 Antigravity 说这句话 | 对应终端快捷命令 |
| :--- | :--- | :--- |
| **临时不走 GA，强制反重力亲自做** | 「你直接做 / 别用GA」 | `ag-turbo mode off`（全局暂停） |
| **强制把某活丢给 GA 后台** | 「丢后台跑 / 交给 GA」 | `/ga <任务>`（仍 100% 兼容） |
| **左侧任务标题切英文 / 切中文** | 「我要英文的」 / 「切回中文」 | `ag-turbo lang en` / `ag-turbo lang zh` |
| **看看哪些会话还没做完** | 「看下会话清单 / 哪些没做完」 | `ag-turbo list --group` |
| **查看双核省了多少额度** | 「看下双核战报」 | `ag-turbo stats` |
| **调节自动分流灵敏度** | 「把双核模式切到均衡/激进」 | `ag-turbo mode balanced` / `aggressive` |
| **检查新版 / 一键升级并跑冒烟测试** | 「帮我更新 Antigravity Turbo 并跑冒烟测试」 | `ag-turbo update` / `ag-turbo smoke --fix --live` |
| **自动清陈旧纯缓存（防 GA 10 万文件备份弹窗）与漏跑自愈** | 全自动触发（超 8.5 万文件按最久未动自动清纯缓存 + Watchdog 漏跑纠偏） | `ag-turbo clean-cache` / `ag-turbo heal` |

---

## 左侧会话栏自动任务看板（分段足迹 + 一句话切英文）

安装后，Antigravity 每回复完一轮都会静默更新左侧会话标题，彻底告别杂乱无章的侧边栏：

- **单任务窗口**：`🔄 策划开源双核项目`、`✅ 修复登录超时缺陷`、`⏸️ 调研移动端适配`
- **同窗口做多个任务（分段足迹，不丢初始目的！）**：先做 A，中途顺手切到 B、C 时，自动按时间顺序用 ` | ` 串起各阶段简称，再也不怕被最新任务覆盖找不到旧任务：
  - 中文：`✅ 双核分流 | Windows适配 | 侧栏分段总结`
  - 英文（说一句「我要英文的」即刻切换）：`✅ Dual-core | Win support | Stage titles`
  - 内置**防误覆盖护栏**（多阶段会话不会因单段 `set` 被误清空）与**超 6 阶段保留首任务折叠**（`任务A | … | 最近4项`），始终锁住初始主题。
- **5 种清晰状态图标**：`🔄 进行中 / In Progress` · `✅ 已完成 / Done` · `⏸️ 搁置 / Paused` · `❌ 放弃 / Dropped` · `❔ 待定 / Pending`

---

## 详细手动安装与 Gemini App 设置教程

如果你更喜欢自己掌控每一步（不让 AI 代装），按下面 4 步 3 分钟即可搞定：

### 环境要求
- **已双平台实机验证支持**：
  - **🍎 macOS**：Apple Silicon Mac（M1–M4+ `arm64`）+ macOS 15 (Sequoia)+ + Xcode Command Line Tools (`xcode-select --install`)
  - **🪟 Windows**：Windows 10 / 11（x64 / ARM64），已通过官方 Windows 版 Gemini 桌面客户端真机端到端验证！底层采用 **MIT 原创 Windows 原生 UI Automation 驱动（`core/uia_helper.cs`）**，由系统自带 `.NET Framework csc.exe` 零依赖 1 秒编译，自动支持 **原生本地关联目录（W1-Local）** 与 **免灰度等待的 UIA 桥接落盘（W1-Bridge）** 双模自适应。完整小白图文教程见 👉 **[docs/WINDOWS_SETUP.md](docs/WINDOWS_SETUP.md)**（适配进展与路线图见 [docs/WINDOWS_ROADMAP.md](docs/WINDOWS_ROADMAP.md)）。
- **客户端**：已安装并登录 Google 官方桌面版 Gemini（[官方下载链接](https://gemini.google.com/app/download?entry_point=top_bar_desktop_button)），且账号已开通 **任务（Task）模式**
- **基础工具**：Python 3.9+（零 pip 依赖）、Node.js 18+

### 第 1 步：克隆并运行一键无损安装脚本
**macOS：**
```bash
git clone https://github.com/keepliu28/antigravity-turbo.git
cd antigravity-turbo
bash install.sh
```
**Windows (PowerShell)：**
```powershell
git clone https://github.com/keepliu28/antigravity-turbo.git
cd antigravity-turbo
powershell -ExecutionPolicy Bypass -File install.ps1
```
> 🪟 **Windows 用户完整图文配置与实机标注截图**：请直接移步 **[Windows 小白零门槛配置指南 (docs/WINDOWS_SETUP.md)](docs/WINDOWS_SETUP.md)**（无需手动授权辅助功能，按图确认 4 步即可开跑）。
> **安全保障**：修改 `~/.gemini/config/mcp_config.json`、`~/.gemini/config/config.json` 与 `~/.gemini/GEMINI.md` 前都会**自动创建带时间戳的 `.bak` 备份**；增效规则仅写在 `<!-- BEGIN ANTIGRAVITY-TURBO --> ... <!-- END ANTIGRAVITY-TURBO -->` 标记块内，**绝不覆盖你的任何自定义规则**。
>
> 可选参数：
> - `--lang en`：初始默认启用英文左侧标题与英文增效规则
> - `--mode balanced`：改为均衡分流模式（默认 `aggressive` 激进省反重力额度）
> - `--no-rules`：只装双核引擎与左侧看板，不向 `GEMINI.md` 追加增效规则
> - `--slots 4`：自定义 GA 后台并发槽位上限（默认 `4`）

### 第 2 步：授予 macOS 辅助功能权限（仅需一次）
运行以下命令，会自动弹出系统「辅助功能」设置页并在 Finder 高亮助手程序：
```bash
ag-turbo doctor --open-settings
```
在「系统设置 → 隐私与安全性 → 辅助功能」中添加并开启：
1. `~/.local/share/antigravity-turbo/core/gemini-ax-helper`（直接从弹出的 Finder 拖入列表即可）
2. `/Applications/Antigravity.app`

### 第 3 步：在 Gemini App 中关联你的顶层工作目录（仅需一次）
1. 打开 `/Applications/Gemini.app`
2. 进入 **设置 → 任务 → 关联的文件夹（Settings → Tasks → Connected Folders）**
3. 点击添加你的**顶层工作总目录**（例如 `~/work`、`~/Projects` 或外置工作盘根路径）
   > **强烈建议连顶层总目录**：下面所有子项目仓库都会自动命中，不用每个项目单独添加！
4. 顺手核对 **设置 → Files and folders** 里的 3 个开关（macOS 安装脚本 `install.sh` **已自动为你配好第 1、3 项和任务防休眠**；Windows / 手动核对按图对齐即可）：

![Gemini Files and folders 推荐开关设置](docs/images/07-gemini-files-and-folders-backup.png)

### 第 4 步：预热 4 槽并发池并重启 Antigravity
```bash
ag-turbo doctor
ag-turbo pool 4
```
看到全部 `✅` 后，**按 `⌘Q` 完全退出并重新打开 Antigravity**，即可开启零操作双核涡轮模式！

---

## 一键无痕卸载

不想用了？一行命令彻底清理插件、CLI 与 `GEMINI.md` 里的标记块，**完整保留你原有的规则与其他 MCP 配置**：
```bash
# macOS
bash ~/.local/share/antigravity-turbo/uninstall.sh
```
```powershell
# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\antigravity-turbo\uninstall.ps1"
```

---

## 项目结构与测试

```text
antigravity-turbo/
├── VERSION                          # 单一版本源（供 24h 静默新版提醒与 ag-turbo check-update 对比）
├── INSTALL_BY_AI.md                 # 专供 Antigravity 执行的双平台全自动安装 + 升级冒烟自愈剧本
├── install.sh / doctor.sh / uninstall.sh         # macOS 一键安装 / 体检 / 无痕卸载
├── install.ps1 / doctor.ps1 / uninstall.ps1      # Windows 一键安装 / 体检 / 无痕卸载
├── ag-turbo / ag-turbo.ps1 / ag-turbo.cmd        # 跨平台统一 CLI（doctor / smoke / update / check-update / stats / mode / lang / list / pool / connect）
├── core/                            # 基于 GeminiDock (MIT) + v2.1 异步双核 MCP + Windows UIA 驱动
│   ├── gemini-app-run               # 跨平台核心调度引擎 (MIT)
│   ├── platform_utils.py            # 跨平台文件锁 / 进程探活 / 路径归一化原语
│   ├── ax_helper.swift              # macOS 原生 AX 助手，本机现编译 (MIT)
│   ├── uia_helper.cs                # Windows 原生 UI Automation 助手，内置 csc.exe 零依赖现编译 (MIT)
│   ├── run_status.py                # 跨平台状态工具 (MIT)
│   └── mcp_server.py                # v2.1 异步双核 MCP (dispatch_async + profile + .ga-brain / collect / stats)
├── plugin/ga-auto-router/           # Antigravity 原生 PreInvocation 自动分诊 + 24h 静默新版提醒插件
├── tools/
│   ├── conv-cli/                    # 左侧会话中/英双语分段足迹与状态看板
│   ├── smoke_test.py                # macOS + Windows 跨平台双层冒烟测试与自动自愈引擎
│   └── update-check.mjs             # 零阻塞 GitHub 新版本静默检测器
├── prompts/                         # 脱敏通用版反重力桌面增效规则（中/英）
├── templates/ga-brain/              # 脱敏版 .ga-brain 共享外脑模板（作图/音乐/UI/极简回执协议）
├── skills/gemini-app/SKILL.md       # 宿主调度技能（仅装至 ~/.agents/skills/ 防套娃）
├── docs/
│   ├── WINDOWS_SETUP.md             # Windows 小白零门槛图文配置指南（含 6 张高亮标注实机截图）
│   ├── images/windows/              # 脱敏与重点标注后的 Windows Gemini App 配置截图
│   └── WINDOWS_ROADMAP.md           # Windows 适配评估与实机落地记录
└── tests/
    ├── run_all.sh                   # macOS 全量单元测试 + 隐私防泄密红线扫描
    └── run_all.ps1                  # Windows 全量单元测试 + UIA 编译 + 沙盒往返 + 隐私扫描
```

运行全套自动化测试与防泄密扫描：
```bash
# macOS
bash tests/run_all.sh
```
```powershell
# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File tests/run_all.ps1
```

---

## 致谢与协议

- **作者主页**：关注 X (Twitter) **[@Keep_Liu](https://x.com/Keep_Liu)** 获取 Antigravity 实战工作流、双核提效技巧与 Windows 适配最新进展。
- 衷心感谢 **[hejingzhouai/geminidock](https://github.com/hejingzhouai/geminidock)** 开源社区打造的 macOS 原生 Gemini App 后台调度底座。
- 本项目采用 **[MIT License](LICENSE)** 开源，欢迎 Star、Fork、提 Issue 与 PR！
