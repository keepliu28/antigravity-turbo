#!/usr/bin/env node
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import {
  buildDeepThinkPreRouteNotice,
  buildProactiveRadarNotice,
  compareSemver,
  decideRoute,
  evaluateMidTurnWatchdog,
  evaluateUpdateReminder,
  hasGaDispatchedSince,
  matchMountedDir,
  readAntigravityConvTitle,
  readPoolSnapshot,
  reconcileTurnOnStop,
  spawnAutoHealIfNeeded,
  writeAntigravitySessionBeacon,
} from "./hook.mjs";

const MOCK_POOL = { exists: true, total: 4, idle: 4, busy: 0, deadBusy: 0, mounts: ["/mock/workspace"] };
const CWD = "/mock/workspace/my-app";

// 1. Tier A (silent): quick Q&A, bare why, quick local git/shell ops, meta commands, privileged ops, pure code/debug/shared-project engineering, explicit local override
for (const text of [
  "你好",
  "thanks",
  "1+1=?",
  "这个是为社么",
  "这个是为什么？",
  "什么意思",
  "git status",
  "git diff",
  "看看 git 状态",
  "推到 github",
  "看下双核战报",
  "清理缓存",
  "我要英文的",
  "switch sidebar titles to English",
  "git push origin main",
  "帮我全仓重构，但你直接做",
  "Refactor the auth module, do it yourself",
  "帮我全仓排查登录超时原因",
  "Write unit tests and regression tests for the billing module",
  "为什么503不通了",
  "Check these config files for timeout values and ports",
]) {
  const res = decideRoute({ inputText: text, cwd: CWD, pool: MOCK_POOL, appRunning: true, contextTokens: 10000 });
  assert.equal(res.route, "A", `Expected A for "${text}", got ${res.route}`);
  assert.equal(res.message, "");
}

// 2. Tier B (Chinese + English research / creative / GA-domain heavy)
for (const [text, expectHeavy] of [
  ["Deep dive competitor research on local AI coding tools", true],
  ["深度调研海外独立开发者的出海增长案例", true],
]) {
  const res = decideRoute({ inputText: text, cwd: CWD, pool: MOCK_POOL, appRunning: true, contextTokens: 12000 });
  assert.equal(res.route, "B", `Expected B for "${text}", got ${res.route}`);
  assert.equal(res.heavy, expectHeavy);
}

// 3. Tier C (Dual-core parallel: research/UI + display)
for (const text of [
  "深度调研这 3 个开源框架并帮我做一个高颜值前端对比看板",
  "帮我做一套高颜值 UI 交互原型看板并对比 3 个设计方案",
]) {
  const res = decideRoute({ inputText: text, cwd: CWD, pool: MOCK_POOL, appRunning: true, contextTokens: 15000 });
  assert.equal(res.route, "C", `Expected C for "${text}", got ${res.route}`);
  assert.equal(res.heavy, true);
}

// 4. Mode off vs explicit force GA
assert.equal(
  decideRoute({ inputText: "全仓重构这个项目", cwd: CWD, pool: MOCK_POOL, appRunning: true, mode: "off" }).route,
  "A",
);
assert.equal(
  decideRoute({ inputText: "丢后台跑一下单测", cwd: CWD, pool: MOCK_POOL, appRunning: true, mode: "off" }).route,
  "FORCE_B",
);

// 5. High-context dynamic throttle (>60k tokens): GA-domain research offloads, pure code stays in Antigravity
assert.equal(
  decideRoute({
    inputText: "Deep dive competitor research on pricing tiers and docs",
    cwd: CWD,
    pool: MOCK_POOL,
    appRunning: true,
    contextTokens: 75000,
    mode: "aggressive",
  }).route,
  "B",
);
assert.equal(
  decideRoute({
    inputText: "Check these config files for timeout values and ports",
    cwd: CWD,
    pool: MOCK_POOL,
    appRunning: true,
    contextTokens: 75000,
    mode: "aggressive",
  }).route,
  "A",
);

// 6. Unmounted / Offline / Full pool graceful silent fallback
assert.equal(decideRoute({ inputText: "Refactor everything", cwd: "/tmp/other", pool: MOCK_POOL, appRunning: true }).route, "A");
assert.equal(decideRoute({ inputText: "Refactor everything", cwd: CWD, pool: MOCK_POOL, appRunning: false }).route, "A");
assert.equal(
  decideRoute({
    inputText: "Refactor everything",
    cwd: CWD,
    pool: { exists: true, total: 4, idle: 0, busy: 4, mounts: ["/mock/workspace"] },
    appRunning: true,
  }).route,
  "A",
);

// 7. Media Factory (Nano Banana image / Lyria 3.5 music / TTS / 2D motion) & Content Dual-Core & Short Diag
const imgRes = decideRoute({ inputText: "帮我画一张暖米纸贴纸风封面底图", cwd: CWD, pool: MOCK_POOL, appRunning: true });
assert.equal(imgRes.route, "B");
assert.equal(imgRes.profile, "image");

const bgmRes = decideRoute({ inputText: "做一段 30 秒科技口播背景音乐 BGM", cwd: CWD, pool: MOCK_POOL, appRunning: true });
assert.equal(bgmRes.route, "B");
assert.equal(bgmRes.profile, "media");

const xpostRes = decideRoute({ inputText: "/xpost 写篇双核提效实战长文", cwd: CWD, pool: MOCK_POOL, appRunning: true });
assert.equal(xpostRes.route, "C");
assert.equal(xpostRes.profile, "xpost");

const pptRes = decideRoute({ inputText: "帮我做一份产品发布 PPT 幻灯片", cwd: CWD, pool: MOCK_POOL, appRunning: true });
assert.equal(pptRes.route, "C");

const shortPriceRes = decideRoute({ inputText: "最低价com域名", cwd: CWD, pool: MOCK_POOL, appRunning: true });
assert.equal(shortPriceRes.route, "B");
assert.equal(shortPriceRes.profile, "research");

// Pure browser login / screenshot stays Tier A
assert.equal(decideRoute({ inputText: "打开网页登录账号", cwd: CWD, pool: MOCK_POOL, appRunning: true }).route, "A");

// 8. Cross-platform Windows drive-letter case, deepest mount & root matching
assert.equal(matchMountedDir("e:\\code\\my-app", ["E:\\", "E:\\Code"]), "E:\\Code");
assert.equal(matchMountedDir("E:\\Code", ["e:\\code\\"]), "e:\\code\\");
assert.equal(matchMountedDir("E:\\Code\\sub\\proj", ["E:\\"]), "E:\\");
assert.equal(matchMountedDir("D:\\Other\\proj", ["E:\\Code"]), "");
assert.equal(matchMountedDir("E:\\Any\\Proj", ["*", "E:\\Any"]), "E:\\Any");
assert.equal(matchMountedDir("E:\\Any\\Proj", ["*"]), "*");

// 9. Update/smoke prompts stay Tier A (Antigravity foreground) + semver reminder cooldown
for (const text of ["帮我更新 Antigravity Turbo 并跑冒烟测试", "检查有没有新版本", "update antigravity-turbo and run smoke test"]) {
  const res = decideRoute({ inputText: text, cwd: CWD, pool: MOCK_POOL, appRunning: true });
  assert.equal(res.route, "A", `Expected A for "${text}", got ${res.route}`);
}
assert.equal(compareSemver("2.2.0", "2.1.9"), 1);
assert.equal(compareSemver("2.2.0", "2.2.0"), 0);
assert.equal(compareSemver("2.1.0", "2.2.0"), -1);

const now = 1_700_000_000_000;
assert.equal(evaluateUpdateReminder({ localVersion: "2.2.0", cache: { latestVersion: "2.2.0" }, nowMs: now }).shouldNotify, false);
const notify1 = evaluateUpdateReminder({ localVersion: "2.1.0", cache: { latestVersion: "2.2.0" }, nowMs: now });
assert.equal(notify1.shouldNotify, true);
assert.ok(notify1.notice.includes("v2.2.0"));
const notify2 = evaluateUpdateReminder({
  localVersion: "2.1.0",
  cache: { latestVersion: "2.2.0", lastNotifiedAt: now - 3600_000, lastNotifiedVersion: "2.2.0" },
  nowMs: now,
});
assert.equal(notify2.shouldNotify, false);
const notify3 = evaluateUpdateReminder({
  localVersion: "2.1.0",
  cache: { latestVersion: "2.3.0", lastNotifiedAt: now - 3600_000, lastNotifiedVersion: "2.2.0" },
  nowMs: now,
});
assert.equal(notify3.shouldNotify, true);

// 10. Closed-loop Watchdog: trigger -> mid-turn nudge -> Stop reconciliation (dispatched vs missed vs FORCE_B block)
const tmpState = fs.mkdtempSync(path.join(os.tmpdir(), "ga-watchdog-test-"));
try {
  const trig = {
    triggerId: "tr-test-1",
    convId: "conv-1",
    tsMs: now,
    route: "B",
    profile: "research",
    heavy: true,
    targetDir: CWD,
    nudged: false,
    reconciled: false,
  };

  // No dispatch yet + healthy pool -> mid-turn Watchdog injects corrective nudge
  const wd1 = evaluateMidTurnWatchdog({
    activeTrigger: trig,
    pool: MOCK_POOL,
    appRunning: true,
    stateDir: tmpState,
    nowMs: now + 3000,
  });
  assert.equal(wd1.shouldInject, true);
  assert.ok(wd1.message.includes("GA-WATCHDOG"));

  // Stop without dispatch -> records missed + model_bypassed
  const stopMiss = reconcileTurnOnStop({
    activeTrigger: trig,
    payload: { modelName: "claude-opus", terminationReason: "NO_TOOL_CALL" },
    pool: MOCK_POOL,
    appRunning: true,
    stateDir: tmpState,
    nowMs: now + 5000,
  });
  assert.equal(stopMiss.output.decision, "allow");
  assert.equal(stopMiss.reconcileEvent.outcome, "missed");
  assert.equal(stopMiss.reconcileEvent.miss_reason, "model_bypassed");

  // FORCE_B bypassed -> Stop blocks termination once with decision: "continue", and never loops when forcedContinue is true
  const forceTrig = { ...trig, triggerId: "tr-force-1", route: "FORCE_B", forcedContinue: false };
  const stopForce = reconcileTurnOnStop({
    activeTrigger: forceTrig,
    payload: { modelName: "gemini-4-carbon", terminationReason: "NO_TOOL_CALL", continuationActive: false },
    pool: MOCK_POOL,
    appRunning: true,
    stateDir: tmpState,
    nowMs: now + 5000,
  });
  assert.equal(stopForce.output.decision, "continue");
  assert.equal(stopForce.markForcedContinue, true);
  assert.equal(stopForce.reconcileEvent.outcome, "forced_continue");

  const stopForceSecond = reconcileTurnOnStop({
    activeTrigger: { ...forceTrig, forcedContinue: true },
    payload: { modelName: "gemini-4-carbon", terminationReason: "NO_TOOL_CALL", continuationActive: false },
    pool: MOCK_POOL,
    appRunning: true,
    stateDir: tmpState,
    nowMs: now + 5500,
  });
  assert.equal(stopForceSecond.output.decision, "allow");
  assert.equal(stopForceSecond.markReconciled, true);

  // spawnAutoHealIfNeeded with non-existent python binary must never throw unhandled ENOENT on nextTick
  spawnAutoHealIfNeeded({
    targetDir: CWD,
    reason: "test_enoent_guard",
    stateDir: tmpState,
    pythonBin: "/nonexistent/python-enoent-test-bin",
  });

  // Code 13 dispatch error -> triggers shouldHeal: true + dispatch_error_code_13
  fs.writeFileSync(
    path.join(tmpState, "last_dispatch_error.json"),
    JSON.stringify({ ts_ms: now + 1000, returncode: 13, error: "pool busy" }),
    "utf8",
  );
  const stopErr = reconcileTurnOnStop({
    activeTrigger: trig,
    payload: { modelName: "gemini-4-neon" },
    pool: MOCK_POOL,
    appRunning: true,
    stateDir: tmpState,
    nowMs: now + 6000,
  });
  assert.equal(stopErr.shouldHeal, true);
  assert.equal(stopErr.reconcileEvent.miss_reason, "dispatch_error_code_13");

  // Once last_dispatch.json receipt exists -> hasGaDispatchedSince === true & Stop reconciles "dispatched"
  fs.writeFileSync(
    path.join(tmpState, "last_dispatch.json"),
    JSON.stringify({ ts_ms: now + 2000, mode: "async", dir: CWD }),
    "utf8",
  );
  assert.equal(hasGaDispatchedSince(trig, { stateDir: tmpState }).dispatched, true);
  const stopHit = reconcileTurnOnStop({
    activeTrigger: trig,
    payload: { modelName: "gemini-4-neon" },
    pool: MOCK_POOL,
    appRunning: true,
    stateDir: tmpState,
    nowMs: now + 7000,
  });
  assert.equal(stopHit.reconcileEvent.outcome, "dispatched");

  // Proactive radar detects recent dispatch failure spike & 2h cooldown deduplicates
  const hmFile = path.join(tmpState, "helper_metrics.jsonl");
  const nowSec = now / 1000;
  const writeHm = (rows) => fs.writeFileSync(hmFile, rows.map((r) => JSON.stringify(r)).join("\n") + "\n", "utf8");
  // Already recovered (latest dispatch ok) => stay quiet, no stale alarm (12-18 false alarm guard)
  writeHm([
    { ts: nowSec - 60, subcmd: "dispatch", duration_sec: 1.2, ok: true, code: 0 },
    { ts: nowSec - 50, subcmd: "dispatch", duration_sec: 15.0, ok: false, code: 13 },
    { ts: nowSec - 40, subcmd: "dispatch", duration_sec: 14.0, ok: false, code: 13 },
    { ts: nowSec - 30, subcmd: "dispatch", duration_sec: 1.0, ok: true, code: 0 },
  ]);
  assert.equal(buildProactiveRadarNotice({ stateDir: tmpState, nowMs: now, appRunning: false }), "", "radar must not alarm after recovery");
  writeHm([
    { ts: nowSec - 60, subcmd: "dispatch", duration_sec: 1.2, ok: true, code: 0 },
    { ts: nowSec - 50, subcmd: "dispatch", duration_sec: 1.0, ok: true, code: 0 },
    { ts: nowSec - 40, subcmd: "dispatch", duration_sec: 15.0, ok: false, code: 13 },
    { ts: nowSec - 30, subcmd: "dispatch", duration_sec: 14.0, ok: false, code: 13 },
  ]);
  const radar1 = buildProactiveRadarNotice({ stateDir: tmpState, nowMs: now, appRunning: false });
  assert.match(radar1, /PROACTIVE-RADAR/);
  assert.match(radar1, /失败2次/);
  const radar2 = buildProactiveRadarNotice({ stateDir: tmpState, nowMs: now + 5000, appRunning: false });
  assert.equal(radar2, "", "radar must respect 2h cooldown for identical signature");

  // 11. Zero-latency Deep-Think PreInvocation inline router (self-contained mock skillDir so clean Windows/macOS CI runners pass without host ~/.gemini skills!)
  const mockDtDir = fs.mkdtempSync(path.join(os.tmpdir(), "ga-dt-skill-"));
  try {
    fs.mkdirSync(path.join(mockDtDir, "scripts"), { recursive: true });
    fs.writeFileSync(
      path.join(mockDtDir, "scripts", "dt.mjs"),
      `export function runRoute(text) {
        if (/打磨成高水平\\s*Prompt/i.test(text)) {
          return { ok: true, mode: "M1", state: "explore", explicit: false, readRefs: ["references/align.md"], askOptions: [] };
        }
        if (/还没想好.*提前做好/.test(text)) {
          return {
            ok: true,
            mode: "M3",
            state: "explore",
            explicit: false,
            antiJumpStartTriggered: true,
            readRefs: ["references/spike.md"],
            askOptions: ["(Recommended) 先对比方案", "不用先梳理，按常规方式直接开干"],
          };
        }
        if (/^\\/deep-think\\s+M3/i.test(text)) {
          return { ok: true, mode: "M3", state: "execute", explicit: true, readRefs: ["references/spike.md", "references/red-team.md"], askOptions: [] };
        }
        return { ok: true, mode: "ignore", state: "ignore", readRefs: [] };
      }\n`,
      "utf8",
    );
    const dtIgnore = await buildDeepThinkPreRouteNotice({ inputText: "git status", cwd: "/tmp/unmounted", skillDir: mockDtDir });
    assert.equal(dtIgnore, "", "trivial command must stay silent");
    const dtXpostDefer = await buildDeepThinkPreRouteNotice({ inputText: "/xpost 写篇推文", cwd: "/tmp/unmounted", skillDir: mockDtDir });
    assert.equal(dtXpostDefer, "", "explicit /xpost must defer cleanly without collision");
    const dtForceGaDefer = await buildDeepThinkPreRouteNotice({
      inputText: "丢给 GA 后台跑一下思路卡死破界调研",
      cwd: "/tmp/unmounted",
      skillDir: mockDtDir,
    });
    assert.equal(dtForceGaDefer, "", "explicit FORCE_B GA offload must never inject conflicting explore stop");
    const dtM1 = await buildDeepThinkPreRouteNotice({
      inputText: "先别改代码，帮我把这段大白话打磨成高水平 Prompt：自动归档发票",
      cwd: "/tmp/unmounted",
      skillDir: mockDtDir,
    });
    assert.match(dtM1, /\[DEEP-THINK·0ms预路由\]/);
    assert.match(dtM1, /mode=M1/);
    assert.match(dtM1, /align\.md/);

    const dtMixed = await buildDeepThinkPreRouteNotice({
      inputText: "我还没想好要不要换架构，你先看看怎么弄，当然也可以提前做好",
      cwd: "/tmp/unmounted",
      skillDir: mockDtDir,
    });
    assert.match(dtMixed, /state=explore/);
    assert.match(dtMixed, /防抢跑护栏/);
    assert.match(dtMixed, /ask_question/);

    const dtExplicitExec = await buildDeepThinkPreRouteNotice({
      inputText: "/deep-think M3 用原生流程做一套并发状态机",
      cwd: "/tmp/unmounted",
      skillDir: mockDtDir,
    });
    assert.match(dtExplicitExec, /mode=M3/);
    assert.match(dtExplicitExec, /state=execute/);
    assert.match(dtExplicitExec, /spike\.md/);
    assert.match(dtExplicitExec, /red-team\.md/);
  } finally {
    fs.rmSync(mockDtDir, { recursive: true, force: true });
  }

  // 12. Zero-Prewarm Session-Bound Mode: connected_mounts.json keeps auto-router active with 0 idle slots, and Stop never spawns heal when busy === 0
  const zeroSlotState = fs.mkdtempSync(path.join(os.tmpdir(), "ga-zeroslot-"));
  try {
    fs.writeFileSync(
      path.join(zeroSlotState, "connected_mounts.json"),
      JSON.stringify({ mounts: ["/mock/workspace"], updated_ts: Date.now() / 1000 }),
      "utf8",
    );
    const snapZero = readPoolSnapshot(path.join(zeroSlotState, "conv_pool.json"));
    assert.equal(snapZero.exists, true);
    assert.equal(snapZero.idle, 1, "connected mount with 0 busy jobs must allow lazy on-demand session creation");
    assert.deepEqual(snapZero.mounts, ["/mock/workspace"]);

    writeAntigravitySessionBeacon({ convId: "conv-zero-1", cwd: CWD, stateDir: zeroSlotState });
    const beacon = JSON.parse(fs.readFileSync(path.join(zeroSlotState, "agy_active_session.json"), "utf8"));
    assert.equal(beacon.conv_id, "conv-zero-1");
    assert.equal(beacon.cwd, CWD);
    assert.equal(typeof readAntigravityConvTitle("non-existent-conv-id"), "string");

    const stopZeroIdle = reconcileTurnOnStop({
      activeTrigger: trig,
      payload: { modelName: "gemini-4-carbon", terminationReason: "NO_TOOL_CALL" },
      pool: { exists: true, total: 0, idle: 0, busy: 0, mounts: ["/mock/workspace"] },
      appRunning: true,
      stateDir: zeroSlotState,
      nowMs: now + 9000,
    });
    assert.equal(stopZeroIdle.shouldHeal, false, "0 idle + 0 busy must NEVER trigger background pre-warm heal");
  } finally {
    fs.rmSync(zeroSlotState, { recursive: true, force: true });
  }
} finally {
  fs.rmSync(tmpState, { recursive: true, force: true });
}

console.log("ALL PORTABLE GA-AUTO-ROUTER & WATCHDOG TESTS PASSED!");
