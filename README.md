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
- [Claude Code](https://code.claude.com), and a Claude subscription. You can sign in from Tokenotch.
- Optional: the Claude desktop app. The spark icon is read from it and is not included here.

## Install

**Homebrew:**

```sh
brew install --cask chathurangabw/tap/tokenotch
```

**Or download:** get `Tokenotch.zip` from [Releases](https://github.com/ChathurangaBW/tokenotch/releases), unzip it and move the app to Applications.

Either way, the app is not notarized by Apple, so macOS blocks the first launch. To allow it, open System Settings > Privacy & Security and choose **Open Anyway**.

**Or build it yourself** (needs the Xcode Command Line Tools, `xcode-select --install`):

```sh
git clone https://github.com/ChathurangaBW/tokenotch.git
cd tokenotch
./build.sh
open ~/Applications/Tokenotch.app
```

The app registers itself to open at login. Turn that off from the gear menu.

## Accounts

Tokenotch starts with the account Claude Code is signed in to. Click the name in the dropdown to switch accounts, or choose **Add Account** to sign in to another with a Claude subscription or single sign-on (SSO).

- Sign-in happens on Claude's own page, through the official `claude auth login` command.
- The page uses whichever Claude account your browser is signed in to. To add a different one, choose **Copy Link**, open it in a private window, then use **Paste Code** if the page shows a code.
- Each added account has its own folder in `~/Library/Application Support/Tokenotch/accounts`, separate from your normal Claude Code login. **Remove Account** signs it out and deletes that folder.
- Switching accounts changes what Tokenotch shows. It does not change the account Claude Code uses.
- API (Console) accounts are not supported, because they have no plan limits to show.

To uninstall, remove any added accounts first, turn off **Open at login**, quit, then delete the app.

## How it works

- Every 5 minutes, and when you open the dropdown, it runs `claude -p "/usage"`, which makes no model call and uses no tokens. Claude limits how often usage can be checked, so Tokenotch waits longer if a check is refused. Changes Claude Code makes itself show up within seconds.
- It then reads the usage and account details Claude Code stores in `~/.claude.json`, or in the folder of an added account. This file and its format are internal to Claude Code and may change without notice.
- It does not read your password or login token, and has no analytics or network code of its own.

## Reading the bars

- **Weekly** and **Session** are Claude's own numbers.
- **Monthly** is an estimate. Claude has no monthly limit, so the app adds up the weekly usage it sees and compares it with the weekly allowances in a calendar month. It only counts from when you first run it.
- The white mark is how much of the period has passed. A bar that ends before the mark is on pace.
- Bars turn orange, then red, as you approach a limit.

## Development

`./test.sh` runs the tests, using a stand-in for Claude Code so no real account is touched. `./build.sh --zip` packages a release.

## License

[MIT](LICENSE). Claude is a trademark of Anthropic.
