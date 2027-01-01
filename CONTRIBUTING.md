# Contributing

Bug reports, ideas and pull requests are all welcome.

## Set up

You need macOS 14 or later and Xcode 16 or later. There are no packages to install.

```bash
git clone https://github.com/sahinraj/turn-signal.git
cd turn-signal
swift test
Scripts/build.sh
```

Open the folder in Xcode to work on the app. The rules, the adapters and the sending are in `Sources/TurnSignalCore`, which also builds and runs its tests on Linux.

## Before you open a pull request

1. Run `swift test` and `Scripts/check.sh`.
2. Add a test for anything that decides whether a message goes out.
3. If you changed a screen, look at it in light and dark. The build check draws every screen and keeps the pictures with the run.
4. If you changed what a tool can report, update the tables in `README.md`, `docs/SPEC.md` and `site/index.html` together.

Small pull requests get reviewed sooner. For something big, open an issue first so nobody does work twice.

## Add a tool

Each tool is one adapter file. [docs/ADDING-A-TOOL.md](docs/ADDING-A-TOOL.md) walks through it.

## Rules that don't bend

- A hook never blocks, slows or changes what an agent does.
- Prompts, answers, code, commands and full paths are never sent and never saved.
- A Teams address works like a password. Never put a real one in an issue, a test or a commit.
- Use made-up names in samples, never a real project or company.

## The website

The page at [sahinraj.github.io/turn-signal](https://sahinraj.github.io/turn-signal/) is plain HTML and CSS in `site/`. When a change to that folder reaches `main`, a workflow publishes it.

By taking part, you agree to follow the [code of conduct](CODE_OF_CONDUCT.md).
