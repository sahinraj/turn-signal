<p align="center"><a href="https://sahinraj.github.io/turn-signal/"><img src="site/assets/social-preview.png" alt="Turn Signal: know when a coding agent needs you. The menu bar panel shows one agent waiting, and a phone shows the message."></a></p>

<h1 align="center">Turn Signal</h1>

<p align="center">Your phone tells you when a coding agent on your Mac needs you.</p>

<p align="center">
  <a href="https://github.com/sahinraj/turn-signal/actions/workflows/build.yml"><img src="https://github.com/sahinraj/turn-signal/actions/workflows/build.yml/badge.svg" alt="Mac build check"></a>
  <a href="docs/INSTALL.md"><img src="https://img.shields.io/badge/macOS-14%2B-241505" alt="macOS 14 or later"></a>
  <a href="Package.swift"><img src="https://img.shields.io/badge/Swift-6-f58a00" alt="Swift 6"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-ffa21f" alt="MIT license"></a>
</p>

<p align="center"><a href="https://sahinraj.github.io/turn-signal/">Website</a> · <a href="#install">Install</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="https://github.com/sahinraj/turn-signal/issues/new/choose">Report a problem</a></p>

You start an agent, then you leave your desk. It stops to ask for permission a minute later and waits there for an hour. Turn Signal sits in the menu bar, watches all your agents in one place, and sends a message to Microsoft Teams when one needs you or finishes. Teams is already on your phone, so there's nothing new to install there.

> **Early version.** The core is tested, including against the real Claude Code, Codex and Copilot command line tools. Every window of the Mac app is opened, photographed and read back in an automated check on macOS 26, but nobody has used it day to day yet. Antigravity support follows its documentation and hasn't been run. See [what's tested](#whats-tested).

## What it does

- **One place for every agent.** The menu bar shows who is waiting, for how long, and why. Click one to bring its window forward.
- **Alerts on your phone.** Right away when you're away or the Mac is locked. When you're at the Mac it waits 20 seconds first, and says nothing if you've answered.
- **Follow me.** Lock the Mac while two agents wait, and one message tells you so.
- **Not too many.** Alerts that come together are grouped, short tasks can be skipped, and quiet hours hold everything until they end.
- **Nothing gets lost.** With no network, or with the app closed, alerts wait. Old ones that no longer matter are dropped.
- **It looks after itself.** Health shows what's broken in plain words, with a button to fix it.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="site/assets/panel-dark.png"><img src="site/assets/panel-light.png" width="396" alt="The menu bar panel. Two agents need you: Claude Code for a permission and Codex with a question. Three more sessions are listed below."></picture><br><sub>The real app on macOS 26, with made-up sessions</sub></p>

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

Bug reports, ideas and new tools are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says how to run the checks, and the [spec](docs/SPEC.md) and [design notes](docs/DESIGN.md) say why things are the way they are. Found a security problem? [Report it privately](SECURITY.md).

## License

MIT, by [Sahin Raj](https://github.com/sahinraj). See [LICENSE](LICENSE).

Turn Signal is an independent project. It isn't affiliated with or endorsed by Anthropic, OpenAI, Google, GitHub or Microsoft.
