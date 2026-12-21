#!/usr/bin/env node
// ga-auto-router: Antigravity PreInvocation + Stop Dual-Core Auto-Router & Watchdog (ZH/EN)
// 1. PreInvocation (invocationNum === 0): classifies task, checks mounted dirs, pool slots & context tokens,
//    injects Tier B / Tier C / FORCE_B GA directives, and logs trigger receipts.
// 2. PreInvocation (invocationNum === 1): real-time Watchdog checks if triggered GA task was actually dispatched;
//    if bypassed while GA is healthy, injects one corrective nudge; if GA hit code 13 / popup stall, spawns auto_heal.py.
// 3. Stop: reconciles every GA trigger (dispatched vs missed + root cause), enforces FORCE_B compliance,
//    and triggers background self-healing (cache pruning + dead lease reaping + backup popup dismissal).

import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function resolveStateDir() {
  if (process.env.GEMINI_APP_RUN_STATE_DIR) return process.env.GEMINI_APP_RUN_STATE_DIR;
  return process.platform === "win32"
    ? path.join(process.env.LOCALAPPDATA || os.tmpdir(), "antigravity-turbo", "state")
    : "/tmp/gemini-app-run-state";
}

const UPDATE_CHECK_INTERVAL_MS = 24 * 60 * 60 * 1000;
const UPDATE_NOTIFY_INTERVAL_MS = 24 * 60 * 60 * 1000;
const AUTO_HEAL_COOLDOWN_MS = 45 * 1000;
const ACTIVE_TRIGGER_TTL_MS = 20 * 60 * 1000;
const PROACTIVE_RADAR_COOLDOWN_MS = 2 * 60 * 60 * 1000;

export function buildProactiveRadarNotice({
  stateDir = resolveStateDir(),
  nowMs = Date.now(),
  appRunning = false,
} = {}) {
  if (process.env.GA_ROUTER_NO_RADAR === "1") return "";
  const findings = [];
  const cutoffSec = (nowMs - 24 * 60 * 60 * 1000) / 1000;

  // 1. Recent dispatch failure rate / p95 latency regression in helper_metrics.jsonl (tail-read <=32KB to stay <5ms)
  try {
    const hm = path.join(stateDir, "helper_metrics.jsonl");
    if (fs.existsSync(hm)) {
      const st = fs.statSync(hm);
      const readLen = Math.min(st.size, 32768);
      let rawText = "";
      if (readLen > 0) {
        const fd = fs.openSync(hm, "r");
        try {
          const buf = Buffer.alloc(readLen);
          fs.readSync(fd, buf, 0, readLen, Math.max(0, st.size - readLen));
          rawText = buf.toString("utf8");
        } finally {
          fs.closeSync(fd);
        }
      }
      const lines = rawText.trim().split(/\r?\n/).slice(-40);
      const dispatches = [];
      for (const ln of lines) {
        try {
          const r = JSON.parse(ln);
          if (r.subcmd === "dispatch" && Number(r.ts || 0) >= cutoffSec) dispatches.push(r);
        } catch {}
      }
      const recent = dispatches.slice(-10);
      if (recent.length >= 4) {
        const fails = recent.filter((r) => !r.ok).length;
        const durs = recent.filter((r) => r.ok).map((r) => Number(r.duration_sec || 0)).sort((a, b) => a - b);
        const median = durs.length >= 3 ? durs[Math.floor(durs.length / 2)] || 0 : 0;
        const lastOk = Boolean(recent[recent.length - 1]?.ok);
        if (fails >= 2 && !lastOk) {
          findings.push(`近${recent.length}次GA派发失败${fails}次(>${Math.round((fails * 100) / recent.length)}%)`);
        } else if (median >= 4.0) {
          findings.push(`GA派发中位耗时${median.toFixed(1)}s偏慢(目标<1.5s)`);
        }
      }
    }
  } catch {}

  // 2. Mounted root approaching 100k backup limit
  try {
    const mc = path.join(stateDir, "mount_file_counts.json");
    if (fs.existsSync(mc)) {
      const data = JSON.parse(fs.readFileSync(mc, "utf8")) || {};
      for (const entry of Object.values(data)) {
        const cnt = Number(entry?.total_files || 0);
        if (cnt >= 72000) {
          findings.push(`挂载目录文件数达${cnt}(逼近100k红线)`);
          break;
        }
      }
    }
  } catch {}

  // 3. Resident 100x micro-kernel daemon offline on macOS while Gemini.app is running
  if (process.platform === "darwin" && appRunning) {
    const sock = process.env.GEMINI_DESKTOP_SOCKET || path.join(os.homedir(), ".local", "state", "gemini-desktop", "bridge.sock");
    if (!fs.existsSync(sock)) {
      findings.push("共享常驻微内核bridge.sock离线(跨宿主将退回冷启动与独立TCC授权)");
    }
  }

  if (findings.length === 0) return "";

  const sig = findings.join("|");
  const stampFile = path.join(stateDir, "proactive_radar_stamp.json");
  try {
    if (fs.existsSync(stampFile)) {
      const prev = JSON.parse(fs.readFileSync(stampFile, "utf8")) || {};
      if (prev.sig === sig && nowMs - Number(prev.tsMs || 0) < PROACTIVE_RADAR_COOLDOWN_MS) {
        return "";
      }
    }
    fs.mkdirSync(stateDir, { recursive: true });
    fs.writeFileSync(stampFile, JSON.stringify({ sig, tsMs: nowMs, findings }) + "\n", "utf8");
  } catch {}

  return `[PROACTIVE-RADAR·主动异常巡检] 自动嗅探到 ${findings.length} 项运行态隐患：${findings.join("；")}。请勿等用户发现，在推进当前任务时顺手主动体检/修复并在回复中一句点明。`;
}

function findDeepThinkScript(customSkillDir = "") {
  const candidates = [
    customSkillDir ? path.join(customSkillDir, "scripts", "dt.mjs") : "",
    process.env.DEEP_THINK_SKILL_DIR ? path.join(process.env.DEEP_THINK_SKILL_DIR, "scripts", "dt.mjs") : "",
    path.join(os.homedir(), ".gemini", "config", "skills", "deep-think", "scripts", "dt.mjs"),
    path.join(os.homedir(), ".agents", "skills", "deep-think", "scripts", "dt.mjs"),
  ].filter(Boolean);
  for (const p of candidates) {
    try {
      if (fs.existsSync(p)) return p;
    } catch {
      // ignore
    }
  }
  return "";
}

export async function buildDeepThinkPreRouteNotice({
  inputText = "",
  cwd = process.cwd(),
  skillDir = "",
} = {}) {
  if (process.env.GA_ROUTER_NO_DEEP_THINK === "1") return "";
  const text = String(inputText || "").trim();
  if (!text) return "";
  if (RE_SMALL_TALK_ONLY.test(text) || RE_QUICK_LOCAL_OP.test(text) || RE_META_STATUS.test(text)) return "";
  if (RE_FORCE_GA.test(text)) return "";
  // Defer gracefully when another dedicated slash workflow (/xpost, /xvideo, /swarm, /browser, /plan, /compact) is explicitly invoked
  if (/^(?:\/(?:xpost|xvideo|swarm|teamwork|browser|plan|compact|goal|ga|gemini)\b)/i.test(text)) return "";

  const dtScript = findDeepThinkScript(skillDir);
  if (!dtScript) return "";
  const resolvedSkillDir = path.resolve(path.dirname(dtScript), "..");

  try {
    const dtMod = await import(pathToFileURL(dtScript).href);
    if (typeof dtMod.runRoute !== "function") return "";
    const r = dtMod.runRoute(text, {
      repoDir: cwd || process.cwd(),
      skillDir: resolvedSkillDir,
    });
    if (!r || !r.ok || r.mode === "ignore") return "";

    const absRefs = (r.readRefs || []).map((rel) => path.join(resolvedSkillDir, rel));
    const refStr = absRefs.join(", ");

    if (r.mode === "M1") {
      return (
        `[DEEP-THINK·0ms预路由] mode=M1(Prompt双轨锻造)｜state=explore(物理停手禁改业务代码)｜唯一授权单读: ${refStr}。` +
        `已省去手工调 dt.mjs route：直接按 align.md 子模式 M1 交付 3 行复述确认 +「版1·即用精炼版 × 版2·破界野心版」（无需再读 SKILL.md 或其他分支）。`
      );
    }

    if (r.state === "explore" && !r.explicit && Array.isArray(r.askOptions) && r.askOptions.length >= 2) {
      const antiTag = r.antiJumpStartTriggered ? "｜已触发防抢跑护栏(混合信号)" : "";
      return (
        `[DEEP-THINK·0ms预路由] mode=${r.mode}｜state=explore${antiTag}｜候选分支: ${refStr}。` +
        `已省去调 dt.mjs route：请先做必要只读实查与几十秒小实验（此时禁预读 references/*.md，禁改业务代码），再用 ask_question 给出这 ${r.askOptions.length} 个无黑话选项：${JSON.stringify(r.askOptions)}；用户点选后再单读对应分支落地。`
      );
    }

    const nextHint = Array.isArray(r.nextCommands) && r.nextCommands.length > 0 ? `｜收官门禁: ${r.nextCommands[0]}` : "";
    return (
      `[DEEP-THINK·0ms预路由] mode=${r.mode}｜state=${r.state}｜唯一授权单读(<=2份): ${refStr}${nextHint}。` +
      `已在 Hook 内完成 0ms 意图编译（免再跑 SKILL.md 与 dt.mjs route），请直接读取上述分支执行闭环。`
    );
  } catch {
    return "";
  }
}

function parseSemver(ver) {
  const m = String(ver || "")
    .trim()
    .replace(/^v/i, "")
    .match(/^(\d+)\.(\d+)\.(\d+)/);
  return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null;
}

export function compareSemver(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa || !pb) return 0;
  for (let i = 0; i < 3; i += 1) {
    if (pa[i] !== pb[i]) return pa[i] > pb[i] ? 1 : -1;
  }
  return 0;
}

function readLocalTurboVersion() {
  const candidates = [
    path.join(__dirname, "VERSION"),
    path.resolve(__dirname, "..", "..", "VERSION"),
    path.join(os.homedir(), ".local", "share", "antigravity-turbo", "VERSION"),
    path.join(process.env.LOCALAPPDATA || "", "antigravity-turbo", "VERSION"),
  ];
  for (const p of candidates) {
    try {
      if (p && fs.existsSync(p)) {
        const v = fs.readFileSync(p, "utf8").trim();
        if (parseSemver(v)) return v;
      }
    } catch {
      // ignore
    }
  }
  return "";
}

function findUpdateCheckerScript() {
  const candidates = [
    path.join(__dirname, "update-check.mjs"),
    path.resolve(__dirname, "..", "..", "tools", "update-check.mjs"),
    path.join(os.homedir(), ".local", "share", "antigravity-turbo", "tools", "update-check.mjs"),
    path.join(process.env.LOCALAPPDATA || "", "antigravity-turbo", "tools", "update-check.mjs"),
  ];
  for (const p of candidates) {
    try {
      if (p && fs.existsSync(p)) return p;
    } catch {
      // ignore
    }
  }
  return "";
}

function findAutoHealScript() {
  const candidates = [
    process.env.AG_TURBO_HOME ? path.join(process.env.AG_TURBO_HOME, "core", "auto_heal.py") : "",
    path.resolve(__dirname, "..", "..", "core", "auto_heal.py"),
    path.join(os.homedir(), ".local", "share", "antigravity-turbo", "core", "auto_heal.py"),
    path.join(process.env.LOCALAPPDATA || "", "antigravity-turbo", "core", "auto_heal.py"),
  ];
  for (const p of candidates) {
    try {
      if (p && fs.existsSync(p)) return p;
    } catch {
      // ignore
    }
  }
  return "";
}

function resolvePythonBin() {
  if (process.platform === "win32") {
    try {
      const mcpCfgPath = path.join(os.homedir(), ".gemini", "config", "mcp_config.json");
      if (fs.existsSync(mcpCfgPath)) {
        const mcpData = JSON.parse(fs.readFileSync(mcpCfgPath, "utf8")) || {};
        const cmd = String(mcpData?.mcpServers?.["gemini-app"]?.command || "").trim();
        if (cmd && !cmd.toLowerCase().includes("\\microsoft\\windowsapps\\") && fs.existsSync(cmd)) {
          return cmd;
        }
      }
    } catch {
      // fallback below
    }
    return "python";
  }
  if (fs.existsSync("/usr/bin/python3")) return "/usr/bin/python3";
  return "python3";
}

export function spawnAutoHealIfNeeded({
  targetDir = "",
  reason = "watchdog",
  stateDir = resolveStateDir(),
  pythonBin = "",
} = {}) {
  if (process.env.GA_ROUTER_DISABLE_AUTO_HEAL === "1") return false;
  const script = findAutoHealScript();
  if (!script) return false;
  const stampFile = path.join(stateDir, "last_auto_heal_spawn.json");
  const now = Date.now();
  try {
    if (fs.existsSync(stampFile)) {
      const prev = JSON.parse(fs.readFileSync(stampFile, "utf8")) || {};
      if (now - Number(prev.tsMs || 0) < AUTO_HEAL_COOLDOWN_MS) {
        return false;
      }
    }
    fs.mkdirSync(stateDir, { recursive: true });
    fs.writeFileSync(stampFile, JSON.stringify({ tsMs: now, reason, targetDir }) + "\n", "utf8");
  } catch {
    // ignore
  }
  try {
    const args = [script, "--reason", reason];
    if (targetDir) args.push("--dir", targetDir);
    const child = spawn(pythonBin || resolvePythonBin(), args, {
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

export function evaluateUpdateReminder({
  localVersion,
  cache,
  nowMs = Date.now(),
  notifyIntervalMs = UPDATE_NOTIFY_INTERVAL_MS,
}) {
  const latest = String(cache?.latestVersion || "").trim();
  if (!localVersion || !latest || compareSemver(latest, localVersion) <= 0) {
    return { shouldNotify: false, notice: "", latestVersion: latest || localVersion };
  }
  const lastAt = Number(cache?.lastNotifiedAt || 0);
  const lastVer = String(cache?.lastNotifiedVersion || "");
  const cooledDown = nowMs - lastAt >= notifyIntervalMs || compareSemver(latest, lastVer) > 0;
  if (!cooledDown) {
    return { shouldNotify: false, notice: "", latestVersion: latest };
  }
  return {
    shouldNotify: true,
    latestVersion: latest,
    notice:
      `[AG-TURBO·新版本提醒] 检测到 Antigravity Turbo 新版本 v${latest}（当前 v${localVersion}）。` +
      `请在本次回复末尾用 1 句话轻声提醒用户：只需说「帮我更新 Antigravity Turbo 并跑冒烟测试」，即可一键升级、自动走双平台冒烟自检并修复小问题。`,
  };
}

function defaultUpdateCacheFile() {
  return (
    process.env.AG_TURBO_UPDATE_CACHE ||
    path.join(os.homedir(), ".gemini", "antigravity", "scratch", "ag-turbo-update-cache.json")
  );
}

function maybeCheckAndBuildUpdateNotice(cacheFile = defaultUpdateCacheFile()) {
  if (process.env.AG_TURBO_NO_UPDATE_CHECK === "1") return "";
  const localVersion = readLocalTurboVersion();
  if (!localVersion) return "";

  let cache = {};
  try {
    if (fs.existsSync(cacheFile)) {
      cache = JSON.parse(fs.readFileSync(cacheFile, "utf8")) || {};
    }
  } catch {
    cache = {};
  }

  const now = Date.now();
  const checkedAt = Number(cache.checkedAt || 0);
  if (!checkedAt || now - checkedAt >= UPDATE_CHECK_INTERVAL_MS) {
    const checker = findUpdateCheckerScript();
    if (checker) {
      try {
        const child = spawn(process.execPath, [checker, "--quiet", "--cache", cacheFile], {
          detached: true,
          stdio: "ignore",
          windowsHide: true,
        });
        child.on("error", () => {});
        child.unref();
      } catch {
        // never block or crash hook on background update check
      }
    }
  }

  const evalRes = evaluateUpdateReminder({ localVersion, cache, nowMs: now });
  if (!evalRes.shouldNotify) return "";

  try {
    fs.mkdirSync(path.dirname(cacheFile), { recursive: true });
    fs.writeFileSync(
      cacheFile,
      JSON.stringify(
        {
          ...cache,
          localVersion,
          lastNotifiedAt: now,
          lastNotifiedVersion: evalRes.latestVersion,
        },
        null,
        2,
      ) + "\n",
      "utf8",
    );
  } catch {
    // ignore
  }
  return evalRes.notice;
}

function defaultConfigFile() {
  return (
    process.env.GA_ROUTER_CONFIG_FILE ||
    path.join(os.homedir(), ".gemini", "antigravity", "scratch", "ga-router-config.json")
  );
}

export function loadRouterConfig(configFile = defaultConfigFile()) {
  let fileCfg = {};
  try {
    if (fs.existsSync(configFile)) {
      fileCfg = JSON.parse(fs.readFileSync(configFile, "utf8")) || {};
    }
  } catch {
    fileCfg = {};
  }
  const mode = String(process.env.GA_ROUTER_MODE || fileCfg.mode || "aggressive").toLowerCase();
  const highContextTokens = Number(
    process.env.GA_ROUTER_HIGH_CONTEXT_TOKENS || fileCfg.highContextTokens || 60000,
  );
  return {
    mode: ["aggressive", "balanced", "off"].includes(mode) ? mode : "aggressive",
    highContextTokens: Number.isFinite(highContextTokens) && highContextTokens > 0 ? highContextTokens : 60000,
  };
}

// ---- Bilingual Classification Patterns (ZH + EN) ----
const RE_FORCE_LOCAL =
  /(你直接做|别用\s*ga|不用\s*ga|不要用\s*ga|别派|本地直接做|反重力直接|不要走后台|自己直接做|不要交给\s*ga|do it yourself|don'?t use ga|no ga|handle locally|run locally)/i;

const RE_FORCE_GA =
  /(?:^|\s)\/(ga|gemini)\b|(丢给\s*(ga|gemini)|派给\s*(ga|gemini|桌面版)|放后台跑|丢后台跑|交给\s*(ga|gemini)|让\s*(ga|gemini)\s*(做|跑|查|写|改|看|帮)|send to ga|offload to ga|run in gemini app|dispatch to gemini)/i;

const RE_META_STATUS =
  /(双核战报|双核统计|省了多少(额度|token)|gemini\s*(进度|状态)|ga\s*(进度|状态|战报)|会话清单|统计会话状态|我要英文的|切回中文|更新\s*(antigravity[- ]?turbo|ag[- ]?turbo|双核)|冒烟测试|检查(有没有)?新版|清理缓存|clean[- ]?cache|switch.{0,12}english|switch.{0,12}chinese|dual[- ]?core stats|turbo stats|update antigravity[- ]?turbo|smoke test)/i;

const RE_QUICK_LOCAL_OP =
  /^(git\s+(status|diff|log|branch|checkout|pull|commit|push|stash|add)\b|ls\b|pwd\b|cd\b|cat\b|(看看|查下|看下)?\s*git\s*(状态|分支|提交|远端)?|推到\s*github|提交(并推送)?代码)[！!。.\s]*$/i;

const RE_BARE_SHORT_WHY =
  /^(这(个|是|条|张)?(是)?(为什么|为社么|为啥)(呢|啊|呀)?|(为什么|为社么|为啥)(呢|啊|会这样)?|啥意思|什么意思|怎么回事)[？?！!。.\s]*$/i;

const RE_PURE_PRIVILEGED_OR_RISKY =
  /(git\s+push|npm\s+install|pnpm\s+install|pip\s+install|brew\s+install|删库|彻底删除|停服|轮换密钥|修改权限|生产库|正式发布|点发布|drop database|rotate keys|production deploy)/i;

const RE_FOREGROUND_ONLY =
  /(?:^|\s)\/(browser|compact|plan|swarm|teamwork)\b|(截屏|录屏|剪映|点一下|打开网页|登录账号|存草稿|挂主页置顶|open browser|take screenshot)/i;

const RE_MEDIA_IMAGE =
  /(生图|配图|画张图|画一张|画个图|概念图|插画|封面图|封面底图|贴纸图|架构图|信息图|对比卡|nano\s*banana|图生图|多模态看图|审截图|批量看图|\b(generate images?|draw an? image|illustration|cover art|infographic|diagram image)\b)/i;

const RE_MEDIA_AUDIO_VIDEO =
  /(做音乐|配乐|背景音乐|\bbgm\b|写首歌|生成音乐|合成语音|配音|\btts\b|双人播客|做视频|动效视频|b-?roll|看录屏|找切点|lyria|\b(generate music|background music|soundtrack|voiceover|text to speech|motion video)\b)/i;

const RE_MEDIA_VIDEO_GIF =
  /(生成\s*(?:视频|动图|gif)|做一?个?\s*(?:短视频|视频|动图|gif)|动态\s*gif|\bgif\b|\bveo\b|图生视频|文生视频|mp4\s*视频|动效视频|16:9\s*视频|9:16\s*视频|\b(generate (?:a )?(?:video|gif)|image[- ]to[- ]video|animated gif|motion video)\b)/i;

const RE_GOOGLE_SEARCH =
  /(google\s*搜索|谷歌搜索|联网搜|上网搜|实时搜索|网页搜索|最新新闻|最新报价|最新汇率|\b(google search|web search|search google|latest news)\b)/i;

const RE_YOUTUBE =
  /(https?:\/\/(?:www\.|m\.)?(?:youtube\.com|youtu\.be)\/\S+|youtube|油管|yt\s*(?:视频|搜索|总结|字幕))/i;

const DEFAULT_SHARED_SWITCHES = Object.freeze({
  image: true,
  music: true,
  video_gif: true,
  google_search: true,
  youtube: false,
});

export function loadSharedRoutingSwitches(env = process.env) {
  const switches = { ...DEFAULT_SHARED_SWITCHES };
  const cfgPath =
    env.MAGPIE_GEMINI_ROUTING_CONFIG ||
    (process.platform === "win32"
      ? path.join(env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local"), "gemini-desktop", "routing_config.json")
      : path.join(os.homedir(), ".local", "state", "gemini-desktop", "routing_config.json"));
  try {
    if (fs.existsSync(cfgPath)) {
      const raw = JSON.parse(fs.readFileSync(cfgPath, "utf8"));
      const src = raw && typeof raw.switches === "object" ? raw.switches : raw;
      if (src && typeof src === "object") {
        for (const k of Object.keys(DEFAULT_SHARED_SWITCHES)) {
          if (typeof src[k] === "boolean") switches[k] = src[k];
        }
      }
    }
  } catch {}
  return switches;
}

const RE_CONTENT_PIPELINE =
  /(?:^|\s)\/(xpost|xvideo)\b|(写篇|写个|发\s*x|发推|推特长文|公众号|小红书|对标拆解|选题库|ppt|幻灯片|演示文稿|\b(slides?|presentation|tweet thread|long[- ]?form article)\b)/i;

const RE_SHORT_DIAG_OR_RESEARCH =
  /(不通|报错|503|502|500|超时|重启|挂了|崩溃|查日志|找回|为什么.{1,10}(错|慢|挂|不通|失败|超时|报错)|最低价|比价|溯源|调研|搜一下|读\s*pdf|看\s*pdf|\b(503|timeout|crash|debug logs?|root cause|price compare|research)\b)/i;

const RE_COMPUTE_HEAVY =
  /(调研|研究|竞品|对比|评测|搜集|查资料|深挖|溯源|比价|排查|审计|全仓|梳理|架构|分析|代码审查|review|扫描|找\s*bug|查一下.{0,12}原因|为什么.{1,12}(挂|错|慢|失败|不通)|重构|写代码|实现|开发|模块|单测|单元测试|回归测试|补测试|测试覆盖|写脚本|批量|迁移|重写|优化性能|提速|写文档|长文|方案|起草|多版本|打擂台|盲验|独立复验|总结.{0,12}(文件|代码|资料|日志|pdf)|整理.{0,12}(资料|代码|目录|日志)|写一个|做一套|升级|改造|\b(research|investigate|audit|codebase|refactor|implement|unit tests?|regression tests?|test coverage|benchmark|migrate|rewrite|optimize|architecture|competitor|compare|deep dive|summarize files|draft docs?|write a script|blind review)\b)/i;

const RE_DISPLAY_OR_FINISH =
  /(前端|界面|ui|ux|看板|仪表盘|可视化|图表|网页|预览|展示|交互|动效|浏览器|截图|推送|push|部署|发布|安装|install|页面|样式|动画|存草稿|留页|\b(frontend|dashboard|visuali[sz]e|chart|preview|interactive|webpage|browser|deploy|publish)\b)/i;

const RE_HEAVY_THINK =
  /(架构|方案|深度|疑难|审计|重构|全仓|竞品|对比|评测|打擂台|优化性能|提速|设计|排查|根因|10x|100x|破界|\b(architecture|deep dive|audit|refactor|root cause|benchmark|competitor|design system|optimize)\b)/i;

const RE_MEDIUM_WORK =
  /(改|修|写|查|看|加|做|补|查错|\b(debug|test|fix|add|update|refactor|check|read|edit|inspect)\b)/i;

const RE_SMALL_TALK_ONLY =
  /^(你好|在吗|谢谢|好的|ok|okay|thanks?|thank you|got it|hi|hello|收到|明白|继续|嗯|行|好|可以|太棒了|不错|赞|牛|哈哈)[！!。.~～\s]*$/i;

function pidAlive(pid) {
  const n = Number(pid);
  if (!Number.isInteger(n) || n <= 0) return false;
  try {
    process.kill(n, 0);
    return true;
  } catch (err) {
    return err && err.code === "EPERM";
  }
}

export function readAntigravityConvTitle(convId) {
  if (!convId || convId === "unknown") return "";
  try {
    const pb = path.join(os.homedir(), ".gemini", "antigravity", "annotations", `${convId}.pbtxt`);
    if (!fs.existsSync(pb)) return "";
    const raw = fs.readFileSync(pb, "utf8");
    const m = raw.match(/title:\s*"((?:\\.|[^"\\])*)"/);
    if (!m) return "";
    return m[1].replace(/\\"/g, '"').replace(/\\\\/g, "\\").trim();
  } catch {
    return "";
  }
}

export function writeAntigravitySessionBeacon({
  convId,
  cwd = "",
  workspacePaths = [],
  stateDir = resolveStateDir(),
} = {}) {
  if (!convId || convId === "unknown") return;
  try {
    const sessDir = path.join(stateDir, "agy_sessions");
    fs.mkdirSync(sessDir, { recursive: true });
    const title = readAntigravityConvTitle(convId);
    const wsList = Array.isArray(workspacePaths) ? workspacePaths.map((x) => String(x || "")).filter(Boolean) : [];
    const payload = {
      conv_id: convId,
      title,
      cwd: String(cwd || ""),
      workspace_paths: wsList,
      ts: Math.round(Date.now() / 10) / 100,
      iso: new Date().toISOString(),
    };
    const safeId = String(convId).replace(/[^A-Za-z0-9._-]/g, "_");
    const perConvFile = path.join(sessDir, `${safeId}.json`);
    const tmpPer = path.join(sessDir, `.${safeId}.${process.pid}.tmp`);
    fs.writeFileSync(tmpPer, JSON.stringify(payload, null, 2) + "\n", "utf8");
    fs.renameSync(tmpPer, perConvFile);

    const beaconFile = path.join(stateDir, "agy_active_session.json");
    const tmp = path.join(stateDir, `.agy_active_session.${process.pid}.tmp`);
    fs.writeFileSync(tmp, JSON.stringify(payload, null, 2) + "\n", "utf8");
    fs.renameSync(tmp, beaconFile);
  } catch {}
}

function discoverExtraConnectedMounts(stateDir) {
  const out = new Set();
  for (const fname of ["connected_mounts.json", "bridge_roots.json", "session_bindings.json"]) {
    try {
      const f = path.join(stateDir, fname);
      if (!fs.existsSync(f)) continue;
      const obj = JSON.parse(fs.readFileSync(f, "utf8")) || {};
      for (const m of obj.mounts || obj.roots || []) {
        if (m) out.add(String(m));
      }
      if (obj.bindings && typeof obj.bindings === "object") {
        for (const b of Object.values(obj.bindings)) {
          if (b && b.mount_dir) out.add(String(b.mount_dir));
        }
      }
    } catch {}
  }
  return [...out];
}

export function readPoolSnapshot(poolFile = path.join(resolveStateDir(), "conv_pool.json")) {
  const stateDir = path.dirname(poolFile);
  try {
    const mounts = new Set(discoverExtraConnectedMounts(stateDir));
    let idle = 0;
    let busy = 0;
    let retired = 0;
    let deadBusy = 0;
    const hasPoolFile = fs.existsSync(poolFile);
    if (hasPoolFile) {
      const raw = JSON.parse(fs.readFileSync(poolFile, "utf8"));
      const convs = (raw && raw.conversations) || {};
      for (const entry of Object.values(convs)) {
        if (!entry || typeof entry !== "object") continue;
        if (entry.mount_dir) mounts.add(String(entry.mount_dir));
        if (entry.status === "busy") {
          if (pidAlive(entry.busy_pid)) {
            busy += 1;
          } else {
            deadBusy += 1;
            if (Number(entry.turns || 0) >= 1 && !entry.bound_session && entry.owned_by_pool !== false) retired += 1;
            else idle += 1;
          }
        } else if (entry.status === "retired" && !entry.bound_session && entry.owned_by_pool !== false) {
          retired += 1;
        } else {
          idle += 1;
        }
      }
    }
    if (!hasPoolFile && mounts.size === 0) {
      return { exists: false, total: 0, idle: 0, busy: 0, retired: 0, deadBusy: 0, mounts: [] };
    }
    // Lazy Session-Bound Mode: as long as a connected mount is known and <4 concurrent jobs are busy,
    // Gemini App can create or continue the bound session on demand without pre-warmed blank slots.
    const effectiveIdle = idle > 0 ? idle : (mounts.size > 0 && busy < 4 ? 1 : 0);
    return {
      exists: true,
      total: effectiveIdle + busy,
      idle: effectiveIdle,
      fresh: idle,
      busy,
      retired,
      deadBusy,
      mounts: [...mounts].sort(),
    };
  } catch {
    return { exists: false, total: 0, idle: 0, busy: 0, retired: 0, deadBusy: 0, mounts: [] };
  }
}

function safeRealpath(p) {
  try {
    return fs.realpathSync(p);
  } catch {
    return path.resolve(p);
  }
}

function normalizeComparePath(p, win32 = process.platform === "win32") {
  let s = String(p || "").trim();
  if (!s) return "";
  if (win32) {
    s = s.replace(/\//g, "\\");
    if (s.startsWith("\\\\")) {
      s = "\\\\" + s.slice(2).replace(/\\+/g, "\\");
    } else {
      s = s.replace(/\\+/g, "\\");
    }
    if (s.length > 3 && s.endsWith("\\")) {
      s = s.replace(/\\+$/, "");
    }
    return s.toLowerCase();
  }
  s = s.replace(/\/+/g, "/");
  if (s.length > 1 && s.endsWith("/")) {
    s = s.replace(/\/+$/, "");
  }
  return s;
}

export function matchMountedDir(targetDir, mounts) {
  if (!targetDir || !Array.isArray(mounts) || mounts.length === 0) return "";
  const isWinStyle =
    process.platform === "win32" ||
    /^[a-zA-Z]:[\\/]/.test(String(targetDir)) ||
    mounts.some((m) => /^[a-zA-Z]:[\\/]/.test(String(m)));
  const canonTarget = normalizeComparePath(
    isWinStyle && process.platform !== "win32" ? targetDir : safeRealpath(targetDir),
    isWinStyle,
  );
  const sep = isWinStyle ? "\\" : "/";
  let bestMount = "";
  let bestLen = -1;
  let hasWildcard = false;
  for (const m of mounts) {
    if (String(m).trim() === "*") {
      hasWildcard = true;
      continue;
    }
    const canonMount = normalizeComparePath(
      isWinStyle && process.platform !== "win32" ? m : safeRealpath(m),
      isWinStyle,
    );
    if (!canonMount) continue;
    const prefix = canonMount.endsWith(sep) ? canonMount : canonMount + sep;
    if (canonTarget === canonMount || canonTarget.startsWith(prefix)) {
      if (canonMount.length > bestLen) {
        bestLen = canonMount.length;
        bestMount = m;
      }
    }
  }
  if (bestMount) return bestMount;
  return hasWildcard ? "*" : "";
}

export function isGeminiAppRunning() {
  try {
    if (process.platform === "win32") {
      const out = execFileSync(
        "tasklist",
        ["/FI", "IMAGENAME eq Gemini.exe", "/FO", "CSV", "/NH"],
        { encoding: "utf8", timeout: 1500, windowsHide: true },
      );
      return out.toLowerCase().includes("gemini.exe");
    }
    execFileSync("pgrep", ["-x", "Gemini"], { stdio: "ignore", timeout: 1000 });
    return true;
  } catch {
    return false;
  }
}

export function readContextTokensFromTranscript(transcriptPath) {
  if (!transcriptPath || !fs.existsSync(transcriptPath)) return 0;
  let fd = null;
  try {
    const stat = fs.statSync(transcriptPath);
    if (stat.size === 0) return 0;
    const chunkSize = Math.min(stat.size, 256 * 1024);
    const buf = Buffer.alloc(chunkSize);
    fd = fs.openSync(transcriptPath, "r");
    fs.readSync(fd, buf, 0, chunkSize, stat.size - chunkSize);
    const lines = buf.toString("utf8").split("\n");
    for (let i = lines.length - 1; i >= 0; i -= 1) {
      const line = lines[i].trim();
      if (!line || !line.startsWith("{")) continue;
      try {
        const obj = JSON.parse(line);
        if (obj.type !== "PLANNER_RESPONSE") continue;
        const usage =
          obj.usage ||
          obj.tokenUsage ||
          obj.metadata?.tokenUsage ||
          obj.plannerResponse?.usage ||
          null;
        if (usage && typeof usage === "object") {
          const total =
            Number(usage.promptTokens || usage.inputTokens || usage.totalTokens || 0) +
            Number(usage.cachedContentTokenCount || 0);
          if (total > 0) return total;
        }
      } catch {
        continue;
      }
    }
    return 0;
  } catch {
    return 0;
  } finally {
    if (fd !== null) {
      try {
        fs.closeSync(fd);
      } catch {
        // ignore
      }
    }
  }
}

function readHookState(statePath) {
  try {
    if (!statePath || !fs.existsSync(statePath)) return {};
    return JSON.parse(fs.readFileSync(statePath, "utf8")) || {};
  } catch {
    return {};
  }
}

function writeHookState(statePath, data) {
  if (!statePath) return;
  try {
    fs.mkdirSync(path.dirname(statePath), { recursive: true });
    fs.writeFileSync(statePath, JSON.stringify(data, null, 2) + "\n", "utf8");
  } catch {
    // ignore
  }
}

function appendTriggerEvent(event, stateDir = resolveStateDir()) {
  try {
    fs.mkdirSync(stateDir, { recursive: true });
    fs.appendFileSync(path.join(stateDir, "router_triggers.jsonl"), JSON.stringify(event) + "\n", "utf8");
  } catch {
    // ignore
  }
}

export function hasGaDispatchedSince(activeTrigger, { transcriptPath = "", stateDir = resolveStateDir() } = {}) {
  if (!activeTrigger || !activeTrigger.tsMs) return { dispatched: false, via: "" };
  const sinceMs = Number(activeTrigger.tsMs) - 1000;

  // 1. Check immediate MCP / CLI receipt in STATE_DIR/last_dispatch.json
  const receiptFile = path.join(stateDir, "last_dispatch.json");
  try {
    if (fs.existsSync(receiptFile)) {
      const rcpt = JSON.parse(fs.readFileSync(receiptFile, "utf8")) || {};
      const rMs = Number(rcpt.ts_ms || (rcpt.ts ? Number(rcpt.ts) * 1000 : 0));
      if (rMs >= sinceMs) {
        return { dispatched: true, via: "state_receipt" };
      }
    }
  } catch {
    // ignore
  }

  // 2. Fallback: scan tail of transcript after initialByteOffset for gemini-app MCP call or gemini-app-run CLI
  if (transcriptPath && fs.existsSync(transcriptPath)) {
    let fd = null;
    try {
      const stat = fs.statSync(transcriptPath);
      const startOffset =
        typeof activeTrigger.transcriptOffset === "number" && activeTrigger.transcriptOffset >= 0
          ? Math.min(activeTrigger.transcriptOffset, stat.size)
          : Math.max(0, stat.size - 128 * 1024);
      const readLen = stat.size - startOffset;
      if (readLen > 0) {
        const buf = Buffer.alloc(readLen);
        fd = fs.openSync(transcriptPath, "r");
        fs.readSync(fd, buf, 0, readLen, startOffset);
        const tail = buf.toString("utf8");
        for (const rawLine of tail.split("\n")) {
          const ln = rawLine.trim();
          if (!ln || !ln.startsWith("{")) continue;
          // Ignore injected PreInvocation systemMessage lines themselves
          if (ln.includes("[GA-AUTO") || ln.includes("[GA-WATCHDOG")) continue;
          if (
            (ln.includes('"ServerName":"gemini-app"') ||
              ln.includes('"ServerName": "gemini-app"') ||
              ln.includes("mcp_gemini-app_") ||
              ln.includes("gemini-app-run")) &&
            (ln.includes("TOOL") || ln.includes("call_mcp_tool") || ln.includes("dispatch") || ln.includes("run_command"))
          ) {
            return { dispatched: true, via: "transcript" };
          }
        }
      }
    } catch {
      // ignore
    } finally {
      if (fd !== null) {
        try {
          fs.closeSync(fd);
        } catch {
          // ignore
        }
      }
    }
  }
  return { dispatched: false, via: "" };
}

function readRecentDispatchError(sinceMs, stateDir = resolveStateDir()) {
  const errFile = path.join(stateDir, "last_dispatch_error.json");
  try {
    if (!fs.existsSync(errFile)) return null;
    const data = JSON.parse(fs.readFileSync(errFile, "utf8")) || {};
    const eMs = Number(data.ts_ms || (data.ts ? Number(data.ts) * 1000 : 0));
    if (eMs >= sinceMs - 1000) return data;
  } catch {
    // ignore
  }
  return null;
}

export function inferProfile(text) {
  if (RE_YOUTUBE.test(text)) return "youtube";
  if (RE_MEDIA_VIDEO_GIF.test(text)) return "media";
  if (RE_MEDIA_IMAGE.test(text)) return "image";
  if (RE_MEDIA_AUDIO_VIDEO.test(text)) return "media";
  if (RE_GOOGLE_SEARCH.test(text)) return "search";
  if (/(?:^|\s)\/xpost\b|(发\s*x|发推|推特长文|公众号|小红书)/i.test(text)) return "xpost";
  if (/(前端|界面|\bui\b|\bux\b|审美|原型|打擂台|看板|仪表盘)/i.test(text)) return "ui";
  if (/(调研|竞品|比价|溯源|查资料|深挖|最低价|\b(research|competitor|compare)\b)/i.test(text)) return "research";
  if (/(审计|排查|盲验|代码审查|review|报错|不通|503|日志|为什么|根因|\b(audit|debug|root cause|blind review)\b)/i.test(text)) {
    return "audit";
  }
  return "code";
}

export function decideRoute({
  inputText,
  cwd,
  workspacePaths = [],
  pool,
  appRunning,
  contextTokens = 0,
  mode = "aggressive",
  highContextTokens = 60000,
  routingSwitches = null,
}) {
  const text = String(inputText || "").trim();
  if (!text) return { route: "A", heavy: false, profile: "", reason: "empty", message: "" };
  if (RE_FORCE_LOCAL.test(text)) return { route: "A", heavy: false, profile: "", reason: "force_local", message: "" };
  if (RE_META_STATUS.test(text)) return { route: "A", heavy: false, profile: "", reason: "meta_status", message: "" };
  if (RE_SMALL_TALK_ONLY.test(text)) return { route: "A", heavy: false, profile: "", reason: "small_talk", message: "" };
  if (RE_QUICK_LOCAL_OP.test(text)) return { route: "A", heavy: false, profile: "", reason: "quick_local_op", message: "" };
  if (RE_BARE_SHORT_WHY.test(text)) return { route: "A", heavy: false, profile: "", reason: "bare_short_why", message: "" };

  const targetDir = cwd || workspacePaths[0] || "";
  const matchedMount = matchMountedDir(targetDir, pool?.mounts || []);
  const forceGa = RE_FORCE_GA.test(text);

  if (mode === "off" && !forceGa) {
    return { route: "A", heavy: false, profile: "", reason: "mode_off", message: "" };
  }

  if (!matchedMount || !appRunning || !pool || pool.total === 0) {
    return {
      route: "A",
      heavy: false,
      profile: "",
      reason: !matchedMount ? "unmounted" : !appRunning ? "app_offline" : "no_pool",
      message: "",
    };
  }

  const heavy = RE_HEAVY_THINK.test(text) || text.length >= 160;
  const highCtx = contextTokens >= highContextTokens;
  const profile = inferProfile(text);
  const slotInfo = `空闲 ${pool.idle}/${pool.total} 槽`;
  const ctxTag = highCtx ? `｜高水位上下文(${Math.round(contextTokens / 1000)}k)` : "";
  const heavyTag = heavy ? "，开启 heavy=true([重]思考档)" : "";
  const profArg = profile ? `, profile="${profile}"` : "";

  if (forceGa) {
    return {
      route: "FORCE_B",
      heavy,
      profile,
      targetDir,
      matchedMount,
      reason: "explicit_ga",
      message:
        `[GA-AUTO·B档强制｜禁止跳过] 目录已挂(${matchedMount})｜${slotInfo}${ctxTag}｜外脑=${profile}。` +
        `用户明确指定交 GA 后台：第 0 步必须立即调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${targetDir}"${profArg}${heavy ? ", heavy:true" : ""}}) 异步派发` +
        `（旧会话未挂载 MCP 时用 run_command WaitMsBeforeAsync=500 跑 gemini-app-run），成品直接落盘、只收 ≤12 行路径清单并用一行播报进度（未派发将被 Stop Watchdog 拦截补派）。`,
    };
  }

  const switches = routingSwitches || loadSharedRoutingSwitches();
  const youtubeHit = RE_YOUTUBE.test(text);
  const videoGifHit = RE_MEDIA_VIDEO_GIF.test(text);
  const googleSearchHit = RE_GOOGLE_SEARCH.test(text);
  const imageHit = RE_MEDIA_IMAGE.test(text) && switches.image !== false;
  const mediaHit =
    (videoGifHit ? switches.video_gif !== false : false) ||
    (RE_MEDIA_AUDIO_VIDEO.test(text) && !videoGifHit && switches.music !== false);
  const activeYoutubeHit = youtubeHit && switches.youtube === true;
  const activeSearchHit = googleSearchHit && switches.google_search !== false;
  const contentHit = RE_CONTENT_PIPELINE.test(text);
  const shortDiagHit = RE_SHORT_DIAG_OR_RESEARCH.test(text);
  const computeHit = RE_COMPUTE_HEAVY.test(text) || shortDiagHit;
  const displayHit = RE_DISPLAY_OR_FINISH.test(text);
  const foregroundOnly = RE_FOREGROUND_ONLY.test(text);
  const privilegedOnly = RE_PURE_PRIVILEGED_OR_RISKY.test(text) && !computeHit && !imageHit && !mediaHit && !activeYoutubeHit && !activeSearchHit;

  if (privilegedOnly) return { route: "A", heavy: false, profile: "", reason: "privileged_or_risky", message: "" };
  if (foregroundOnly && !computeHit && !imageHit && !mediaHit && !activeYoutubeHit && !activeSearchHit && !contentHit) {
    return { route: "A", heavy: false, profile: "", reason: "foreground_only", message: "" };
  }

  // Respect explicitly disabled capability switches (e.g. YouTube disabled by default for prompt-injection safety)
  if (youtubeHit && !activeYoutubeHit && !computeHit && !contentHit) {
    return { route: "A", heavy: false, profile: "", reason: "switch_youtube_off", message: "" };
  }

  const compactLen = text.replace(/\s+/g, "").length;
  if (compactLen <= 14 && !computeHit && !imageHit && !mediaHit && !activeYoutubeHit && !activeSearchHit && !contentHit) {
    return { route: "A", heavy: false, profile: "", reason: "short_quick_qa", message: "" };
  }

  if (pool.idle <= 0) {
    return { route: "A", heavy: false, profile: "", reason: "pool_full", message: "" };
  }

  // Hard Dual-Core Boundary: pure code / refactoring / debugging / shared-project engineering stays in Antigravity (Tier A);
  // Gemini Desktop (GA) owns audio, video, image, UI/visual design, deep research, content pipelines, search & YouTube.
  const isGaDomain =
    imageHit ||
    mediaHit ||
    activeYoutubeHit ||
    activeSearchHit ||
    contentHit ||
    profile === "ui" ||
    profile === "research" ||
    profile === "xpost" ||
    profile === "image" ||
    profile === "media" ||
    profile === "search" ||
    profile === "youtube";
  if (!isGaDomain) {
    return { route: "A", heavy: false, profile: "", reason: "code_stays_local", message: "" };
  }

  // Tier B (YouTube / Google Search / Media Factory)
  if (activeYoutubeHit && !contentHit && !displayHit) {
    return {
      route: "B",
      heavy: false,
      profile: "youtube",
      targetDir,
      matchedMount,
      reason: "ga_youtube",
      message:
        `[GA-AUTO·B档YouTube必派] 目录已挂(${matchedMount})｜${slotInfo}${ctxTag}｜外脑=youtube（已开启 YouTube 路由开关）。` +
        `首步调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${targetDir}", profile:"youtube"}) 使用桌面端 youtube_mcp / load_video 搜索或总结，严格隔离不可信视频文本。`,
    };
  }

  if (activeSearchHit && !contentHit && !displayHit && !computeHit) {
    return {
      route: "B",
      heavy: false,
      profile: "search",
      targetDir,
      matchedMount,
      reason: "ga_google_search",
      message:
        `[GA-AUTO·B档Google搜索必派] 目录已挂(${matchedMount})｜${slotInfo}${ctxTag}｜外脑=search。` +
        `首步调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${targetDir}", profile:"search"}) 走 GA 原生 google:search + google:browse 获取实时结果与来源链接。`,
    };
  }

  // Tier B (Media Factory): Nano Banana image gen / Lyria 3.5 music / TTS / 16:9 & 9:16 MP4 & GIF / multimodal inspection
  if ((imageHit || mediaHit) && !contentHit && !displayHit) {
    const mediaProfile = imageHit ? "image" : "media";
    const mediaDesc = imageHit
      ? "GA 内置 Nano Banana 2048px 生图/信息图引擎（0 反重力生图额度）"
      : videoGifHit
        ? "GA 16:9/9:16 动效 MP4 与高画质调色板 GIF 合成引擎（注：官方桌面端暂无原生 Veo）"
        : "GA 内置 Lyria 3.5 音乐 / TTS 配音与多模态看图引擎";
    return {
      route: "B",
      heavy: false,
      profile: mediaProfile,
      targetDir,
      matchedMount,
      reason: imageHit ? "ga_media_image" : "ga_media_audio_video",
      message:
        `[GA-AUTO·B档媒体必派] 目录已挂(${matchedMount})｜${slotInfo}${ctxTag}｜外脑=${mediaProfile}。` +
        `【硬性双核调度】首步必须调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${targetDir}", profile:"${mediaProfile}"}) 走 ${mediaDesc}，` +
        `传极简主题与目标落盘路径（GA 自己读 .ga-brain 规范并落盘文件，只回 ≤12 行路径清单，反重力最后拿成品验收；严禁本地静默绕过）。`,
    };
  }

  // Tier C: Dual-core parallel scatter-gather (Content/PPT/Video pipelines OR Compute+Display)
  if (contentHit || (computeHit && displayHit) || (computeHit && compactLen >= 65) || ((imageHit || mediaHit) && displayHit)) {
    const maxParallel = Math.min(pool.idle, 3);
    return {
      route: "C",
      heavy,
      profile,
      targetDir,
      matchedMount,
      reason: contentHit ? "content_dual_core" : "dual_core_parallel",
      message:
        `[GA-AUTO·C档双核并行必派] 目录已挂(${matchedMount})｜${slotInfo}${ctxTag}｜外脑=${profile}。` +
        `【硬性双核调度】首轮必须拆出 1~${maxParallel} 路后台重活（联网调研/资料脱水/Nano Banana 生图/Lyria BGM/初稿自检/多版原型/排查单测）` +
        `通过 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${targetDir}"${profArg}${heavy ? ", heavy:true" : ""}}) 并发甩进 GA 后台${heavyTag}；` +
        `反重力 0 阻塞同步做前台定调与终验，收 ≤12 行路径清单合流，仅用一行播报分工（漏派将被 Watchdog 记录并追问纠偏）。`,
    };
  }

  // Tier B: Background offload
  if (computeHit || (mode === "aggressive" && highCtx && RE_MEDIUM_WORK.test(text) && compactLen > 14)) {
    return {
      route: "B",
      heavy,
      profile,
      targetDir,
      matchedMount,
      reason: shortDiagHit ? "short_diag_or_research" : computeHit ? "compute_heavy" : "high_context_offload",
      message:
        `[GA-AUTO·B档后台分流必派] 目录已挂(${matchedMount})｜${slotInfo}${ctxTag}｜外脑=${profile}。` +
        `【硬性双核调度】命中 GA 高杠杆重算区：首步请调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${targetDir}"${profArg}${heavy ? ", heavy:true" : ""}}) 异步派给 GA 后台执行${heavyTag}` +
        `（旧会话未刷新工具时用 run_command WaitMsBeforeAsync=500 跑 gemini-app-run），产物落盘只回 ≤12 行清单，反重力负责一行播报与真机验收。`,
    };
  }

  return { route: "A", heavy: false, profile: "", reason: "default_local", message: "" };
}

export function evaluateMidTurnWatchdog({
  activeTrigger,
  transcriptPath = "",
  pool,
  appRunning,
  stateDir = resolveStateDir(),
  nowMs = Date.now(),
}) {
  if (!activeTrigger || activeTrigger.reconciled || activeTrigger.nudged) {
    return { shouldInject: false, shouldHeal: false, healReason: "", message: "" };
  }
  if (nowMs - Number(activeTrigger.tsMs || 0) > ACTIVE_TRIGGER_TTL_MS) {
    return { shouldInject: false, shouldHeal: false, healReason: "", message: "" };
  }

  const check = hasGaDispatchedSince(activeTrigger, { transcriptPath, stateDir });
  if (check.dispatched) {
    return { shouldInject: false, shouldHeal: false, healReason: "", message: "", dispatchedVia: check.via };
  }

  const recentErr = readRecentDispatchError(Number(activeTrigger.tsMs || 0), stateDir);
  if (recentErr) {
    return {
      shouldInject: false,
      shouldHeal: true,
      healReason: `mid_turn_dispatch_err_${recentErr.returncode || "unknown"}`,
      message: "",
    };
  }

  if (!appRunning) {
    return { shouldInject: false, shouldHeal: false, healReason: "", message: "" };
  }

  if (!pool || pool.idle <= 0 || pool.deadBusy > 0) {
    return {
      shouldInject: false,
      shouldHeal: true,
      healReason: "mid_turn_pool_stalled",
      message: "",
    };
  }

  const profArg = activeTrigger.profile ? `, profile:"${activeTrigger.profile}"` : "";
  const heavyArg = activeTrigger.heavy ? ", heavy:true" : "";
  return {
    shouldInject: true,
    shouldHeal: false,
    healReason: "",
    message:
      `[GA-WATCHDOG·漏跑实时纠偏] 本轮已触发 ${activeTrigger.route} 档（外脑=${activeTrigger.profile || "code"}，GA 空闲 ${pool.idle}/${pool.total} 槽），但首步未检测到 gemini-app 派发回执！` +
      `若非 ≤15 秒单行微调或等待用户确认，请立刻调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${activeTrigger.targetDir}"${profArg}${heavyArg}}) 把重活派给 GA 后台，禁止静默吞单。`,
  };
}

export function reconcileTurnOnStop({
  activeTrigger,
  payload = {},
  pool,
  appRunning,
  stateDir = resolveStateDir(),
  nowMs = Date.now(),
}) {
  if (!activeTrigger || activeTrigger.reconciled) {
    return { output: { decision: "allow" }, reconcileEvent: null, shouldHeal: false, healReason: "", markReconciled: false };
  }
  if (nowMs - Number(activeTrigger.tsMs || 0) > ACTIVE_TRIGGER_TTL_MS) {
    return { output: { decision: "allow" }, reconcileEvent: null, shouldHeal: false, healReason: "", markReconciled: true };
  }

  const transcriptPath = payload.transcriptPath || "";
  const check = hasGaDispatchedSince(activeTrigger, { transcriptPath, stateDir });
  const nowSec = Math.round(nowMs / 10) / 100;
  const iso = new Date(nowMs).toISOString();
  const model = String(payload.modelName || "");

  if (check.dispatched) {
    return {
      output: { decision: "allow" },
      markReconciled: true,
      shouldHeal: false,
      healReason: "",
      reconcileEvent: {
        type: "reconcile",
        trigger_id: activeTrigger.triggerId,
        ts: nowSec,
        iso,
        conv_id: activeTrigger.convId || payload.conversationId || "",
        route: activeTrigger.route,
        profile: activeTrigger.profile,
        outcome: "dispatched",
        via: check.via,
        model,
      },
    };
  }

  const recentErr = readRecentDispatchError(Number(activeTrigger.tsMs || 0), stateDir);
  let missReason = "model_bypassed";
  let shouldHeal = false;
  if (recentErr) {
    missReason = `dispatch_error_code_${recentErr.returncode || "unknown"}`;
    shouldHeal = true;
  } else if (!appRunning) {
    missReason = "app_closed";
  } else if (!pool || (pool.idle <= 0 && Number(pool.busy || 0) >= 4)) {
    missReason = "pool_busy";
  }

  const canForceContinue =
    activeTrigger.route === "FORCE_B" &&
    !activeTrigger.forcedContinue &&
    missReason === "model_bypassed" &&
    !payload.continuationActive &&
    String(payload.terminationReason || "NO_TOOL_CALL") === "NO_TOOL_CALL";

  if (canForceContinue) {
    const profArg = activeTrigger.profile ? `, profile:"${activeTrigger.profile}"` : "";
    return {
      output: {
        decision: "continue",
        reason:
          `[GA-WATCHDOG·强制补派拦截] 用户明确要求交给 Gemini App (GA) 后台执行，但本轮尚未调用 gemini-app.dispatch_async！` +
          `请立即调用 call_mcp_tool(ServerName="gemini-app", ToolName="dispatch_async", Arguments={dir:"${activeTrigger.targetDir}"${profArg}}) 完成派发后再结束回复。`,
      },
      markReconciled: false,
      markForcedContinue: true,
      shouldHeal: false,
      healReason: "",
      reconcileEvent: {
        type: "reconcile",
        trigger_id: activeTrigger.triggerId,
        ts: nowSec,
        iso,
        conv_id: activeTrigger.convId || payload.conversationId || "",
        route: activeTrigger.route,
        profile: activeTrigger.profile,
        outcome: "forced_continue",
        miss_reason: missReason,
        model,
      },
    };
  }

  return {
    output: { decision: "allow" },
    markReconciled: true,
    shouldHeal,
    healReason: shouldHeal ? `stop_${missReason}` : "",
    reconcileEvent: {
      type: "reconcile",
      trigger_id: activeTrigger.triggerId,
      ts: nowSec,
      iso,
      conv_id: activeTrigger.convId || payload.conversationId || "",
      route: activeTrigger.route,
      profile: activeTrigger.profile,
      outcome: "missed",
      miss_reason: missReason,
      model,
    },
  };
}

function handleStopEvent(payload, emit) {
  const artifactDir = payload.artifactDirectoryPath || "";
  const statePath = artifactDir ? path.join(artifactDir, "scratch", ".ga_router_hook_state.json") : "";
  const hookState = readHookState(statePath);
  const activeTrigger = hookState.activeTrigger;
  if (!activeTrigger || activeTrigger.reconciled) {
    emit({ decision: "allow" });
    return;
  }

  const stateDir = resolveStateDir();
  const pool = readPoolSnapshot(path.join(stateDir, "conv_pool.json"));
  const appRunning = isGeminiAppRunning();
  const res = reconcileTurnOnStop({
    activeTrigger,
    payload,
    pool,
    appRunning,
    stateDir,
  });

  if (res.reconcileEvent) {
    appendTriggerEvent(res.reconcileEvent, stateDir);
  }
  if (res.shouldHeal) {
    spawnAutoHealIfNeeded({
      targetDir: activeTrigger.targetDir || payload.cwd || "",
      reason: res.healReason || "stop_watchdog",
      stateDir,
    });
  }
  if (statePath && res.markReconciled) {
    writeHookState(statePath, {
      ...hookState,
      activeTrigger: { ...activeTrigger, reconciled: true, reconciledAt: Date.now() },
    });
  } else if (statePath && res.markForcedContinue) {
    writeHookState(statePath, {
      ...hookState,
      activeTrigger: { ...activeTrigger, forcedContinue: true, forcedAt: Date.now() },
    });
  }
  emit(res.output);
}

async function handlePreInvocationEvent(payload, emit) {
  const invNum = Number(payload.invocationNum || 0);
  const artifactDir = payload.artifactDirectoryPath || "";
  const convId = payload.conversationId || "unknown";
  const statePath = artifactDir ? path.join(artifactDir, "scratch", ".ga_router_hook_state.json") : "";
  const stateDir = resolveStateDir();
  const poolFile = path.join(stateDir, "conv_pool.json");
  writeAntigravitySessionBeacon({
    convId,
    cwd: payload.cwd || (Array.isArray(payload.workspacePaths) ? payload.workspacePaths[0] : "") || "",
    workspacePaths: payload.workspacePaths || [],
    stateDir,
  });

  // Mid-turn Watchdog check on invocationNum === 1 (zero loop: fires at most once per turn)
  if (invNum >= 1) {
    if (invNum === 1 && statePath) {
      const hookState = readHookState(statePath);
      const activeTrigger = hookState.activeTrigger;
      if (activeTrigger && !activeTrigger.reconciled && !activeTrigger.nudged) {
        const pool = readPoolSnapshot(poolFile);
        const appRunning = isGeminiAppRunning();
        const wd = evaluateMidTurnWatchdog({
          activeTrigger,
          transcriptPath: payload.transcriptPath || "",
          pool,
          appRunning,
          stateDir,
        });
        if (wd.dispatchedVia) {
          writeHookState(statePath, {
            ...hookState,
            activeTrigger: { ...activeTrigger, nudged: true, verifiedMidTurn: wd.dispatchedVia },
          });
          emit({ injectSteps: [] });
          return;
        }
        if (wd.shouldHeal) {
          spawnAutoHealIfNeeded({
            targetDir: activeTrigger.targetDir || payload.cwd || "",
            reason: wd.healReason || "mid_turn_heal",
            stateDir,
          });
        }
        if (wd.shouldInject && wd.message) {
          writeHookState(statePath, {
            ...hookState,
            activeTrigger: { ...activeTrigger, nudged: true, nudgedAt: Date.now() },
          });
          emit({
            injectSteps: [{ systemMessage: { systemMessage: wd.message } }],
          });
          return;
        }
      }
    }
    emit({ injectSteps: [] });
    return;
  }

  const inputText = String(payload.lastUserInput || "").trim();
  if (!inputText) {
    emit({ injectSteps: [] });
    return;
  }

  const cfg = loadRouterConfig();
  const stepKey = `${convId}:${payload.initialNumSteps ?? 0}:${inputText.slice(0, 48)}`;
  const prevHookState = readHookState(statePath);
  if (statePath && prevHookState.lastStepKey === stepKey) {
    emit({ injectSteps: [] });
    return;
  }

  // If Stop just issued a forcedContinue on this exact user turn, keep the existing activeTrigger until final Stop
  if (
    prevHookState.activeTrigger &&
    !prevHookState.activeTrigger.reconciled &&
    prevHookState.activeTrigger.forcedContinue &&
    prevHookState.lastUserInput === inputText
  ) {
    emit({ injectSteps: [] });
    return;
  }

  // Reconcile any unclosed trigger from a prior turn that skipped Stop (e.g., user canceled)
  if (prevHookState.activeTrigger && !prevHookState.activeTrigger.reconciled) {
    const oldTrig = prevHookState.activeTrigger;
    const oldCheck = hasGaDispatchedSince(oldTrig, { transcriptPath: payload.transcriptPath || "", stateDir });
    appendTriggerEvent(
      {
        type: "reconcile",
        trigger_id: oldTrig.triggerId,
        ts: Math.round(Date.now() / 10) / 100,
        iso: new Date().toISOString(),
        conv_id: oldTrig.convId || convId,
        route: oldTrig.route,
        profile: oldTrig.profile,
        outcome: oldCheck.dispatched ? "dispatched" : "missed",
        miss_reason: oldCheck.dispatched ? "" : "turn_interrupted_or_bypassed",
        model: String(payload.modelName || ""),
      },
      stateDir,
    );
  }

  const updateNotice = RE_SMALL_TALK_ONLY.test(inputText) ? "" : maybeCheckAndBuildUpdateNotice();
  const targetDir = payload.cwd || (Array.isArray(payload.workspacePaths) ? payload.workspacePaths[0] : "") || "";
  const dtPreRouteNotice = await buildDeepThinkPreRouteNotice({
    inputText,
    cwd: targetDir || process.cwd(),
  });

  const pool = readPoolSnapshot(poolFile);
  if (pool.deadBusy > 0) {
    spawnAutoHealIfNeeded({
      targetDir: payload.cwd || "",
      reason: "dead_busy_lease_detected",
      stateDir,
    });
  }

  const matchedMount = pool.exists && pool.total > 0 ? matchMountedDir(targetDir, pool.mounts) : "";
  if (!pool.exists || pool.total === 0 || !matchedMount) {
    const localOnlyMsg = [dtPreRouteNotice, updateNotice].filter(Boolean).join("\n");
    if (statePath) {
      writeHookState(statePath, {
        lastStepKey: stepKey,
        lastUserInput: inputText,
        route: "A",
        at: Date.now(),
        activeTrigger: null,
      });
    }
    if (localOnlyMsg) {
      emit({ injectSteps: [{ systemMessage: { systemMessage: localOnlyMsg } }] });
      return;
    }
    emit({ injectSteps: [] });
    return;
  }

  const appRunning = isGeminiAppRunning();
  const radarNotice = RE_SMALL_TALK_ONLY.test(inputText)
    ? ""
    : buildProactiveRadarNotice({ stateDir, appRunning });
  const contextTokens = readContextTokensFromTranscript(payload.transcriptPath || "");
  const decision = decideRoute({
    inputText,
    cwd: payload.cwd,
    workspacePaths: payload.workspacePaths || [],
    pool,
    appRunning,
    contextTokens,
    mode: cfg.mode,
    highContextTokens: cfg.highContextTokens,
  });

  const finalMessage = [dtPreRouteNotice, decision.message, radarNotice, updateNotice].filter(Boolean).join("\n");
  if (!finalMessage) {
    if (statePath) {
      writeHookState(statePath, {
        lastStepKey: stepKey,
        lastUserInput: inputText,
        route: "A",
        at: Date.now(),
        activeTrigger: null,
      });
    }
    emit({ injectSteps: [] });
    return;
  }

  let activeTrigger = null;
  if (decision.route === "B" || decision.route === "C" || decision.route === "FORCE_B") {
    const nowMs = Date.now();
    const triggerId = `tr-${nowMs.toString(36)}-${Math.random().toString(36).slice(2, 6)}`;
    let transcriptOffset = 0;
    try {
      if (payload.transcriptPath && fs.existsSync(payload.transcriptPath)) {
        transcriptOffset = fs.statSync(payload.transcriptPath).size;
      }
    } catch {
      transcriptOffset = 0;
    }
    activeTrigger = {
      triggerId,
      convId,
      tsMs: nowMs,
      route: decision.route,
      profile: decision.profile || "code",
      heavy: Boolean(decision.heavy),
      reason: decision.reason,
      targetDir,
      matchedMount,
      transcriptOffset,
      nudged: false,
      forcedContinue: false,
      reconciled: false,
    };
    appendTriggerEvent(
      {
        type: "trigger",
        trigger_id: triggerId,
        ts: Math.round(nowMs / 10) / 100,
        iso: new Date(nowMs).toISOString(),
        conv_id: convId,
        route: decision.route,
        profile: activeTrigger.profile,
        heavy: activeTrigger.heavy,
        reason: decision.reason,
        target_dir: targetDir,
        mount_dir: matchedMount,
        pool_idle: pool.idle,
        pool_total: pool.total,
        model: String(payload.modelName || ""),
      },
      stateDir,
    );
  }

  if (statePath) {
    writeHookState(statePath, {
      lastStepKey: stepKey,
      lastUserInput: inputText,
      route: decision.route,
      at: Date.now(),
      activeTrigger,
    });
  }

  emit({
    injectSteps: [{ systemMessage: { systemMessage: finalMessage } }],
  });
}

async function main() {
  const cliEvent = String(process.argv[2] || "").trim();
  const isStopCli = cliEvent.toLowerCase() === "stop";
  let emitted = false;
  const emitOnce = (obj) => {
    if (emitted) return;
    emitted = true;
    process.stdout.write(JSON.stringify(obj));
  };
  const emitFallback = (stopMode = isStopCli) => {
    emitOnce(stopMode ? { decision: "allow" } : { injectSteps: [] });
  };

  try {
    let raw = "";
    try {
      raw = fs.readFileSync(0, "utf8");
    } catch {
      emitFallback();
      return;
    }
    if (!raw.trim()) {
      emitFallback();
      return;
    }

    let payload;
    try {
      payload = JSON.parse(raw);
    } catch {
      emitFallback();
      return;
    }

    const eventName = String(payload.hookEventName || cliEvent || "PreInvocation");
    if (eventName === "Stop" || isStopCli) {
      handleStopEvent(payload, emitOnce);
      return;
    }
    await handlePreInvocationEvent(payload, emitOnce);
  } catch {
    emitFallback();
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
  main();
}
