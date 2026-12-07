#!/usr/bin/env node
// Installs the status-bar hooks into ~/.claude/settings.json (merging, never
// clobbering existing hooks) and copies update.js to ~/.claude/statusbar/.
// Re-runnable: existing status-bar hooks are stripped before re-adding.
// When Codex is installed (~/.codex exists), it also installs the hooks into
// ~/.codex/hooks.json. Codex runs them only after you trust them with /hooks.

const fs = require("fs");
const os = require("os");
const path = require("path");
const cp = require("child_process");

const home = os.homedir();
const sbDir = path.join(home, ".claude", "statusbar");
const MARKER = sbDir; // every hook command we add points inside this dir
const updateDest = path.join(sbDir, "update.js");
const lifecycleDest = path.join(sbDir, "lifecycle.js");
const settingsPath = path.join(home, ".claude", "settings.json");

// Retire the old 0.0.2 background watcher LaunchAgent on upgrade (0.0.3+ self-quits).
const OLD_AGENT_LABEL = "com.local.claudestatusbar.watcher";
const oldAgentPlist = path.join(home, "Library", "LaunchAgents", OLD_AGENT_LABEL + ".plist");
try { cp.execSync(`launchctl bootout gui/${process.getuid()}/${OLD_AGENT_LABEL}`, { stdio: "ignore" }); } catch {}
if (fs.existsSync(oldAgentPlist)) { fs.rmSync(oldAgentPlist); console.log("Removed old desktop watcher LaunchAgent."); }

fs.mkdirSync(sbDir, { recursive: true });
fs.rmSync(path.join(sbDir, "watcher.sh"), { force: true });
// Retire pre-multi-session artifacts (single global state + empty liveness markers).
fs.rmSync(path.join(sbDir, "state.json"), { force: true });
fs.rmSync(path.join(sbDir, "sessions.d"), { recursive: true, force: true });
fs.copyFileSync(path.join(__dirname, "update.js"), updateDest);
fs.copyFileSync(path.join(__dirname, "lifecycle.js"), lifecycleDest);

const shellQuote = (value) => `'${value.replace(/'/g, `'\\''`)}'`;
const quotedMarkerPrefix = shellQuote(MARKER).slice(0, -1);
const isOurs = (command) =>
  command.includes(MARKER) || command.includes(quotedMarkerPrefix);
const cmd = (evt) =>
  `PATH="/opt/homebrew/bin:/usr/local/bin\${PATH:+:$PATH}" node ${shellQuote(updateDest)} ${evt}`;
const life = (evt) =>
  `PATH="/opt/homebrew/bin:/usr/local/bin\${PATH:+:$PATH}" node ${shellQuote(lifecycleDest)} ${evt}`;

const stripOurs = (arr) =>
  (arr || [])
    .map((entry) => ({
      ...entry,
      hooks: (entry.hooks || []).filter((h) => !isOurs(h.command || "")),
    }))
    .filter((entry) => (entry.hooks || []).length > 0);

// Merges our hooks into one settings file. `agent` is appended to each command ("" for Claude Code).
// Returns false when the file exists but is not valid JSON; it is then left untouched.
const installInto = (file, agent, withNotification) => {
  let settings = {};
  if (fs.existsSync(file)) {
    try { settings = JSON.parse(fs.readFileSync(file, "utf8")); } catch (e) {
      if (!agent) throw e;
      return false;
    }
    const bak = file + ".bak-statusbar";
    if (!fs.existsSync(bak)) fs.copyFileSync(file, bak);
  }
  settings.hooks = settings.hooks || {};
  const suffix = agent ? " " + agent : "";
  const add = (evt, command, matched) => {
    settings.hooks[evt] = stripOurs(settings.hooks[evt]);
    const entry = { hooks: [{ type: "command", command: command + suffix }] };
    settings.hooks[evt].push(matched ? { matcher: "*", ...entry } : entry);
  };
  // Status hooks (drive the animation/label)
  add("UserPromptSubmit", cmd("prompt"));
  add("PreToolUse", cmd("pre"), true);
  add("PostToolUse", cmd("post"), true);
  if (withNotification) add("Notification", cmd("notify"));
  else add("Interrupt", cmd("interrupt")); // Codex has no Notification event, but it has Interrupt
  add("PermissionRequest", cmd("permreq"), true);
  add("Stop", cmd("stop"));
  // Lifecycle hooks (launch the app on open; the app quits itself when no longer needed)
  add("SessionStart", life("start"));
  add("SessionEnd", life("end"));
  fs.writeFileSync(file, JSON.stringify(settings, null, 2) + "\n");
  return true;
};

installInto(settingsPath, "", true);

const codexDir = path.join(home, ".codex");
const codexHooksPath = path.join(codexDir, "hooks.json");
if (fs.existsSync(codexDir)) {
  if (installInto(codexHooksPath, "codex", false)) {
    console.log("Installed status-bar hooks into", codexHooksPath, "(run /hooks in Codex to trust them)");
  } else {
    console.log("Skipped", codexHooksPath, "(not valid JSON)");
  }
}
console.log("Installed status-bar hooks into", settingsPath);
console.log("Scripts:", updateDest, "and", lifecycleDest);
console.log("Backup (first run only):", settingsPath + ".bak-statusbar");
