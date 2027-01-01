# Installing

Turn Signal needs macOS 14 or later.

## Build it yourself

This works without an Apple developer account. You need Xcode 16 or later. Xcode 26 gives you the Liquid Glass look.

```bash
git clone https://github.com/sahinraj/turn-signal.git
cd turn-signal
Scripts/build.sh
cp -R "build/Turn Signal.app" /Applications/
open "/Applications/Turn Signal.app"
```

A build made this way is signed for the Mac it was built on. After you build a new version, macOS may ask once whether Turn Signal can use its own keychain item, because the signature changed.

To work on it in Xcode, open the folder. Xcode reads `Package.swift`.

## Share a build with other Macs

macOS blocks a downloaded app unless its developer signed it and Apple checked it. That takes a paid Apple Developer membership and a Developer ID certificate:

```bash
xcrun notarytool store-credentials turn-signal
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=turn-signal UNIVERSAL=1 Scripts/build.sh
```

## On a Mac your company manages

Ask your IT team before you install it, and show them this page. They may need to allow:

1. **The app.** Either building it on that Mac, or a signed and notarized copy that they approve or hand out with their management tool. Bundle id: `io.github.sahinraj.turnsignal`.
2. **The hooks.** It adds a command to the settings of each coding tool you connect. Some companies allow only their own hooks. Turn Signal notices and says so.
3. **The Teams workflow.** Alerts arrive through a webhook made in the Workflows app, which a company can switch off.
4. **What a message says.** By default only which tool needs you. Never prompts, code, commands or paths.

If one of these is blocked, it stays blocked until they allow it. Turn Signal has no way round it, on purpose, and you don't need to turn off any of the Mac's protections to use it.

What it touches:

| Where | What |
| --- | --- |
| `~/.turnsignal` | The helper, settings, history and events. Readable only by you |
| `~/.claude/settings.json` | Hooks for Claude Code, if you connect it |
| `~/.codex/hooks.json` | Hooks for Codex, if you connect it |
| `~/.gemini/config/hooks.json` | Hooks for Antigravity, if you connect it |
| `~/.copilot/hooks/` | Hooks for Copilot, if you connect it |
| Login keychain | The Teams address |
| Network | The Teams address, and GitHub if you turn on the update check |

## Connect Teams

1. In Teams, open a chat only you are in, or a private channel.
2. Open its **More options** menu and choose **Workflows**.
3. Pick the template that sends webhook alerts to a chat, sign in, and choose the chat.
4. Add the workflow and copy the address it shows.
5. Paste it into Turn Signal and press **Send a test**.

Anyone with the address can post to that chat, so treat it like a password.

If the message arrives but the phone stays silent, open Teams on the phone and look at Notifications, then Block notifications. Turn off the one for when you're active on other devices. Then check that the chat isn't muted and that quiet hours are off.

## Remove it

Settings, General, **Remove**. It takes its hooks out of each tool, deletes its folder and the keychain item, and shows the app in Finder so you can move it to the Trash. Your own hooks stay as they were.
