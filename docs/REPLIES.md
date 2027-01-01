# Answering an agent from Teams

Not built yet. This page says what was tried, what works, and what's left to decide.

## The idea

Codex finishes. Your phone says "Codex finished". You answer "now run the tests" in the same chat, and that Codex session carries on with it.

It has two halves: getting your answer back to the Mac, and handing it to the right session.

## Handing it to the session: works

A hook that runs when an agent stops can give it something more to do. The hook waits for an answer and returns it:

```json
{"decision": "block", "reason": "now run the tests"}
```

Tried with the real command line tools and a made-up answer that came four seconds later:

| Tool | Hook | The agent got the answer |
| --- | --- | --- |
| Claude Code 2.1.358 | `Stop` | Yes |
| Codex 0.180.0 | `Stop` | Yes |
| GitHub Copilot CLI 1.0.129 | `agentStop` | Yes |
| Antigravity | `Stop` | Not tried |

The catch is that the agent has to be held open while the hook waits. Everything else in this app is built so a hook never holds anything up, so this has to be off by default, with a limit on how long it waits, and it only makes sense while you're away.

Claude Code can also pick a finished session up again with `claude --resume <id> -p "…"`, without holding anything open.

## Getting the answer to the Mac: not tried

The Teams webhook only goes one way. Reading a chat needs one of these:

1. **A second workflow in Teams.** It starts on a new message in that chat and writes the text to a file in OneDrive, which the Mac already syncs. No server and nothing new to install, but it depends on the account being allowed to make such a workflow and on OneDrive being on the Mac.
2. **Microsoft Graph.** The app reads the chat itself. It needs an app registration, and on a work account an administrator has to agree to it.
3. **A Teams bot.** The smoothest to use, but it needs a server, and this app has none on purpose.

The first fits best.

## Which session

Each alert would carry a short code, and the answer goes to the session with that code. With one agent waiting, no code is needed.

## Safety

- An answer runs things on your Mac, so only messages from your own account in a chat with nobody else in it may count.
- Answers go to agents as your words, and the agent's own permission prompts still apply. A reply can't approve one.
- On a work account this needs the company's agreement, since chat messages would start work on a computer.
