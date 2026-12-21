---
name: gemini-app
description: Antigravity × Gemini App dual-core async & all-media scheduler: offload Nano Banana 2048px image generation, Lyria 3.5 music/BGM, TTS voiceover, multimodal image/PDF/video inspection, coding, refactoring, unit tests, audits, and deep web research to local Gemini App Task mode (4-slot parallel pool, .ga-brain shared taste profiles, [重] heavy-think tier, zero-slash auto-routing, and ≤12-line manifest receipts).
---

# Antigravity × Local Gemini App (GA) Dual-Core & All-Media Scheduler

Offload high-token compute and media-generation workloads to the local official Gemini Desktop App Task mode (macOS `/Applications/Gemini.app` via `AXUIElement`, or Windows `Gemini.exe` via native `UIAutomation`, up to 4 concurrent background slots), keeping Antigravity focused on foreground taste/decisions, authenticated browser workflows, host-privileged commands, and final verification.

> **Anti-Recursion Guard**: Never invoke this skill or the `gemini-app` MCP when running inside Gemini App Task mode itself.

## 1. Automatic Three-Tier Routing (No `/ga` Required)

Paired with the global `ga-auto-router` `PreInvocation` plugin:

| Tier | Workload | Execution |
| :--- | :--- | :--- |
| **Tier A · Foreground** | <30s Q&A, 1–3 file quick fixes, authenticated browser flows (draft-saving/login/screenshots), host privileged cmds (`install`/`git push`/`gh`), high-risk ops, or user says "do it yourself / no GA". | Antigravity directly. |
| **Tier B · Background & Media Factory** | **Nano Banana 2048px image/infographic gen (`profile="image"`)**, **Lyria 3.5 music/BGM & TTS & 16:9/9:16 motion MP4/GIF (`profile="media"`)**, **Google Live Search (`profile="search"`)**, **opt-in YouTube search/summary (`profile="youtube"`, OFF by default for prompt-injection safety)**, batch image/PDF/video inspection, deep web research/price compare, short diagnostic logs (`503`/crash/timeout), >5 file audits/refactors/unit tests, blind review (replaces local `research` subagent), or medium work when context >60k tokens. | `dispatch_async(dir, profile, brief_text)` → single status line → `collect` ≤12-line manifest & verify. |
| **Tier C · Dual-Core Parallel** | Content/PPT/video pipelines (research digestion + drafting + self-check + media assets in GA; human voice calibration + browser draft-saving in AGY), multi-variant UI/prototype arenas, or research + interactive dashboards. | Fire 1–3 parallel `dispatch_async` jobs to GA while Antigravity stays 0-blocking on foreground decisions/UI/verification → `collect` & integrate. |

## 2. Shared Taste Brain (`.ga-brain`) & Zero-Prompt-Tax Protocol

To cut Antigravity prompt & return token burn by **>95%**:
1. Place workspace design/media/style rules in `<workspace-root>/.ga-brain/` (`PROTOCOL.md`, `TASTE-IMAGE.md`, `TASTE-MEDIA.md`, `TASTE-SEARCH.md`, `TASTE-YOUTUBE.md`, `TASTE-UI.md`, `TASTE-XPOST.md`).
2. When calling `dispatch_async(..., profile="image|media|search|youtube|ui|xpost|research|audit|code")`, `mcp_server.py` v2.5 automatically walks up from `dir` to locate `.ga-brain/` and injects a 2-line zero-token pointer telling GA to `client:view_file` the matching taste card directly on **GA's own token budget**.
3. **Shared 5-Switch Config**: Reads `~/.local/state/gemini-desktop/routing_config.json` (`%LOCALAPPDATA%\gemini-desktop\routing_config.json` on Windows) — shared with `magpie-gemini-desktop` (`image`, `music`, `video_gif`, `google_search` ON by default; `youtube` OFF by default for prompt-injection safety).
3. **Drop-Box Manifest Rule**: Antigravity sends only a 2–3 line task brief (topic + target output file path). GA writes finished PNGs/MP3s/WAVs/MP4s/MDs directly to local disk and returns a **≤12-line receipt** in `result.md` (status, file paths + specs, 1–3 line takeaway, next handoff action) ending with `DONE`.

## 3. MCP Tools (`gemini-app` v2.5)

1. **`dispatch_async(dir, brief_text, label, profile, heavy, timeout, conv_id)`** *(Preferred default — 0-blocking)*
   - Pass `profile="image"` for Nano Banana 2048px image gen / Python-rendered diagrams (uses Gemini App's separate quota, 0 AGY image quota).
   - Pass `profile="media"` for Lyria 3.5 BGM (`music_gen`), TTS (`text_to_speech`), 16:9 / 9:16 motion MP4 & 2-pass palette GIF (`image_gen` + `ffmpeg`), or batch image/PDF/video analysis (`client:view_file`). Note: Task mode currently has no native Veo video model.
   - Pass `profile="search"` for real-time Google Search (`google:search` + `google:browse`) with source citations.
   - Pass `profile="youtube"` for YouTube search, transcripts, and video summaries (`youtube_mcp:*` + `google:load_video`, opt-in via shared `youtube` switch).
   - Pass `profile="ui" | "xpost" | "research" | "audit" | "code"` for other workloads; set `heavy=true` for architecture, deep research, root-cause debugging, or blind reviews (auto-prepends `[重]`).
2. **`collect(job_id, wait_sec, include_full_result)`**
   - `wait_sec=0` polls immediately; `wait_sec=120` waits up to 2 minutes and returns the compact `result.md`.
3. **`stats(days=7)`**
   - Returns dual-core metrics: completed jobs, success rate, total GA compute seconds, estimated Antigravity tokens saved, live pool slots, Watchdog trigger-vs-dispatch hit rate, and automatic cache cleanup telemetry.
4. **`heal(dir, force_cache)`**
   - Runs one-click cross-platform GA self-healing: reaps dead-PID pool leases, dismisses stuck 100,000-file backup cards, and prunes oldest inactive pure caches (`node_modules`, `.next`, `__pycache__`) when mounted folders approach the 100k backup limit.
5. **`dispatch` / `followup` / `status`**
   - Fully backwards-compatible synchronous dispatch, conversation follow-up, and status checks (with automatic staggered code-13 retry).

## 4. 1:1 Sticky Session Affinity, Auto-Rollover & Real-Time Title Sync (v2.7)
- **Zero Pre-Warming**: No background `[gapp-pool]` windows are ever spawned on startup, idle, or Hook probes.
- **1 Antigravity Window ↔ 1 Gemini App Task Window**: The first GA task in an Antigravity conversation creates 1 dedicated Gemini task window on demand and records it in `session_bindings.json`; all subsequent GA tasks in that Antigravity window automatically continue in the same Gemini task window (queuing cleanly if 2 jobs fire concurrently, and self-recreating if manually deleted).
- **Automatic Summary Handover on Timeout / 2× Latency Doubling**: Whenever a single bound Gemini window times out (`timeout`/`lost`) or its turn latency doubles (`>= 2.0×` baseline and `>= 30s`), the engine automatically retires the bloated window (without deleting user history), injects the compact carryover summary of recent turns into the next `brief.md`, opens a crisp new Gemini window, and **inherits the exact same synced title**.
- **Real-Time Segmented Title Mirroring**: Whenever `conv-cli` updates the Antigravity sidebar title (`🔄/✅ 任务A | 任务B`), the bound Gemini App conversation title automatically mirrors the exact same status icon and stages. Run `ag-turbo clean` anytime to sweep 0-task test stubs and repair historical titles.

## 5. Seamless Fallback
- Default to the active workspace directory. If an older session hasn't reloaded the `profile` schema yet, include a 1-line `.ga-brain` pointer at the top of `brief_text`.
- On auto-routing, if GA is offline, unmounted, or returns exit code 10/11/13, silently fall back to Antigravity local execution (including built-in `image-generator`) without interrupting the user.
