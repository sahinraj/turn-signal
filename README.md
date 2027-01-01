<p align="center"><img src="Assets/icon.png" width="144" alt="Three amber chevrons on a dark tile"></p>

<h1 align="center">Turn Signal</h1>

<p align="center">Your phone tells you when a coding agent on your Mac needs you.</p>

<p align="center"><a href="https://github.com/sahinraj/turn-signal/actions/workflows/build.yml"><img src="https://github.com/sahinraj/turn-signal/actions/workflows/build.yml/badge.svg" alt="Mac build check"></a></p>

You start an agent, then you leave your desk. It stops to ask for permission a minute later and waits there for an hour. Turn Signal sits in the menu bar, watches all your agents in one place, and sends a message to Microsoft Teams when one needs you or finishes. Teams is already on your phone, so there's nothing new to install there.

> **Early version.** The core is tested, including against the real Claude Code, Codex and Copilot command line tools. Every window of the Mac app is opened, photographed and read back in an automated check on macOS 26, but nobody has used it day to day yet. Antigravity support follows its documentation and hasn't been run. See [what's tested](#whats-tested).

## What it does

- **One place for every agent.** The menu bar shows who is waiting, for how long, and why. Click one to bring its window forward.
- **Alerts on your phone.** Right away when you're away or the Mac is locked. When you're at the Mac it waits 20 seconds first, and says nothing if you've answered.
- **Follow me.** Lock the Mac while two agents wait, and one message tells you so.
- **Not too many.** Alerts that come together are grouped, short tasks can be skipped, and quiet hours hold everything until they end.
- **Nothing gets lost.** With no network, or with the app closed, alerts wait. Old ones that no longer matter are dropped.
- **It looks after itself.** Health shows what's broken in plain words, with a button to fix it.

## What it can hear

| Tool | Finished | Question | Permission | Error |
| --- | --- | --- | --- | --- |
| Claude Code | ✓ | ✓ | ✓ | ✓ |
| Codex | ✓ | ✓ | ✓ | |
| GitHub Copilot CLI | ✓ | ✓ | ✓ | partly |
| Copilot in VS Code | ✓ | partly | partly | partly |
| Antigravity | ✓ | ✓ | | ✓ |

Copilot for Xcode has no hooks yet, so it can't be connected. [More tools](docs/ADDING-A-TOOL.md) can be added, one file each.

## Privacy

A message says "Codex needs you" and nothing more, unless you choose to add the reason or the folder's name. Prompts, answers, code, commands and full paths are never sent and never saved. There is no server, no account and no tracking. The Teams address is kept in your keychain.

## Install

You need macOS 14 or later and Xcode 16 or later.

```bash
git clone https://github.com/sahinraj/turn-signal.git
cd turn-signal
Scripts/build.sh
cp -R "build/Turn Signal.app" /Applications/
open "/Applications/Turn Signal.app"
```

The setup guide does the rest: it finds your tools, shows the exact lines it adds to each, and helps you connect Teams. Every file is backed up before it's changed, and your own hooks stay as they are.

Is the Mac managed by a company? Read [what to ask IT](docs/INSTALL.md#on-a-mac-your-company-manages) first.

## How it works

```
Claude Code ┐
Codex       ├─ hook ─▶ helper ─▶ a small file ─▶ menu bar app ─▶ Teams ─▶ your phone
Copilot     │
Antigravity ┘
```

Each tool calls a small helper through its own hooks. The helper writes one file and leaves within milliseconds. It never touches the network, never changes what the agent does, and gives up after one second whatever happens. The app decides what's worth a message.

- `Sources/TurnSignalCore`: the rules, the adapters and the sending. No AppKit, so it builds and runs its tests on Linux too.
- `Sources/turnsignal-hook`: the helper.
- `Sources/TurnSignalApp`: the menu bar app.

## What's tested

| What | How |
| --- | --- |
| Rules, hooks, sending, health | Automated tests, with a stand-in for Teams |
| Claude Code, Codex, Copilot CLI | Run for real against a made-up model |
| Antigravity | Written from its documentation, not run |
| Copilot in VS Code | Written from its documentation, not run |
| The app's build and screens | Built on macOS 26 for every change. The panel, every page and the setup guide are opened with made-up sessions, in light and dark, and photographed on the screen. A picture that's blank, misses words or is hard to read fails the check |
| The installed app, day to day | Not yet |
| A real Teams chat and a phone | Not yet |

## Known limits

- Press Escape at a prompt in Claude Code or Copilot and they don't report it. The session keeps showing as waiting until you type again or press **Done**.
- Codex asks you to trust new hooks once, with `/hooks`.
- Clicking a session brings its app forward, not the exact tab.
- You can't answer from your phone yet. [Here's what that would take](docs/REPLIES.md).

## Contributing

Run `swift test` and `Scripts/check.sh` before you open a pull request. Never put a real webhook address in an issue or a test. The [spec](docs/SPEC.md) and the [design notes](docs/DESIGN.md) say why things are the way they are.

## License

MIT. See [LICENSE](LICENSE).
