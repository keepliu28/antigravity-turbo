[简体中文](README.md) | **English**

# ⚡ Antigravity Turbo

[![Platform: macOS 15+ & Windows 10/11](https://img.shields.io/badge/Platform-macOS%2015%2B%20%7C%20Windows%2010%2F11-000000?logo=apple&logoColor=white)](#requirements)
[![Zero Proxy](https://img.shields.io/badge/Security-Zero%20Proxy%20%7C%20Official%20App-10B981)](#security--compliance-why-this-is-not-a-reverse-proxy)
[![Dual-Core Async](https://img.shields.io/badge/Engine-Zero--Slash%20Router%20%2B%204--Slot%20Async-3B82F6)](#whats-new-vs-upstream-geminidock)
[![Bilingual Sidebar](https://img.shields.io/badge/Sidebar-Auto%20ZH%2FEN%20Task%20Kanban-8B5CF6)](#bilingual-sidebar-task-kanban)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Follow on X](https://img.shields.io/badge/X-@Keep__Liu-000000?logo=x&logoColor=white)](https://x.com/Keep_Liu)

> **Turn Antigravity (Foreground Presentation CPU) + Local Gemini App (4-Slot Background GPU Pool) into a zero-friction, self-routing dual-core powerhouse.**
> Forget manual `/ga` slash commands. Offload heavy codebase scans, deep web research, refactoring, and unit tests asynchronously while Antigravity stays 100% responsive on foreground UI & verification — plus an **auto-updating Chinese/English sidebar task kanban** and **curated Antigravity productivity rules**.

> [!NOTE]
> **Upstream Attribution**: Built upon and extending **[hejingzhouai/geminidock](https://github.com/hejingzhouai/geminidock)** (MIT License; see [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md)). Antigravity Turbo adds zero-slash `PreInvocation` auto-routing, non-blocking multi-slot async MCP (`dispatch_async` / `collect` / `stats`), bilingual sidebar kanban, modular productivity rules, and one-sentence AI-assisted installation.

---

## 🤖 Fastest Setup: Paste One Sentence into Antigravity

Skip reading long manuals. Copy and send this single prompt to **Antigravity** (works on both macOS and Windows) — it will clone, compile, configure MCP & plugins, run diagnostics, and only walk you through the toggles that require a human click:

```text
Please read INSTALL_BY_AI.md from https://github.com/keepliu28/antigravity-turbo, detect my OS (macOS or Windows), clone and install Antigravity Turbo with `--lang en`, run the doctor check, automate everything possible, and only guide me step-by-step for the OS or Gemini App settings that require manual clicks. Then warm up the background pool and verify everything is ready.
```

> **🪟 Windows Beginner Visual Guide**: Check **[docs/WINDOWS_SETUP.md](docs/WINDOWS_SETUP.md)** for a step-by-step illustrated Windows walkthrough with annotated screenshots.

### 🔄 Already Installed? One-Sentence Update + Self-Healing Smoke Test

Antigravity Turbo includes a **non-blocking 24-hour update check** (silent background refresh, gentle reminder at most once per day) and a **two-layer cross-platform smoke test (`ag-turbo smoke --fix` / `--live`)**. Whenever a new release lands on macOS or Windows, paste this into Antigravity:

```text
Please read INSTALL_BY_AI.md from https://github.com/keepliu28/antigravity-turbo, update Antigravity Turbo to the latest version, and run the cross-platform smoke tests (`ag-turbo smoke --fix` and `--live`). If any minor macOS or Windows environment quirk pops up (paths, UTF-8 encoding, native helper compile, or config), diagnose and fix it locally until everything passes, and only ask me if a manual click is required.
```

> CLI equivalents: `ag-turbo check-update`, `ag-turbo update`, `ag-turbo smoke --fix`, `ag-turbo smoke --live`.

---

## Architecture: Foreground CPU × Background 4-Slot GPU Pool

```mermaid
flowchart LR
    U["Natural Language Prompt<br/>(No /ga needed)"] --> H["ga-auto-router<br/>PreInvocation Hook (<80ms)"]
    H -->|"Tier A: Quick Q&A / UI / Browser / Host Ops"| AGY["Antigravity Foreground<br/>(Presentation & Verification)"]
    H -->|"Tier B: Audits / Web Research / Tests / Refactor"| GA["Gemini App 4-Slot Pool<br/>(Async Background Compute)"]
    H -->|"Tier C: Composite Dual-Core"| PAR["Scatter-Gather"]
    PAR -->|"5ms Async Fan-Out (1-3 jobs)<br/>Auto [重] Heavy Tier"| GA
    PAR -->|"0-Blocking UI / Scaffolding"| AGY
    GA -->|"Structured result.md + Stats"| AGY
    AGY -->|"Auto-update Sidebar Title"| SB["Bilingual Task Kanban<br/>🔄 ✅ ⏸️ ❌ ❔"]
```

---

## What's New vs. Upstream GeminiDock

| Capability | Upstream ([GeminiDock](https://github.com/hejingzhouai/geminidock)) | ⚡ Antigravity Turbo |
| :--- | :--- | :--- |
| **Invocation** | Manual `/ga` or explicit request | **Zero-Slash `PreInvocation` Auto-Router** aware of mounts, live free slots, workload class, and >60k context pressure |
| **Concurrency & All-Media** | Synchronous blocking wait | **Non-Blocking 4-Slot Async MCP v2.1 + All-Media Offload + `.ga-brain` Shared Taste Brain**: offload **Nano Banana 2048px images, Lyria 3.5 music/BGM, TTS voiceover, and batch image/PDF/video inspection** to Gemini App's separate quota; GA reads `.ga-brain/` directly and returns ≤12-line manifest receipts (>95% AGY token savings) |
| **Sidebar Organization** | None | **Bilingual Multi-Stage Kanban (`conv-cli`)**: automatic status icons + chronological stage breadcrumbs (`Task A \| Task B \| Task C`) so switching tasks mid-chat never wipes earlier topics; switch EN/ZH in one sentence |
| **Antigravity Rules** | Minimal dispatch snippet | **Modular Curated Boost Rules** injected inside fenced markers (never overwrites your rules, automatic `.bak` backups) |
| **Onboarding & Updates** | 4 manual terminal steps | **One-Sentence AI Installer + Silent Update Reminder + Self-Healing Smoke Test**: `INSTALL_BY_AI.md`, 24h non-blocking version alerts, `ag-turbo update`, and `ag-turbo smoke --fix/--live` to auto-diagnose & fix macOS/Windows quirks |
| **Telemetry & Watchdog** | Raw task log | **Closed-Loop Watchdog + Auto Cache Guard (`ag-turbo stats` / `clean-cache` / `heal`)**: detects `PreInvocation` triggers vs. actual GA dispatches (`Stop` hook reconciliation + code-13 staggered retry), auto-dismisses 100k-file backup cards, and prunes oldest inactive pure caches (`node_modules`, `.next`, `__pycache__`) before hitting Gemini App's 100,000-file backup limit |

---

## Security & Compliance (Why This Is Not a Reverse Proxy)

- **Zero reverse proxy, zero traffic interception, zero cookie/token extraction.**
- Runs 100% locally against the official Gemini Desktop App (macOS `/Applications/Gemini.app` via `AXUIElement`, or Windows `Gemini.exe` via native Windows `UIAutomation`).
- Fully respects official subscription quotas and rate limits (usage appears normally in Gemini App → Settings → Usage Limits).
- **Responsible use**: Use strictly within your personal legitimate subscription limits; do not multi-account farm or bypass official quotas.

---

## Bilingual Sidebar Task Kanban

Every turn automatically updates Antigravity's left sidebar with a status icon and concise summary:
- **Single-topic chats**: `🔄 Refactor auth middleware`, `✅ Add dual-core tests`, `⏸️ Explore mobile UI`
- **Multi-task chats (chronological breadcrumbs — never lose Task A!)**: When you jump from Task A to Task B and Task C inside the same window, `ag-turbo stage` appends short stage names in order with ` | ` (and guards against accidental overwrites, pinning Stage 1 if a marathon chat exceeds 6 stages):
  - **English**: `✅ Dual-core | Win support | Stage titles`
  - **Chinese**: `✅ 双核分流 | Windows适配 | 侧栏分段总结`
- Switch anytime by saying **"Switch sidebar titles to English"** / **"切回中文"**, or run `ag-turbo lang en|zh`.

---

## Manual Installation

### Requirements
- **Verified Platforms**:
  - **macOS**: Apple Silicon Mac (M1–M4+ `arm64`) & macOS 15 (Sequoia)+ + Xcode Command Line Tools (`xcode-select --install`)
  - **Windows**: Windows 10/11 (x64 / ARM64) with official Windows Gemini Desktop App — uses a clean-room MIT native C# UI Automation helper (`core/uia_helper.cs`, compiled in 1s with built-in `.NET Framework csc.exe`, zero SDK deps) supporting both native Connected Folders (`W1-Local`) and zero-wait UIA Bridge (`W1-Bridge`). See **[docs/WINDOWS_SETUP.md](docs/WINDOWS_SETUP.md)** & **[docs/WINDOWS_ROADMAP.md](docs/WINDOWS_ROADMAP.md)**.
- Official Gemini Desktop App ([download](https://gemini.google.com/app/download?entry_point=top_bar_desktop_button)) signed in with **Task mode** enabled
- Python 3.9+ (zero pip dependencies), Node.js 18+

### Steps
**macOS:**
```bash
git clone https://github.com/keepliu28/antigravity-turbo.git
cd antigravity-turbo
bash install.sh --lang en
```
**Windows (PowerShell):**
```powershell
git clone https://github.com/keepliu28/antigravity-turbo.git
cd antigravity-turbo
powershell -ExecutionPolicy Bypass -File install.ps1 -Lang en
```

1. **macOS Accessibility (macOS only)**: Run `ag-turbo doctor --open-settings`, then enable `~/.local/share/antigravity-turbo/core/gemini-ax-helper` and `/Applications/Antigravity.app`. (Windows UIA requires no Accessibility grant.)
2. **Gemini App Setup**:
   - **macOS**: Open **Gemini.app → Settings → Tasks → Connected Folders** and add your root workspace folder.
   - **Windows**: Follow **[docs/WINDOWS_SETUP.md](docs/WINDOWS_SETUP.md)** (confirm Task mode, Desktop Settings `Ctrl+,`, and click Continue once on the first-run Task onboarding dialog).
3. **Warm up slots & restart Antigravity**:
   ```bash
   ag-turbo doctor
   ag-turbo pool 4
   ```

### Clean Uninstall
```bash
# macOS
bash ~/.local/share/antigravity-turbo/uninstall.sh
```
```powershell
# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\antigravity-turbo\uninstall.ps1"
```

---

## License & Credits

- **Author**: Follow **[@Keep_Liu on X](https://x.com/Keep_Liu)** for Antigravity workflows, dual-core optimization tips, and Windows support updates.
- Built upon **[hejingzhouai/geminidock](https://github.com/hejingzhouai/geminidock)** (MIT License).
- Released under the **[MIT License](LICENSE)**.
