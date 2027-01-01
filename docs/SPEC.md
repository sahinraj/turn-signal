# Product spec

## The problem

You start a coding agent, then you leave your desk. The agent finishes, or stops to ask for permission, and nobody tells you. Each tool has its own sound or banner, and all of them stay on the Mac. An agent that asked one question at 2:05 is still waiting at 3:30.

Turn Signal gives every agent on your Mac one place to ask for you, and carries that to your phone through a chat app you already have there.

## What it is

A menu bar app, and a small helper that the agents call through their own hooks.

- It shows which agents are waiting, running and finished.
- It sends a short alert to Microsoft Teams when one needs you or finishes.
- It keeps the alert private: by default the message says which tool, and nothing else.

## What it is not

- It does not read prompts, code or answers, and it does not control agents.
- It has no server, no account and no analytics.
- It does not get round a company's policy. If hooks, webhooks or the app are blocked on a managed Mac, it says so and names who can allow it.

## Who it's for

Anyone on macOS 14 or later who runs one or more coding agents and isn't always in front of the Mac.

## Words used in the app

| Word | Meaning |
| --- | --- |
| Needs you | An agent is waiting: a question or a permission prompt |
| Finished | An agent ended its turn |
| Failed | A turn ended on an error, such as a usage limit |
| Running | An agent is working |
| Session | One conversation in one tool |
| Destination | Where alerts go, Teams first |

## What each tool can report

| Tool | Finished | Question | Permission prompt | Failed | Notes |
| --- | --- | --- | --- | --- | --- |
| Claude Code | Yes | Yes | Yes | Yes | A permission alert comes about 6 seconds after the prompt |
| Codex | Yes | Yes | Yes | No | New hooks have to be trusted once with `/hooks` |
| Antigravity | Yes | Yes | No | Yes | There is no hook for a permission prompt |
| GitHub Copilot CLI | Yes | Yes | Yes | Partly | Only an error that ends the session can be told apart |
| Copilot in VS Code | Yes | Partly | Partly | Partly | Reads the Copilot CLI hooks folder, in preview |
| Copilot for Xcode | No | No | No | No | No hooks as of 0.51.0 |

The app shows this table in each tool's settings, so nobody counts on an alert that can't come.

## Scenarios

### Away from the desk

1. **Agent asks a question, you're at lunch.** The Mac is locked. Teams gets "Codex needs you" straight away.
2. **Agent asks, you're at the Mac.** It waits 20 seconds first. If you answer in that time, nothing is sent.
3. **You lock the Mac while two agents are already waiting.** One message says so: "2 agents need you: Codex, Claude Code". This is "Follow me".
4. **You forgot.** If an agent still waits after 10 minutes, one reminder goes out. Up to three, then it stops.
5. **Five agents finish at nearly the same time.** The first goes out at once. What follows within 15 seconds is one more message, not four.

### At the desk

6. **You want a sound, not a message.** One sound for "needs you" and one for "finished", the same for every tool.
7. **Which window was it?** Click the session and its terminal, editor or app comes forward. It's the app, not the exact tab.
8. **You're in a meeting.** Pause for an hour, until tomorrow, or until you turn it back on. Waiting agents still show in the menu bar.

### When things go wrong

9. **No network, or Teams is down.** The alert waits on disk and goes when the network is back. An alert about an agent that has since been answered is dropped, and one that waited over two hours isn't sent at all.
10. **Teams says slow down.** The app waits as long as Teams asks, and groups what piles up into one message.
11. **The webhook address stopped working.** Sending stops, the icon shows a problem, and Health says the address was refused and how to make a new one. It doesn't keep retrying a dead address.
12. **The app isn't running.** The helper still records the alert in a few milliseconds and asks macOS to open the app in the background. If you quit it on purpose, alerts wait until you open it.
13. **The Mac sleeps.** Nothing runs while it sleeps. On wake the app checks what's still waiting before it sends.
14. **The same event arrives twice.** Two hooks can report the same stop. It's one alert.
15. **The agent's own subagents finish.** That isn't "finished" for you, so it's ignored.
16. **A tool update rewrites or drops its hooks.** Health notices that the hook is gone and offers Repair.
17. **You edited the hook file yourself.** Your edits stay. The app only ever touches entries that call its own helper.
18. **The hook file has a syntax error.** The app won't write to it. It says which file and which line.
19. **You press Escape at a prompt.** Claude Code and Copilot don't report that, so the session keeps showing as waiting until your next prompt. "Done" in the panel clears it.
20. **The agent was killed.** Its session leaves "waiting" after the process is gone or the tool reports the session ended.
21. **Your company manages the Mac.** If policy allows only managed hooks, or the Workflows app is off, the app says so and stops there.

## Settings

**General**: open at login, open in the background when an agent needs you, count in the menu bar, check for updates (off by default).

**Tools**: per tool, connect or disconnect, and switches for needs you, finished and failed. Each screen shows what the tool can't report.

**Alerts**
- When to send: always, or only when I'm away. Away means the screen is locked, asleep, or untouched for a set number of minutes (5 by default).
- Wait before sending when I'm at the Mac: off, 10, 20, 30 or 60 seconds.
- Follow me: when I lock the Mac, tell me who's already waiting.
- Remind me: off, or every 5, 10 or 30 minutes, up to three times.
- Group: what follows a message within 15 seconds becomes one more message.
- Ignore short tasks: don't say "finished" for a turn under a set time (off, 30 seconds, 1, 2 or 5 minutes).
- Quiet hours: a start, an end and days. What was held arrives as one summary when they end, if it still matters.

**Privacy**: how much a message says.
1. Tool only: "Codex needs you". This is the default.
2. Tool and reason: "Codex needs you: permission".
3. Tool, reason and folder name: "Codex needs you: permission, in checkout-web".

Prompts, code, answers, commands and full paths are never sent at any level. There's no setting for it, because the helper never stores them.

**Sounds**: one for needs you, one for finished, and the volume.

**Teams**: the address (kept in the Keychain), Send test, and what to check on the phone.

## First run

1. Find the tools on this Mac.
2. Connect each one. The app shows the exact lines it adds and where the backup goes.
3. Add the Teams address, with the steps to make one.
4. Send a test, then ask whether the phone rang. If it didn't, show the two Teams settings that cause it.

It can be left half done and picked up later.

## Health

One line per check, each with a plain result and a fix where there is one.

- Helper installed, right version, can run
- Each tool: hook present, unchanged, allowed by policy, last heard from
- Codex: hooks trusted, as far as can be told from the last event
- Queue: how many messages wait to go out
- Destination: last send, last error
- Login item and background open

"Copy report" makes a text report with no address, path, folder or session id in it.

## Reliability rules

- The helper always exits 0, prints only what the tool needs, and never waits on the network.
- The helper gives up after one second whatever happens.
- Events are written to disk first, as one file each, then handled by the app.
- A queued message keeps its state across a crash or a restart.
- A message is taken off the queue once Teams accepts it. If the app crashes in that moment, the message may arrive twice, which beats not at all.
- A hook that runs as a tool is about to quit is waited for, since it would be cut off otherwise. That takes a few milliseconds and never more than a second.

## Security

- The webhook address is in the login Keychain, never in a file, a log, a crash report or a command's arguments.
- Event files hold: tool, kind, time, the tool's session id, folder name, and the app to bring forward. They're readable only by you, and are deleted after they're handled.
- Redirects to another host are refused, and only https addresses on known Microsoft hosts are accepted for Teams.
- No tracking and no network calls but the destination and the update check.
- Uninstall removes only what the app added and leaves your files as they'd be without it.

## Scope

**1.0**: everything above.

**Next tools**: Gemini CLI, Cursor, OpenCode, and the agents built into Xcode. Each is one adapter file.

**Next destinations**: Slack, ntfy, and a plain webhook. Each is one file.

**Being looked at**: answering an agent from Teams. What works and what it would take is in [REPLIES.md](REPLIES.md).

**Not planned**: approving a permission prompt from the phone. A short message can't show enough to judge a command by.
