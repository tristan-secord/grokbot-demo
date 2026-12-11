#!/usr/bin/env node
// Apply the bot definitions and automations in orca/ to an Orca server.
//
//   node orca/scripts/apply.mjs --plan   # show what would change; changes nothing
//   node orca/scripts/apply.mjs          # apply
//
// Safe to run twice: files are written only when their content differs, and
// automations are matched by name and edited instead of created again.
// It never creates a bot (that needs the owner to accept a card); it prints the
// bots that still need creating by hand. It never connects a connector either
// (same reason); it prints the connectors each bot expects. It never touches bot.json, AGENTS.md,
// CLAUDE.md, memory or any other file it does not own.
//
// Environment:
//   ORCA_BIN          orca CLI to run (default: orca)
//   ORCA_PROFILE_DIR  Orca profile directory on this host (default: /var/lib/orca/profile)
//   ORCA_APPLY_FORCE_VERSION=1  run on an Orca version this script was not tested on

import { execFileSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const TESTED_ORCA_VERSIONS = ["1.4.299"];

const here = path.dirname(fileURLToPath(import.meta.url));
export const ORCA_DIR = path.resolve(here, "..");

// ---------- reading the repo ----------

export function loadBots(orcaDir = ORCA_DIR) {
  const botsDir = path.join(orcaDir, "bots");
  return readdirSync(botsDir)
    .filter((dir) => existsSync(path.join(botsDir, dir, "definition.json")))
    .sort()
    .map((dir) => {
      const def = JSON.parse(readFileSync(path.join(botsDir, dir, "definition.json"), "utf8"));
      return { dir, ...def, root: path.join(botsDir, dir) };
    });
}

/** Orca connectors a bot may list in `connectors` (`orca bot connectors --offer <service>`). */
export const CONNECTOR_SERVICES = ["slack", "linear", "github", "google"];

/** Problems with one bot definition, as messages; empty when it is valid. */
export function validateDefinition(def) {
  const errors = [];
  const where = def.dir ?? def.name ?? "definition";
  if (def.connectors === undefined) return errors;
  if (!Array.isArray(def.connectors)) return [`${where}: "connectors" must be an array`];
  const seen = new Set();
  for (const service of def.connectors) {
    if (!CONNECTOR_SERVICES.includes(service)) {
      errors.push(`${where}: unknown connector ${JSON.stringify(service)} (known: ${CONNECTOR_SERVICES.join(", ")})`);
    } else if (seen.has(service)) {
      errors.push(`${where}: connector "${service}" is listed twice`);
    }
    seen.add(service);
  }
  return errors;
}

/** The connectors a bot expects; none when the field is absent. */
export function connectorsOf(def) {
  return def.connectors ?? [];
}

export function loadAutomations(orcaDir = ORCA_DIR) {
  const autoDir = path.join(orcaDir, "automations");
  return readdirSync(autoDir)
    .filter((f) => f.endsWith(".json"))
    .sort()
    .map((f) => ({ file: f, ...JSON.parse(readFileSync(path.join(autoDir, f), "utf8")) }));
}

/** Files under dir, relative paths, sorted. */
export function listFiles(dir, prefix = "") {
  const out = [];
  for (const name of readdirSync(dir).sort()) {
    const full = path.join(dir, name);
    const rel = prefix ? `${prefix}/${name}` : name;
    if (statSync(full).isDirectory()) out.push(...listFiles(full, rel));
    else out.push(rel);
  }
  return out;
}

/**
 * The files apply owns for a bot: [{ src, dest }] with dest relative to the bot's server folder.
 * definition.json (and so `connectors`) stays in the repo; it is never written to the server.
 */
export function ownedFiles(bot, orcaDir = ORCA_DIR) {
  const files = listFiles(bot.root)
    .filter((rel) => rel !== "definition.json")
    .map((rel) => ({ src: path.join(bot.root, rel), dest: rel }));
  for (const skill of bot.skills) {
    const skillDir = path.join(orcaDir, "skills", skill);
    for (const rel of listFiles(skillDir)) {
      files.push({ src: path.join(skillDir, rel), dest: `skills/${skill}/${rel}` });
    }
  }
  return files;
}

/** First paragraph of SOUL.md after the heading: the bot's purpose for `orca bot create`. */
export function purposeOf(bot) {
  const soul = readFileSync(path.join(bot.root, "SOUL.md"), "utf8");
  const paragraphs = soul.split(/\n\s*\n/).map((p) => p.trim()).filter((p) => p && !p.startsWith("#"));
  return (paragraphs[0] ?? "").replace(/\s+/g, " ");
}

/** Quote a value for a POSIX shell, so a printed command can be pasted as is. */
export function shellQuote(value) {
  return `'${String(value).replaceAll("'", `'\\''`)}'`;
}

// ---------- automations: repo file <-> orca CLI ----------

/** Render one saved event (from `orca automations list --json`) as an --on rule. */
export function renderEvent(on) {
  const names = on.names ?? {};
  const parts = [`${on.source}.${on.event}`];
  if (on.in?.length) {
    const places = on.in.map((ref) => {
      const name = names[ref] ?? ref;
      // Linear teams are named "<KEY> <Name>"; the --on rule takes the key.
      return on.source === "linear" && ref.includes(":team:") ? name.split(" ")[0] : name;
    });
    parts.push(`in=${places.join(",")}`);
  }
  if (on.project?.length) parts.push(`project="${on.project.map((ref) => names[ref] ?? ref).join(",")}"`);
  if (on.fromOwner) parts.push("from=me");
  return parts.join(" ");
}

export function precheckCommand(auto, botDir) {
  return auto.precheck ? auto.precheck.command.replaceAll("{{botDir}}", botDir) : null;
}

/** The part of a saved automation that apply manages, in the repo's terms. */
export function normalizeSaved(saved) {
  return {
    botId: saved.bot?.botId ?? null,
    enabled: saved.enabled,
    trigger: saved.rrule ?? null,
    on: (saved.on ?? []).map(renderEvent),
    precheck: saved.precheck ? { command: saved.precheck.command, timeoutSeconds: saved.precheck.timeoutSeconds } : null,
    runsIn: saved.bot?.runsIn ?? null,
    resultsTo: saved.bot?.resultsTo ?? null,
    model: saved.bot?.agentSetup?.launch?.model ?? null,
    timezone: saved.timezone ?? null,
    missedRunGraceMinutes: saved.missedRunGraceMinutes ?? null,
    prompt: saved.prompt,
  };
}

export function normalizeWanted(auto, botId, botDir) {
  const command = precheckCommand(auto, botDir);
  return {
    botId,
    enabled: auto.enabled,
    trigger: auto.trigger ?? null,
    on: auto.on ?? [],
    precheck: command ? { command, timeoutSeconds: auto.precheck.timeoutSeconds } : null,
    runsIn: auto.runsIn,
    resultsTo: auto.resultsTo,
    model: auto.model ?? null,
    timezone: auto.timezone ?? null,
    missedRunGraceMinutes: auto.missedRunGraceMinutes ?? null,
    prompt: auto.prompt,
  };
}

function commonArgs(auto, botDir) {
  const args = ["--prompt", auto.prompt, "--runs-in", auto.runsIn, "--results-to", auto.resultsTo];
  // `model` (optional) runs this automation on another model of the bot's agent; needs runsIn "new".
  if (auto.model) args.push("--model", auto.model);
  const command = precheckCommand(auto, botDir);
  if (command) args.push("--precheck", command, "--precheck-timeout", String(auto.precheck.timeoutSeconds));
  if (auto.timezone) args.push("--timezone", auto.timezone);
  if (auto.missedRunGraceMinutes != null) args.push("--missed-run-grace-minutes", String(auto.missedRunGraceMinutes));
  args.push(auto.enabled ? "--enabled" : "--disabled");
  return args;
}

export function createArgs(auto, botName, botDir) {
  const args = ["automations", "create", "--name", auto.name, "--bot", botName];
  if (auto.trigger) args.push("--trigger", auto.trigger);
  for (const rule of auto.on ?? []) args.push("--on", rule);
  return [...args, ...commonArgs(auto, botDir), "--json"];
}

export function editArgs(auto, saved, botDir) {
  const args = ["automations", "edit", saved.id];
  if (auto.trigger) args.push("--trigger", auto.trigger);
  else if (saved.rrule) args.push("--trigger", "none");
  if (auto.on?.length) for (const rule of auto.on) args.push("--on", rule);
  else if (saved.on?.length) args.push("--on", "none");
  if (!auto.precheck && saved.precheck) args.push("--precheck", "");
  if (!auto.model && saved.bot?.agentSetup) args.push("--agent", "bot");
  return [...args, ...commonArgs(auto, botDir), "--json"];
}

// ---------- running ----------

function orca(args) {
  const out = execFileSync(process.env.ORCA_BIN || "orca", args, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
  return out;
}

function orcaJson(args) {
  const parsed = JSON.parse(orca([...args, "--json"]));
  if (parsed.ok === false) throw new Error(`orca ${args.join(" ")} failed: ${JSON.stringify(parsed.error ?? parsed)}`);
  return parsed.result ?? parsed;
}

/** Find the bot's folder on this host: serverFolder first, then any folder whose bot.json has the bot's id. */
export function findBotFolder(profileDir, def, botId) {
  const botsDir = path.join(profileDir, "bots");
  const idOf = (folder) => {
    try {
      return JSON.parse(readFileSync(path.join(botsDir, folder, "bot.json"), "utf8")).id;
    } catch {
      return null;
    }
  };
  if (def.serverFolder && idOf(def.serverFolder) === botId) return path.join(botsDir, def.serverFolder);
  if (!existsSync(botsDir)) return null;
  const match = readdirSync(botsDir).find((folder) => idOf(folder) === botId);
  return match ? path.join(botsDir, match) : null;
}

function syncFile(src, dest, plan) {
  const want = readFileSync(src);
  const mode = statSync(src).mode & 0o111 ? 0o755 : 0o644;
  const have = existsSync(dest) ? readFileSync(dest) : null;
  const modeOk = have !== null && (statSync(dest).mode & 0o777) === mode;
  if (have !== null && have.equals(want) && modeOk) return "unchanged";
  if (!plan) {
    mkdirSync(path.dirname(dest), { recursive: true });
    writeFileSync(dest, want);
    chmodSync(dest, mode);
  }
  return have === null ? "create" : "update";
}

function main(argv) {
  const plan = argv.includes("--plan");
  if (argv.some((a) => a !== "--plan")) {
    console.error("usage: node orca/scripts/apply.mjs [--plan]");
    return 2;
  }
  const profileDir = process.env.ORCA_PROFILE_DIR || "/var/lib/orca/profile";
  const bots = loadBots();
  const invalid = bots.flatMap(validateDefinition);
  if (invalid.length) {
    for (const message of invalid) console.error(`Invalid bot definition: ${message}`);
    return 1;
  }
  const verb = (s) => (plan ? `would ${s}` : s);

  const version = orca(["--version"]).trim();
  if (!TESTED_ORCA_VERSIONS.includes(version) && process.env.ORCA_APPLY_FORCE_VERSION !== "1") {
    console.error(`Orca ${version} is not a tested version (${TESTED_ORCA_VERSIONS.join(", ")}). The bot folder layout is undocumented.`);
    console.error("Check it, then rerun with ORCA_APPLY_FORCE_VERSION=1.");
    return 1;
  }

  const automations = loadAutomations();
  const live = orcaJson(["bot", "list"]).bots;
  console.log(`${plan ? "Plan" : "Apply"}: ${bots.length} bots, ${automations.length} automations, Orca ${version}, profile ${profileDir}`);

  const resolved = new Map(); // dir -> { def, id, folder }
  const missing = [];
  let failed = false;

  console.log("\nBot files:");
  for (const def of bots) {
    const liveBot = live.find((b) => b.name === def.name);
    if (!liveBot) {
      missing.push(def);
      console.log(`  ${def.name}: not on this server (skipped)`);
      continue;
    }
    const folder = findBotFolder(profileDir, def, liveBot.id);
    if (!folder) {
      console.log(`  ${def.name}: bot exists (${liveBot.id}) but no folder under ${profileDir}/bots has its bot.json; skipped`);
      failed = true;
      continue;
    }
    resolved.set(def.dir, { def, id: liveBot.id, folder });
    const counts = { create: 0, update: 0, unchanged: 0 };
    for (const f of ownedFiles(def)) {
      const result = syncFile(f.src, path.join(folder, f.dest), plan);
      counts[result]++;
      if (result !== "unchanged") console.log(`  ${def.name}: ${verb(result)} ${path.relative(profileDir, path.join(folder, f.dest))}`);
    }
    const extra = existsSync(path.join(folder, "skills"))
      ? readdirSync(path.join(folder, "skills")).filter((s) => !def.skills.includes(s))
      : [];
    console.log(`  ${def.name} -> ${folder}: ${counts.create} new, ${counts.update} changed, ${counts.unchanged} unchanged` +
      (extra.length ? `; skills on the server not in the repo (left alone): ${extra.join(", ")}` : ""));
  }

  console.log("\nAutomations:");
  const saved = orcaJson(["automations", "list"]).automations;
  for (const auto of automations) {
    const target = resolved.get(auto.bot);
    if (!target) {
      console.log(`  "${auto.name}": skipped, bot ${auto.bot} is not on this server`);
      continue;
    }
    const same = saved.filter((s) => s.name === auto.name);
    if (same.length > 1) {
      console.log(`  "${auto.name}": ${same.length} automations have this name; fix by hand, skipped`);
      failed = true;
      continue;
    }
    const args = same.length ? editArgs(auto, same[0], target.folder) : createArgs(auto, target.def.name, target.folder);
    if (same.length) {
      const have = normalizeSaved(same[0]);
      const want = normalizeWanted(auto, target.id, target.folder);
      if (JSON.stringify(have) === JSON.stringify(want)) {
        console.log(`  "${auto.name}": unchanged`);
        continue;
      }
      if (have.botId !== want.botId) {
        console.log(`  "${auto.name}": runs as another bot on this server; \`orca automations edit\` cannot move it, fix by hand, skipped`);
        failed = true;
        continue;
      }
    }
    console.log(`  "${auto.name}": ${verb(same.length ? "edit" : "create")}`);
    if (!plan) {
      try {
        orca(args);
      } catch (err) {
        console.log(`    failed: ${String(err.stderr || err.message).trim()}`);
        failed = true;
      }
    }
  }

  console.log("\nConnectors each bot expects (this script cannot connect them; the owner presses Connect on the card the bot offers with `orca bot connectors --offer <service>`):");
  for (const def of bots) {
    const services = connectorsOf(def);
    console.log(`  ${def.name}: ${services.length ? services.join(", ") : "none"}`);
  }

  if (missing.length) {
    console.log("\nBots to create by hand (each needs the owner to press Create bot on the card):");
    for (const def of missing) {
      console.log(`  orca bot create --offer --name ${shellQuote(def.name)} --agent ${shellQuote(def.agent)} --purpose ${shellQuote(purposeOf(def))}`);
    }
    console.log("Then run this script again.");
  } else {
    console.log("\nAll bots exist on this server.");
  }
  return failed ? 1 : 0;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = main(process.argv.slice(2));
}
