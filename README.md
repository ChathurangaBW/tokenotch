# Tokenotch

Claude usage in your Mac menu bar.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/screenshot.png">
  <img src="docs/demo.gif" width="440" alt="Tokenotch in the menu bar, opening a dropdown with weekly, monthly and session usage">
</picture>

Two small bars in the menu bar show your weekly and monthly Claude usage. Click them for a compact dropdown with your plan, reset times, current session and a per-product split.

Unofficial project, not affiliated with or endorsed by Anthropic.

## Requirements

- macOS 14 or later
- [Claude Code](https://code.claude.com), installed and signed in with a Claude subscription
- Optional: the Claude desktop app. The spark icon is read from it and is not included here.

## Install

**Download:** get `Tokenotch.zip` from [Releases](https://github.com/ChathurangaBW/tokenotch/releases), unzip it and move the app to Applications. It is not notarized by Apple, so macOS blocks the first launch. To allow it, open System Settings > Privacy & Security and choose **Open Anyway**.

**Or build it yourself** (needs the Xcode Command Line Tools, `xcode-select --install`):

```sh
git clone https://github.com/ChathurangaBW/tokenotch.git
cd tokenotch
./build.sh
open ~/Applications/Tokenotch.app
```

The app registers itself to open at login. Turn that off from the gear menu.

## How it works

- About once a minute it runs `claude -p "/usage"`, which makes no model call and uses no tokens.
- It then reads the usage and account details Claude Code stores in `~/.claude.json`. This file and its format are internal to Claude Code and may change without notice.
- It does not read your login token, and has no analytics or network code of its own.

## Reading the bars

- **Weekly** and **Session** are Claude's own numbers.
- **Monthly** is an estimate. Claude has no monthly limit, so the app adds up the weekly usage it sees and compares it with the weekly allowances in a calendar month. It only counts from when you first run it.
- The white mark is how much of the period has passed. A bar that ends before the mark is on pace.
- Bars turn orange, then red, as you approach a limit.

## Development

`./test.sh` runs the tests. `./build.sh --zip` packages a release.

## License

[MIT](LICENSE). Claude is a trademark of Anthropic.
