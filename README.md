

A tiny macOS menu bar app that shows **Claude Code's live status**: an animated Claude icon while it's thinking or running a tool, a yellow dot when it's awaiting your permission, and the elapsed time of the current turn. Lightweight, no window, no dock icon, no usage dashboards.

Built so you can tab away during a long "thinking" stretch and still see, at a glance, whether Claude is working, waiting on you, or done.

<img width="480" height="383" alt="Screen Recording 2026-07-10 at 12 32 23 AM" src="https://github.com/user-attachments/assets/f5d77b7c-f41d-4276-b28f-e1cf655fd323" />

> [!NOTE]
> This repository is a fork of **[m1ckc3s/claude-status-bar](https://github.com/m1ckc3s/claude-status-bar)**, the original Claude Status Bar by [@mickces](https://x.com/mickces). All the credit for the app goes to the original project. If you want the official app, install it from there. This fork only adds more Clawd animations.

## Changes in this fork

The **Clawd™** animation style of the original app shows one walk cycle. In this fork, Clawd plays a different animation for each activity of Claude Code.

- **25 animations.** 19 are Clawd animations by Anthropic and 6 are new drawings in the same style.
- **One animation for each activity.** The app reads the name of the tool that Claude Code uses and selects an animation for it:

  | Activity | Tools | Animations |
  |---|---|---|
  | Editing files | Edit, Write, MultiEdit, NotebookEdit, apply_patch (Codex) | Laptop |
  | Running commands | Bash | Desktop |
  | Reading files | Read | Peeking, LookingAround |
  | Searching | Grep, Glob | CrabWalking, Walking |
  | Web | WebFetch, WebSearch | Running, Lap |
  | Subagents | Task, spawn_agent (Codex) | Spinning, Hula |
  | Planning | TodoWrite, plan mode, update_plan (Codex) | Stretching |
  | Other tools | All other tools, MCP tools included | Swaying, Excited |
  | Thinking | No tool in use | Turning, Meditating, Swaying |
  | Thinking for a long time | More than 30 seconds | Dizzy, Meditating |
  | Tool running for a long time | More than 45 seconds | Snooze, Melting, Sleeping |
  | Turn complete | | Confetti, DancingHappy, JumpingHappy, Dancing, BreakDancing |
  | Awaiting permission | | Waving, with the yellow dot |
  | Idle for a long time | No activity for 3 minutes | Sleeping, Snooze |

- **Three phases for each animation.** `in` plays one time when an activity starts. `running` plays in a loop while the activity continues. `out` plays one time before the activity changes. Each animation starts and ends on the same standing pose, thus one animation can follow a different one without a jump.
- **A celebration at the end of a turn.** Clawd plays one celebration animation, then stands still.
- **Sleep after a long rest.** After 3 minutes with no activity, Clawd falls asleep and stays on one sleeping pose. The app does not animate while Clawd sleeps. New activity wakes Clawd up.
- **A settings panel.** Select **Animation > Clawd Animations…** in the menu. The activities are on the left. Select an activity, then click the animations that it can play. One animation can play for more than one activity. Point at an animation to see it in the preview.
- **The full height of the menu bar.** A tall animation uses the full height of the menu bar. If it is taller than the menu bar, the app draws it smaller.
- **New defaults.** The default style is Clawd™ and the default color is Orange.
- **Codex support.** The app also shows Codex sessions. Codex hooks have the same events and fields as Claude Code hooks. If the folder `~/.codex` exists when the app starts, the app adds its hooks to `~/.codex/hooks.json`. Codex runs new hooks only after you trust them: type `/hooks` in Codex one time and trust the status bar hooks. The app cannot do this step for you. A Codex session shows the tag **CDX** in the menu.

The other animation styles (Spark, Unicode, Orbit) do not change.

### Install this fork

Homebrew and the DMG of the original project install the original app, not this fork.

1. Download `ClaudeStatusBar-clawd-<version>-arm64.zip` from the [Releases](https://github.com/UnzorZ/claude-status-bar/releases) of this fork.
2. Quit Claude Status Bar if it is open.
3. Unzip the file and move **Claude Status Bar** to Applications.
4. Open it one time. If macOS blocks the app, run `xattr -dr com.apple.quarantine "/Applications/Claude Status Bar.app"` and open it again.
5. **Only if you use Codex:** start Codex, type `/hooks`, and trust the status bar hooks. Codex does not run new hooks until you trust them, so the app cannot show Codex sessions before this step. The menu of the app shows a reminder until the first Codex session arrives.

The app closes after some seconds when no Claude Code or Codex session is open. This is correct. It opens again when a session starts.

The release is for Apple Silicon only. It is not signed with a Developer ID and it is not notarized by Apple.

### Build this fork

```bash
NATIVE_ONLY=1 ./build.sh    # builds build/Claude Status Bar.app for the architecture of this Mac
./tests/director.sh         # tests the animation state machine
node --test tests/*.test.js # tests the hook installer and the Codex hooks
```

Then quit Claude Status Bar, move `build/Claude Status Bar.app` to `/Applications` and open it.

### Anthropic artwork in this repository

> [!IMPORTANT]
> The folder `assets/clawd/frames` contains Clawd animations that are the property of **Anthropic**. They come from the Claude desktop app. They are not covered by the MIT license of this repository, and this repository does not give you rights to them. The animations `sleep`, `dance`, `peek`, `spin`, `melt` and `lap` are new drawings for this fork, but they show the same Anthropic character. If Anthropic wants this artwork removed, open an issue and it will be removed.

## Install

### Homebrew (recommended)

```bash
brew install --cask claude-status-bar && open -a "Claude Status Bar"
```

The one launch at the end matters: it wires up the Claude Code hooks automatically. After that it starts itself whenever Claude Code runs.

**Already using the app from the DMG?** The same command switches you to Homebrew. Your settings and hooks carry over, and the old copy cleans itself up on first launch. Full details, edge cases, and the tested upgrade matrix: **[HOMEBREW.md](HOMEBREW.md)**.

> [!IMPORTANT]
> **Updated (or installed) mid-session?** Sessions already open appear the next time they do something (a prompt or a tool call). Starting a new `claude` session also works.

### DMG

*Signed and notarized by Apple*

1. Download the latest `ClaudeStatusBar.dmg` from [Releases](../../releases).
2. Open it and drag **Claude Status Bar** into Applications.
3. Launch it once. On first launch it wires up the Claude Code hooks for you automatically.
4. Start a new Claude Code session, the icon appears whenever Claude Code is running.

## Updating

The menu tells you when an update is ready. Installed via brew, it shows **Update via brew** with a copy button (paste the command in your terminal); it appears once Homebrew can actually deliver the new version, which can lag a release by up to a day. Installed via DMG, **Update available** opens the releases page, plus a one-click **Switch to Homebrew** option.

Or just run `brew upgrade --cask claude-status-bar` (brew), or download the latest DMG and drag it into Applications (manual). Hooks refresh themselves on the next launch; nothing to run by hand. **Upgrading from 0.3.x via DMG? Launch the app once after dragging**, that's what retires the old-named copy ([details](HOMEBREW.md#faq--troubleshooting)).

## What it shows

- **Thinking / working** — the icon animates, with a live `1m 1s` timer.
- **Running a tool** — a short label (`Editing`, `Reading`, `Running command`, `Using tool`, …).
- **Awaiting permission** — a paused yellow dot, in both the CLI and the Desktop app.
- **Idle / done** — rests on the Claude logo.

Everything is controlled from the menu:

- **Show timer:** toggle the elapsed `1m 1s` clock.
- **Show text:** show the status label next to the icon (`Manifesting…`, `Percolating…`, `Editing`, `Running command`), or turn it off for an icon-only menu bar (on by default).
- **Animation style:**
  - **Spark**, the web/chat "morph" spark
  - **Unicode**, the terminal glyph spinner
  - **Clawd™**, a pixel-art Clawd crab that scuttles while Claude works
  - **Orbit**, three dots that orbit, merge and breathe
- **Icon color:** **Orange** or **System** (adaptive black/white). All four styles follow this setting: in System mode Clawd™ renders as a shaded monochrome silhouette that matches the menu bar.
- **Version and update:** the menu shows your current version and tells you when an update is ready (see [Updating](#updating)).

### Where it works

| Surface | Tracked? |
|---|---|
| Claude Code CLI (terminal) | ✅ |
| Claude Code Desktop — **Code** tab | ✅ |
| Cursor (Claude Code extension) | ✅ |
| Claude Desktop — **Chat/Cowork** tab | ❌ |

**Multi-session support.** When several Claude Code sessions run at once (multiple terminals, or a terminal plus the desktop app), the menu bar surfaces the highest-priority one: a session awaiting your permission is never hidden behind one that's thinking. The dropdown lists every live session. Precise per-tab focus is in progress: **[issue #19 →](https://github.com/m1ckc3s/claude-status-bar/issues/19)**.

## How it works

> [!NOTE]
> You don't open this app; it opens itself when a Claude Code session starts, and quits when none is running. The only manual launch is the very first one after install, to set up the hooks. Opened by hand with no session active, it quits again after a few seconds. That's normal.

The app is stateless. Claude Code fires hooks as it works; the app polls those updates and aggregates them across every live session into a single icon, a permission dot if one needs you, animating if any session is working, resting when all are idle. It launches itself when Claude Code opens and quits when nothing's running, so there's nothing to manage.

The installer merges its hooks into `~/.claude/settings.json` (backing it up first), and the app's only network activity is a once-a-day update check against GitHub's and Homebrew's public APIs ([details](PRIVACY.md)).

## Requirements

- macOS 12+, [Claude Code](https://claude.com/claude-code) (CLI or the Desktop app), Node.js

## Troubleshooting

See [Troubleshooting](TROUBLESHOOTING.md)

## Uninstall

```bash
node "/Applications/Claude Status Bar.app/Contents/Resources/uninstall.js"   # removes only our hooks
brew uninstall --zap claude-status-bar                                       # removes the app + every file it created
```

Installed manually instead of via brew? Skip the second line and drag the app to the Trash.

## Acknowledgements

I built this for myself, then open-sourced it because other people might find it handy too, and I'm genuinely thrilled that so many of you do. An extra thank-you to everyone who went the extra mile and contributed code, fixes, and ideas.

**[See the contributors →](ACKNOWLEDGEMENTS.md)**

## Trademark / Not Affiliated

This is an unofficial, open-source side project. **It is not affiliated with, endorsed by, or sponsored by Anthropic.** "Claude" and the Claude spark logo are trademarks of Anthropic, used here nominatively. The Clawd character and its animations are also the property of Anthropic (see [Anthropic artwork in this repository](#anthropic-artwork-in-this-repository)). This project is MIT licensed, but that covers the source code only and conveys no rights to Anthropic's trademarks or brand.

If I'm violating or impeding your trademark, Contact me on X ([@mickces](https://x.com/mickces))
This is a free side project; I'm not monetizing it.

## License

MIT 
