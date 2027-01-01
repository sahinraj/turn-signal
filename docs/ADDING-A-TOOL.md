# Adding a tool

A tool can be added if it runs a command when something happens, such as a turn ending or a question being asked.

1. Add a case to `Tool` with its name.
2. Add a file to `Sources/TurnSignalCore/Adapters` with a type that follows `ToolAdapter`:
   - `abilities`: what the tool can report. Be strict. The app shows this to people, and they plan around it.
   - `plan(in:)`: the settings file and the hooks to add.
   - `signal(event:payload:context:)`: turns one hook call into a signal, or nil.
   - `blocks(in:)`: signs that the tool or a company policy has turned hooks off.
3. Add it to `Adapters.all`.
4. Add a payload you captured from the real tool to the tests, with made-up names and paths in it.

Ground rules:

- A hook never changes what the tool does and never makes it wait. Run it in the background where the tool allows it.
- Never keep a prompt, an answer, a command or a full path. `Payload` is there to pick out the few fields you need.
- Try it with the real tool, including pressing Escape, closing the window, and starting the tool again with no network.

## Good next ones

These have hooks or plugins that look usable. None has been tried yet.

| Tool | Where its hooks live |
| --- | --- |
| Gemini CLI | `hooks` in `~/.gemini/settings.json` |
| Cursor | `~/.cursor/hooks.json` |
| OpenCode | A plugin that listens for its events |
| Claude and Codex inside Xcode | The same hooks as the command line tools, in Xcode's own settings folder |

Copilot for Xcode has no hooks as of 0.51.0.

## Adding a destination

Follow `Destination` in `Sources/TurnSignalCore/Delivery`. It takes a line of text and returns one of a few results: delivered, try later, or refused. `Outbox` does the waiting and trying again.
