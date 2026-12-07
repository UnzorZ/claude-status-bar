// Codex support: the installer writes ~/.codex/hooks.json, and update.js accepts Codex payloads.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { execFileSync } = require("node:child_process");
const test = require("node:test");

const hooksDir = path.resolve(__dirname, "../hooks");

// Runs a hook script with HOME pointed at a temp folder. execSync is stubbed for the installer
// scripts, so launchctl and pkill do not touch this Mac.
const runScript = (script, home) => {
  const code = `require("node:child_process").execSync = () => {}; require(${JSON.stringify(path.join(hooksDir, script))});`;
  execFileSync(process.execPath, ["-e", code], { env: { ...process.env, HOME: home }, stdio: "pipe" });
};

const tempHome = (t) => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "statusbar-codex-"));
  t.after(() => fs.rmSync(home, { recursive: true, force: true }));
  fs.mkdirSync(path.join(home, ".claude"), { recursive: true });
  return home;
};

const commandsOf = (file) =>
  Object.entries(JSON.parse(fs.readFileSync(file, "utf8")).hooks || {})
    .flatMap(([evt, entries]) => entries.flatMap((e) => (e.hooks || []).map((h) => [evt, h.command || ""])));

test("installs the hooks for Codex only when Codex is present", (t) => {
  const home = tempHome(t);
  const codexHooks = path.join(home, ".codex", "hooks.json");

  runScript("install.js", home);
  assert.equal(fs.existsSync(codexHooks), false, "no ~/.codex, so no hooks.json");

  fs.mkdirSync(path.join(home, ".codex"));
  const unrelated = { matcher: "Bash", hooks: [{ type: "command", command: "echo keep-me" }] };
  fs.writeFileSync(codexHooks, JSON.stringify({ description: "mine", hooks: { PreToolUse: [unrelated] } }));
  runScript("install.js", home);
  runScript("install.js", home); // a second run must not add duplicates

  const all = commandsOf(codexHooks);
  const ours = all.filter(([, c]) => c.includes(path.join(home, ".claude", "statusbar")));
  assert.deepEqual(ours.map(([evt]) => evt).sort(), [
    "Interrupt", "PermissionRequest", "PostToolUse", "PreToolUse",
    "SessionEnd", "SessionStart", "Stop", "UserPromptSubmit",
  ]);
  assert.ok(ours.every(([, c]) => c.endsWith(" codex")), "each command names the agent");
  assert.ok(all.some(([, c]) => c === "echo keep-me"), "other hooks stay");
  assert.equal(JSON.parse(fs.readFileSync(codexHooks, "utf8")).description, "mine");
  // Claude Code's own settings do not get the agent argument or the Codex-only event.
  const claude = commandsOf(path.join(home, ".claude", "settings.json"));
  assert.ok(claude.every(([, c]) => !c.endsWith(" codex")));
  assert.ok(claude.every(([evt]) => evt !== "Interrupt"));

  runScript("uninstall.js", home);
  assert.deepEqual(commandsOf(codexHooks), [["PreToolUse", "echo keep-me"]]);
});

test("update.js writes the state of a Codex session", (t) => {
  const home = tempHome(t);
  const sbDir = path.join(home, ".claude", "statusbar");
  fs.mkdirSync(sbDir, { recursive: true });
  fs.writeFileSync(path.join(sbDir, "quit-intent"), ""); // do not let the hook launch the app
  const send = (event, payload) => {
    execFileSync(process.execPath, [path.join(hooksDir, "update.js"), event, "codex"], {
      env: { ...process.env, HOME: home, CLAUDE_CODE_ENTRYPOINT: "" },
      input: JSON.stringify({ session_id: "thr_123", cwd: "/work/repo", transcript_path: null, ...payload }),
      stdio: ["pipe", "pipe", "pipe"],
    });
    return JSON.parse(fs.readFileSync(path.join(sbDir, "state.d", "thr_123.json"), "utf8"));
  };

  let s = send("pre", { hook_event_name: "PreToolUse", tool_name: "apply_patch" });
  assert.equal(s.state, "tool");
  assert.equal(s.tool, "apply_patch");
  assert.equal(s.label, "Editing");
  assert.equal(s.entrypoint, "codex");
  assert.equal(s.project, "repo");
  assert.ok(s.pid > 1);

  s = send("permreq", { hook_event_name: "PermissionRequest", tool_name: "Bash" });
  assert.equal(s.state, "permission");

  s = send("interrupt", { hook_event_name: "Interrupt" });
  assert.equal(s.state, "idle");
  assert.equal(s.entrypoint, "codex");

  s = send("stop", { hook_event_name: "Stop" });
  assert.equal(s.state, "done");
});
