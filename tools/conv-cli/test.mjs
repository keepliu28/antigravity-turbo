#!/usr/bin/env node
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
const execFileAsync = promisify(execFile);
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  extractConversation,
  formatStages,
  loadLang,
  mergeStages,
  normalizeLang,
  parseTitle,
  resolveSetTitle,
  resolveStageTitle,
  resolveStatus,
  saveLang,
  splitStages,
  syncGeminiSessionTitleBestEffort,
} from "./conv-cli.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const cliPath = path.join(__dirname, "conv-cli.mjs");

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "conv-cli-test-"));
const cfg = path.join(tmpDir, "conv-cli-config.json");

try {
  // 1. Language persistence & normalization
  assert.equal(loadLang(cfg), "zh");
  assert.equal(saveLang("English", cfg), "en");
  assert.equal(loadLang(cfg), "en");
  assert.equal(saveLang("中文", cfg), "zh");
  assert.equal(loadLang(cfg), "zh");

  assert.equal(normalizeLang("en"), "en");
  assert.equal(normalizeLang("zh"), "zh");
  assert.equal(normalizeLang("fr"), "");

  // 2. Status resolution
  assert.equal(resolveStatus("进行中")?.icon, "🔄");
  assert.equal(resolveStatus("in_progress")?.icon, "🔄");
  assert.equal(resolveStatus("done")?.icon, "✅");
  assert.equal(resolveStatus("已完成")?.icon, "✅");
  assert.equal(resolveStatus("paused")?.icon, "⏸️");
  assert.equal(resolveStatus("dropped")?.icon, "❌");
  assert.equal(resolveStatus("pending")?.icon, "❔");
  assert.equal(resolveStatus("invalid"), null);

  // 3. Stage parsing & separator normalization (preserve slashes inside terms like macOS/Win)
  assert.deepEqual(splitStages("双核分流 | macOS/Win适配｜侧栏总结 / 推文宣传 → 发布"), [
    "双核分流",
    "macOS/Win适配",
    "侧栏总结",
    "推文宣传",
    "发布",
  ]);
  assert.deepEqual(splitStages("Task A | task a | Task B"), ["Task A", "Task B"]);

  const p1 = parseTitle("🔄 Build dual-core router | Win support");
  assert.equal(p1.status?.key, "in_progress");
  assert.equal(p1.name, "Build dual-core router | Win support");
  assert.deepEqual(p1.stages, ["Build dual-core router", "Win support"]);

  const p2 = parseTitle("Raw untitled chat");
  assert.equal(p2.status, null);
  assert.equal(p2.name, "Raw untitled chat");
  assert.deepEqual(p2.stages, ["Raw untitled chat"]);

  // 4. Multi-stage merging, deduplication & pin-first compaction (>6 stages)
  assert.equal(
    resolveStageTitle("🔄 任务A", "任务B"),
    "任务A | 任务B",
  );
  assert.equal(
    resolveStageTitle("✅ 任务A | 任务B", "任务C"),
    "任务A | 任务B | 任务C",
  );
  // Deduplicate returning to an earlier stage
  assert.equal(
    resolveStageTitle("✅ 任务A | 任务B", "任务A"),
    "任务A | 任务B",
  );
  // Empty / brand-new conversation starts cleanly with Stage 1
  assert.equal(resolveStageTitle("", "任务A"), "任务A");
  // Compaction > 6 stages pins Stage 1 (original topic) + ellipsis + latest 4 stages
  assert.deepEqual(
    mergeStages(["A", "B", "C", "D", "E", "F"], ["G"], 6),
    ["A", "…", "D", "E", "F", "G"],
  );
  // Subsequent stage preserves ellipsis & Stage 1
  assert.deepEqual(
    mergeStages(["A", "…", "D", "E", "F", "G"], ["H"], 6),
    ["A", "…", "E", "F", "G", "H"],
  );
  // Duplicate after ellipsis stays idempotent
  assert.deepEqual(
    mergeStages(["A", "…", "D", "E", "F", "G"], ["G"], 6),
    ["A", "…", "D", "E", "F", "G"],
  );
  assert.equal(formatStages(["A", "B", "C"]), "A | B | C");

  // 5. set anti-overwrite guard vs explicit multi-stage vs --replace
  // Single-stage chat: refining single title updates in place
  assert.equal(resolveSetTitle("🔄 排查登录超时", "修复登录超时"), "修复登录超时");
  // Multi-stage chat: single-stage set WITHOUT --replace preserves history & appends instead of wiping Task A!
  assert.equal(
    resolveSetTitle("✅ 双核分流 | Windows适配", "侧栏分段总结"),
    "双核分流 | Windows适配 | 侧栏分段总结",
  );
  // Multi-stage chat: explicit multi-stage set normalizes & writes full breadcrumb (e.g. EN translation)
  assert.equal(
    resolveSetTitle("✅ 双核分流 | Windows适配", "Dual-core｜Win support"),
    "Dual-core | Win support",
  );
  // Multi-stage chat: --replace explicitly resets the whole title
  assert.equal(
    resolveSetTitle("✅ 双核分流 | Windows适配", "全新主题", { replace: true }),
    "全新主题",
  );
  // Real Antigravity GetConversation returns top-level conversation object; also support wrapped { conversation }
  assert.equal(extractConversation({ id: "c1", annotations: { title: "🔄 A" } }).annotations.title, "🔄 A");
  assert.equal(extractConversation({ conversation: { id: "c1", annotations: { title: "🔄 B" } } }).annotations.title, "🔄 B");

  // 6. End-to-end CLI flow against mock ConversationService HTTP server
  const state = {
    "conv-1": {
      id: "conv-1",
      annotations: { title: "" },
      state: { summary: "Original prompt", runState: "RUN_STATE_IDLE", updateTime: new Date().toISOString() },
    },
  };

  const server = http.createServer((req, res) => {
    let body = "";
    req.on("data", (chunk) => { body += chunk; });
    req.on("end", () => {
      const payload = JSON.parse(body || "{}");
      res.setHeader("Content-Type", "application/json");
      if (req.url?.endsWith("/GetConversation")) {
        const conv = state[payload.conversationId];
        // Match real Antigravity ConversationService/GetConversation top-level JSON shape
        res.end(JSON.stringify(conv));
        return;
      }
      if (req.url?.endsWith("/UpdateConversation")) {
        state[payload.conversationId].annotations.title = payload.annotations.title;
        res.end(JSON.stringify(state[payload.conversationId]));
        return;
      }
      if (req.url?.endsWith("/ListConversations")) {
        res.end(JSON.stringify({ conversations: Object.values(state) }));
        return;
      }
      res.statusCode = 404;
      res.end("{}");
    });
  });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address();
  const cliEnv = {
    ...process.env,
    AG_TURBO_CONV_CONFIG: cfg,
    ANTIGRAVITY_LS_ADDRESS: `127.0.0.1:${port}`,
    ANTIGRAVITY_CSRF_TOKEN: "test-token",
    ANTIGRAVITY_CONVERSATION_ID: "conv-1",
  };
  const runCli = async (...cliArgs) => {
    const { stdout } = await execFileAsync(process.execPath, [cliPath, ...cliArgs], { env: cliEnv, encoding: "utf8" });
    return stdout.trim();
  };

  try {
    // Turn 1: initial single task A
    await runCli("set", "self", "in_progress", "双核分流");
    assert.equal(state["conv-1"].annotations.title, "🔄 双核分流");

    // Turn 2: switch to task B via stage -> preserves A!
    await runCli("stage", "self", "in_progress", "Windows适配");
    assert.equal(state["conv-1"].annotations.title, "🔄 双核分流 | Windows适配");

    // Turn 3: accidental single-stage set -> guard preserves A & B and appends C!
    await runCli("set", "self", "done", "侧栏分段总结");
    assert.equal(state["conv-1"].annotations.title, "✅ 双核分流 | Windows适配 | 侧栏分段总结");

    // Turn 4: status only flips icon, keeps all stages
    await runCli("status", "self", "paused");
    assert.equal(state["conv-1"].annotations.title, "⏸️ 双核分流 | Windows适配 | 侧栏分段总结");

    // Turn 5: dump includes stages array
    const dumped = JSON.parse(await runCli("dump"));
    assert.deepEqual(dumped[0].stages, ["双核分流", "Windows适配", "侧栏分段总结"]);

    // Turn 6: explicit --replace resets title cleanly
    await runCli("set", "self", "done", "--replace", "重置单主题");
    assert.equal(state["conv-1"].annotations.title, "✅ 重置单主题");

    // Turn 7: real-time Gemini bound session title mirroring updates session_bindings.json & agy_active_session.json
    const gaState = fs.mkdtempSync(path.join(os.tmpdir(), "conv-cli-ga-sync-"));
    try {
      fs.writeFileSync(
        path.join(gaState, "agy_active_session.json"),
        JSON.stringify({ conv_id: "conv-1", title: "旧标题", cwd: "/mock/ws" }),
        "utf8",
      );
      fs.writeFileSync(
        path.join(gaState, "session_bindings.json"),
        JSON.stringify({
          bindings: {
            "agy:conv-1::/mock/ws::u1": {
              session_key: "agy:conv-1",
              conv_id: "sidebar.conversation.c_demo1",
              mount_dir: "/mock/ws",
              user_alias: "u1",
              desired_title: "🔄 旧标题",
              synced_title: "🔄 旧标题",
              turns: 1,
            },
          },
        }),
        "utf8",
      );
      const synced = syncGeminiSessionTitleBestEffort("conv-1", "✅ 双核架构 | 实时同步", {
        stateDir: gaState,
        spawnSyncWorker: false,
      });
      assert.equal(synced, true);
      // conv-cli must NOT locklessly mutate session_bindings.json directly (avoid clobbering concurrent conv_id bind)
      const untouchedBind = JSON.parse(fs.readFileSync(path.join(gaState, "session_bindings.json"), "utf8"));
      assert.equal(untouchedBind.bindings["agy:conv-1::/mock/ws::u1"].conv_id, "sidebar.conversation.c_demo1");
      const perSession = JSON.parse(fs.readFileSync(path.join(gaState, "agy_sessions", "conv-1.json"), "utf8"));
      assert.equal(perSession.title, "✅ 双核架构 | 实时同步");
      const updatedBeacon = JSON.parse(fs.readFileSync(path.join(gaState, "agy_active_session.json"), "utf8"));
      assert.equal(updatedBeacon.title, "✅ 双核架构 | 实时同步");
    } finally {
      fs.rmSync(gaState, { recursive: true, force: true });
    }
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }

  console.log("ALL CONV-CLI TESTS PASSED!");
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}
