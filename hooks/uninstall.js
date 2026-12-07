#!/usr/bin/env node

const fs = require("fs");
const os = require("os");
const path = require("path");
const cp = require("child_process");

const home = os.homedir();
// Match the dir, not "update.js": the narrower marker used to orphan the lifecycle hooks.
const MARKER = path.join(home, ".claude", "statusbar");
const shellQuote = (value) => `'${value.replace(/'/g, `'\\''`)}'`;
const quotedMarkerPrefix = shellQuote(MARKER).slice(0, -1);
const isOurs = (command) =>
  command.includes(MARKER) || command.includes(quotedMarkerPrefix);
const settingsPath = path.join(home, ".claude", "settings.json");

// Tear down the desktop watcher LaunchAgent (best-effort; safe if absent).
const AGENT_LABEL = "com.local.claudestatusbar.watcher";
const agentPlist = path.join(home, "Library", "LaunchAgents", AGENT_LABEL + ".plist");
try { cp.execSync(`launchctl bootout gui/${process.getuid()}/${AGENT_LABEL}`, { stdio: "ignore" }); } catch {}
if (fs.existsSync(agentPlist)) { fs.rmSync(agentPlist); console.log("Removed desktop watcher LaunchAgent."); }
try { cp.execSync("pkill -x ClaudeStatusBar", { stdio: "ignore" }); } catch {}

// Removes our hooks from one settings file. Returns false when there is nothing to do.
const removeFrom = (file) => {
  if (!fs.existsSync(file)) return false;
  let settings;
  try { settings = JSON.parse(fs.readFileSync(file, "utf8")); } catch { return false; }
  for (const evt of Object.keys(settings.hooks || {})) {
    settings.hooks[evt] = (settings.hooks[evt] || [])
      .map((e) => ({ ...e, hooks: (e.hooks || []).filter((h) => !isOurs(h.command || "")) }))
      .filter((e) => (e.hooks || []).length > 0);
    if (settings.hooks[evt].length === 0) delete settings.hooks[evt];
  }
  fs.writeFileSync(file, JSON.stringify(settings, null, 2) + "\n");
  return true;
};

const codexHooksPath = path.join(home, ".codex", "hooks.json");
if (removeFrom(codexHooksPath)) console.log("Removed status-bar hooks from", codexHooksPath);

if (!removeFrom(settingsPath)) { console.log("No settings.json; nothing to do."); process.exit(0); }
console.log("Removed status-bar hooks from", settingsPath);
