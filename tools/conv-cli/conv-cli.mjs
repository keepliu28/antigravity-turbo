#!/usr/bin/env node
// conv-cli: Antigravity 左侧会话自动命名、分段足迹与双语状态看板（中文 / English 一键切换）
// 用法 / Usage:
//   conv-cli lang [zh|en]                                查看或切换左侧标题与清单语言（默认 zh）
//   conv-cli set <id|self> <status> [--replace] <title>  设置状态与标题（多阶段会话默认保留前序阶段，防误覆盖）
//   conv-cli stage <id|self> <status> <stage-title>      同窗口切换新任务时按先后顺序追加阶段简称（别名: append / add）
//   conv-cli status <id|self> <status>                   只改状态图标，完整保留全部阶段标题
//   conv-cli list [--all] [--group]                      按最近更新时间列出全部会话与状态统计
//   conv-cli dump                                        导出 JSON（id、title、stages、first、run、updated）
// 需在 Antigravity 终端内运行（依赖 ANTIGRAVITY_LS_ADDRESS / ANTIGRAVITY_CSRF_TOKEN）。

import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const CONFIG_PATH =
  process.env.AG_TURBO_CONV_CONFIG ||
  path.join(os.homedir(), ".gemini", "antigravity", "scratch", "conv-cli-config.json");

export const STAGE_SEPARATOR = " | ";
export const MAX_STAGES = 6;
const ELLIPSIS = "…";
const STAGE_SPLIT_RE = /\s*[|｜→]\s*|\s+\/\s+/;

export const CANONICAL_STATUSES = [
  { key: "in_progress", icon: "🔄", zh: "进行中", en: "In Progress", aliases: ["进行中", "in_progress", "in-progress", "doing", "active", "running", "wip"] },
  { key: "pending", icon: "❔", zh: "待定", en: "Pending", aliases: ["待定", "pending", "todo", "tbd", "open"] },
  { key: "paused", icon: "⏸️", zh: "搁置", en: "Paused", aliases: ["搁置", "paused", "hold", "on_hold", "blocked"] },
  { key: "done", icon: "✅", zh: "已完成", en: "Done", aliases: ["已完成", "完成", "done", "completed", "finished"] },
  { key: "dropped", icon: "❌", zh: "放弃", en: "Dropped", aliases: ["放弃", "取消", "dropped", "canceled", "cancelled", "abandoned"] },
];

const UNTAGGED = { key: "untagged", icon: "·", zh: "未整理", en: "Untagged" };

export function normalizeLang(raw) {
  const s = String(raw || "").trim().toLowerCase();
  if (["en", "english", "eng", "英文", "英语"].includes(s)) return "en";
  if (["zh", "cn", "zh-cn", "chinese", "中文", "汉语"].includes(s)) return "zh";
  return "";
}

export function loadLang(configPath = CONFIG_PATH) {
  const envLang = normalizeLang(process.env.AG_TURBO_LANG);
  if (envLang) return envLang;
  try {
    const raw = JSON.parse(fs.readFileSync(configPath, "utf8"));
    return normalizeLang(raw?.lang) || "zh";
  } catch {
    return "zh";
  }
}

export function saveLang(lang, configPath = CONFIG_PATH) {
  const norm = normalizeLang(lang);
  if (!norm) throw new Error("Language must be 'zh' or 'en'");
  fs.mkdirSync(path.dirname(configPath), { recursive: true });
  fs.writeFileSync(configPath, JSON.stringify({ lang: norm, updatedAt: new Date().toISOString() }, null, 2), "utf8");
  return norm;
}

export function resolveStatus(input) {
  const s = String(input || "").trim().toLowerCase();
  return CANONICAL_STATUSES.find((item) => item.aliases.some((a) => a.toLowerCase() === s)) || null;
}

export function splitStages(raw = "") {
  const parts = String(raw || "")
    .split(STAGE_SPLIT_RE)
    .map((s) => s.trim())
    .filter(Boolean);
  const out = [];
  const seen = new Set();
  for (const p of parts) {
    if (p === ELLIPSIS || p === "...") {
      if (!out.includes(ELLIPSIS)) out.push(ELLIPSIS);
      continue;
    }
    const key = p.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(p);
  }
  return out;
}

export function mergeStages(existingStages = [], incomingStages = [], maxStages = MAX_STAGES) {
  const limit = Math.max(3, Number(maxStages) || MAX_STAGES);
  let hadEllipsis = false;
  const real = [];
  const seen = new Set();

  for (const s of [...existingStages, ...incomingStages]) {
    const clean = String(s || "").trim();
    if (!clean) continue;
    if (clean === ELLIPSIS || clean === "...") {
      hadEllipsis = true;
      continue;
    }
    const key = clean.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    real.push(clean);
  }

  if (real.length === 0) return [];
  if (real.length > limit || (hadEllipsis && real.length >= 3)) {
    const tailCount = Math.max(1, limit - 2);
    const tail = real.slice(1).slice(-tailCount);
    return [real[0], ELLIPSIS, ...tail];
  }
  return real;
}

export function formatStages(stages = [], maxStages = MAX_STAGES) {
  return mergeStages([], stages, maxStages).join(STAGE_SEPARATOR);
}

export function parseTitle(title = "") {
  const raw = String(title || "");
  const hit = CANONICAL_STATUSES.find((item) => raw.startsWith(item.icon));
  if (hit) {
    const name = raw.slice(hit.icon.length).trim();
    return { status: hit, icon: hit.icon, name, stages: splitStages(name) };
  }
  const name = raw.trim();
  return { status: null, icon: null, name, stages: splitStages(name) };
}

export function resolveStageTitle(existingTitle, incomingName, options = {}) {
  const maxStages = options.maxStages ?? MAX_STAGES;
  const incomingStages = splitStages(incomingName);
  if (incomingStages.length === 0) throw new Error("Stage title cannot be empty");
  const existing = parseTitle(existingTitle || "");
  const merged = mergeStages(existing.stages, incomingStages, maxStages);
  return merged.join(STAGE_SEPARATOR);
}

export function resolveSetTitle(existingTitle, incomingName, options = {}) {
  const { replace = false, maxStages = MAX_STAGES } = options;
  const incomingStages = splitStages(incomingName);
  if (incomingStages.length === 0) throw new Error("Title cannot be empty");
  if (replace || incomingStages.length > 1) {
    return formatStages(incomingStages, maxStages);
  }
  const existing = parseTitle(existingTitle || "");
  // 防误覆盖护栏：若当前会话已积累多个阶段，单段 set 默认追加保留前序阶段，避免丢失初始任务 A
  if (existing.status && existing.stages.length >= 2) {
    return mergeStages(existing.stages, incomingStages, maxStages).join(STAGE_SEPARATOR);
  }
  return incomingStages[0];
}

export function formatAgo(t, lang = "zh") {
  if (!t) return lang === "en" ? "unknown" : "未知";
  const m = Math.max(0, Math.floor((Date.now() - new Date(t).getTime()) / 60000));
  if (lang === "en") {
    if (m < 1) return "now";
    if (m < 60) return `${m}m`;
    if (m < 1440) return `${Math.floor(m / 60)}h`;
    if (m < 43200) return `${Math.floor(m / 1440)}d`;
    return `${Math.floor(m / 43200)}mo`;
  }
  if (m < 1) return "刚刚";
  if (m < 60) return `${m}分钟前`;
  if (m < 1440) return `${Math.floor(m / 60)}小时前`;
  if (m < 43200) return `${Math.floor(m / 1440)}天前`;
  return `${Math.floor(m / 43200)}个月前`;
}

export function extractConversation(res) {
  return res?.conversation || res || {};
}

function resolveGaStateDir() {
  if (process.env.GEMINI_APP_RUN_STATE_DIR) return process.env.GEMINI_APP_RUN_STATE_DIR;
  return process.platform === "win32"
    ? path.join(process.env.LOCALAPPDATA || os.tmpdir(), "antigravity-turbo", "state")
    : "/tmp/gemini-app-run-state";
}

function findGaCliBin() {
  const candidates = [
    process.env.GEMINI_APP_RUN_BIN || "",
    path.resolve(__dirname, "..", "..", "core", "gemini-app-run"),
    path.join(os.homedir(), ".local", "share", "antigravity-turbo", "core", "gemini-app-run"),
    path.join(os.homedir(), ".local", "bin", "gemini-app-run"),
  ].filter(Boolean);
  for (const c of candidates) {
    try {
      if (fs.existsSync(c)) return c;
    } catch {}
  }
  return "";
}

export function syncGeminiSessionTitleBestEffort(agyConvId, title, options = {}) {
  if (!agyConvId || !title || process.env.AG_TURBO_NO_GA_TITLE_SYNC === "1") return false;
  const stateDir = options.stateDir || resolveGaStateDir();
  const sessionKey = `agy:${agyConvId}`;
  const nowTs = Math.round(Date.now() / 10) / 100;
  try {
    const sessDir = path.join(stateDir, "agy_sessions");
    fs.mkdirSync(sessDir, { recursive: true });
    const safeId = String(agyConvId).replace(/[^A-Za-z0-9._-]/g, "_");
    const perFile = path.join(sessDir, `${safeId}.json`);
    let prevPer = {};
    if (fs.existsSync(perFile)) {
      try {
        prevPer = JSON.parse(fs.readFileSync(perFile, "utf8")) || {};
      } catch {}
    }
    const nextPer = { ...prevPer, conv_id: agyConvId, title, updated_ts: nowTs, ts: prevPer.ts || nowTs };
    const tmpPer = path.join(sessDir, `.${safeId}.${process.pid}.tmp`);
    fs.writeFileSync(tmpPer, JSON.stringify(nextPer, null, 2) + "\n", "utf8");
    fs.renameSync(tmpPer, perFile);

    const beaconFile = path.join(stateDir, "agy_active_session.json");
    if (fs.existsSync(beaconFile)) {
      const beacon = JSON.parse(fs.readFileSync(beaconFile, "utf8")) || {};
      if (beacon.conv_id === agyConvId && beacon.title !== title) {
        beacon.title = title;
        beacon.updated_ts = nowTs;
        const tmpB = path.join(stateDir, `.agy_active_session.${process.pid}.tmp`);
        fs.writeFileSync(tmpB, JSON.stringify(beacon, null, 2) + "\n", "utf8");
        fs.renameSync(tmpB, beaconFile);
      }
    }
  } catch {}

  // Read-only check on session_bindings.json (NEVER write locklessly from conv-cli; locked sync worker owns writes!)
  let hasBoundConv = false;
  try {
    const bindFile = path.join(stateDir, "session_bindings.json");
    if (fs.existsSync(bindFile)) {
      const bdata = JSON.parse(fs.readFileSync(bindFile, "utf8")) || {};
      const bindings = bdata.bindings || {};
      for (const entry of Object.values(bindings)) {
        if (entry && entry.session_key === sessionKey && entry.conv_id && entry.synced_title !== title) {
          hasBoundConv = true;
          break;
        }
      }
    }
  } catch {}

  if (!hasBoundConv) return false;
  if (options.spawnSyncWorker === false) return true;
  const gaCli = options.gaCli || findGaCliBin();
  if (!gaCli) return false;
  try {
    const pyBin = process.platform === "win32" ? "python" : "python3";
    const child = spawn(pyBin, [gaCli, "sync-session-title", "--session-key", sessionKey, "--title", title], {
      detached: true,
      stdio: "ignore",
      windowsHide: true,
    });
    child.on("error", () => {});
    child.unref();
    return true;
  } catch {
    return false;
  }
}

function getApiEnv() {
  const { ANTIGRAVITY_LS_ADDRESS: addr, ANTIGRAVITY_CSRF_TOKEN: csrf, ANTIGRAVITY_CONVERSATION_ID: self } = process.env;
  if (!addr || !csrf) {
    console.error("请在 Antigravity 终端内运行 / Run inside an Antigravity terminal (missing ANTIGRAVITY_LS_ADDRESS / ANTIGRAVITY_CSRF_TOKEN).");
    process.exit(1);
  }
  return { addr, csrf, self };
}

async function callApi(method, body) {
  const { addr, csrf } = getApiEnv();
  const r = await fetch(`http://${addr}/product.v1.ConversationService/${method}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "Connect-Protocol-Version": "1",
      "x-antigravity-csrf-token": csrf,
    },
    body: JSON.stringify(body),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`${method} failed (${r.status}): ${t}`);
  return JSON.parse(t || "{}");
}

async function listAll(includeArchived) {
  const out = [];
  let pageToken;
  do {
    const d = await callApi("ListConversations", {
      pageSize: 100,
      includeArchived,
      ...(pageToken ? { pageToken } : {}),
    });
    out.push(...(d.conversations || []));
    pageToken = d.nextPageToken;
  } while (pageToken);
  return out;
}

async function main() {
  const [cmd, ...args] = process.argv.slice(2);
  const lang = loadLang();

  if (cmd === "lang") {
    if (!args[0]) {
      console.log(lang === "en" ? `Current sidebar language: en (English)` : `当前左侧标题语言：zh（中文）`);
      return;
    }
    const next = saveLang(args[0]);
    console.log(
      next === "en"
        ? "Sidebar title language switched to: en (English). New summaries will use concise English titles."
        : "左侧标题语言已切换为：zh（中文）。后续会话将自动使用简明中文标题。",
    );
    return;
  }

  const { self } = getApiEnv();
  const resolveId = (id) => (id === "self" ? self : id);

  async function setTitle(id, statusInput, name) {
    const st = resolveStatus(statusInput);
    if (!st) {
      const valid = CANONICAL_STATUSES.map((s) => `${s.zh}/${s.key}`).join(" | ");
      throw new Error(`Invalid status "${statusInput}". Allowed: ${valid}`);
    }
    const cleanName = String(name || "").trim();
    if (!cleanName) throw new Error("Title cannot be empty");
    const title = `${st.icon} ${cleanName}`;
    await callApi("UpdateConversation", { conversationId: id, annotations: { title } });
    syncGeminiSessionTitleBestEffort(id, title);
    console.log(lang === "en" ? `Updated: ${title}` : `已更新：${title}`);
  }

  if (cmd === "set") {
    let replace = false;
    const positional = [];
    for (const a of args) {
      if (a === "--replace" || a === "-r" || a === "--reset") {
        replace = true;
      } else {
        positional.push(a);
      }
    }
    const [id, status, ...rest] = positional;
    const targetId = resolveId(id);
    const incoming = rest.join(" ");
    let existingTitle = "";
    if (!replace && splitStages(incoming).length === 1) {
      try {
        const c = extractConversation(await callApi("GetConversation", { conversationId: targetId }));
        existingTitle = c?.annotations?.title || "";
      } catch {
        existingTitle = "";
      }
    }
    const nextName = resolveSetTitle(existingTitle, incoming, { replace });
    await setTitle(targetId, status, nextName);
    return;
  }

  if (cmd === "stage" || cmd === "append" || cmd === "add") {
    const [id, status, ...rest] = args;
    const targetId = resolveId(id);
    let existingTitle = "";
    try {
      const c = extractConversation(await callApi("GetConversation", { conversationId: targetId }));
      existingTitle = c?.annotations?.title || "";
    } catch {
      existingTitle = "";
    }
    const nextName = resolveStageTitle(existingTitle, rest.join(" "));
    await setTitle(targetId, status, nextName);
    return;
  }

  if (cmd === "status") {
    const [id, status] = args;
    const c = extractConversation(await callApi("GetConversation", { conversationId: resolveId(id) }));
    const { name } = parseTitle(c.annotations?.title || c.state?.summary);
    await setTitle(resolveId(id), status, name);
    return;
  }

  if (cmd === "dump") {
    const cs = await listAll(false);
    console.log(
      JSON.stringify(
        cs.map((c) => {
          const title = c.annotations?.title || "";
          return {
            id: c.id,
            title,
            stages: parseTitle(title).stages,
            first: (c.state?.summary || "").slice(0, 120),
            run: c.state?.runState,
            updated: c.state?.updateTime,
          };
        }),
        null,
        2,
      ),
    );
    return;
  }

  const cs = (await listAll(args.includes("--all"))).sort((a, b) =>
    (b.state?.updateTime || "").localeCompare(a.state?.updateTime || ""),
  );
  const allStatuses = [...CANONICAL_STATUSES, UNTAGGED];
  const labelOf = (st) => (lang === "en" ? st.en : st.zh);
  const emptyTitle = lang === "en" ? "(Empty chat)" : "（空会话）";

  if (!args.includes("--group")) {
    const count = {};
    const lines = cs.map((c) => {
      const parsed = parseTitle(c.annotations?.title || "");
      const st =
        parsed.status ||
        (c.state?.runState === "RUN_STATE_RUNNING" ? CANONICAL_STATUSES[0] : UNTAGGED);
      count[st.key] = (count[st.key] || 0) + 1;
      const agoStr = formatAgo(c.state?.updateTime, lang);
      const padAgo = lang === "en" ? agoStr.padEnd(5, " ") : agoStr.padEnd(5, "　");
      return `${st.icon} ${padAgo} ${parsed.name || c.state?.summary?.slice(0, 36) || emptyTitle}`;
    });
    const summaryParts = allStatuses
      .filter((s) => count[s.key])
      .map((s) => `${s.icon}${labelOf(s)} ${count[s.key]}`)
      .join("  ");
    const header =
      lang === "en"
        ? `Total ${cs.length} | ${summaryParts}\n`
        : `会话总数 ${cs.length}｜${summaryParts}\n`;
    console.log(header);
    console.log(lines.join("\n"));
    return;
  }

  const groups = {};
  for (const c of cs) {
    const parsed = parseTitle(c.annotations?.title || "");
    const st =
      parsed.status ||
      (c.state?.runState === "RUN_STATE_RUNNING" ? CANONICAL_STATUSES[0] : UNTAGGED);
    const agoStr = formatAgo(c.state?.updateTime, lang);
    (groups[st.key] ||= []).push(`${agoStr}  ${parsed.name || c.state?.summary?.slice(0, 36) || emptyTitle}`);
  }
  const summaryParts = allStatuses
    .filter((s) => groups[s.key])
    .map((s) => `${s.icon}${labelOf(s)} ${groups[s.key].length}`)
    .join("  ");
  console.log(lang === "en" ? `Total ${cs.length} | ${summaryParts}` : `会话总数 ${cs.length}｜${summaryParts}`);
  for (const s of allStatuses) {
    if (!groups[s.key]) continue;
    console.log(`\n${s.icon} ${labelOf(s)} (${groups[s.key].length})`);
    for (const line of groups[s.key]) {
      console.log(`  [${s.key === "done" ? "x" : " "}] ${line}`);
    }
  }
}

const isMain = (() => {
  try {
    if (!process.argv[1]) return false;
    const a = import.meta.url;
    const b = pathToFileURL(fs.realpathSync(process.argv[1])).href;
    return process.platform === "win32" ? a.toLowerCase() === b.toLowerCase() : a === b;
  } catch {
    const a = import.meta.url;
    const b = pathToFileURL(process.argv[1] || "").href;
    return process.platform === "win32" ? a.toLowerCase() === b.toLowerCase() : a === b;
  }
})();

if (isMain) {
  main().catch((err) => {
    console.error(err?.message || err);
    process.exit(1);
  });
}
