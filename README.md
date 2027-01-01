<div align="center">

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/icon.png">
  <img src="docs/logo.png" width="112" alt="Tokenotch icon with its two bars filling up">
</picture>

# Tokenotch

**Your Claude usage in the Mac menu bar**

[Download](https://github.com/ChathurangaBW/tokenotch/releases/latest) · [Install](#install) · [Themes](#themes) · [Limit alerts](#limit-alerts) · [Live sync](#live-sync) · [Accounts](#accounts) · [How it works](#how-it-works)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/sessions-panel.png">
  <img src="docs/demo.gif" width="680" alt="Tokenotch opening its dropdown, then the list of Claude Code sessions beside it, then changing through its New Year, Valentine, Easter, Halloween and Christmas themes">
</picture>

</div>

Two small bars in the menu bar show your current session and weekly Claude usage, the same two limits Claude shows. Click them for the rest:

- **Know when you'll run out.** Reset times, your pace, and an estimate such as "At this pace, limit reached in 40m".
- **Get told in time.** A Mac notification at 75% and 90%.
- **See what Claude is doing.** A live graph for Claude Code and the Claude app.
- **See every session.** Rest the pointer on the sessions line for a list of your open Claude Code sessions: which are working, for how long, and how full their context is.
- **Use several accounts.** Switch between them from the dropdown.
- **Enjoy the seasons.** Clawd becomes a different animated character through the year.
- **Keep it light.** About 15 MB of memory in the menu bar, a native app, and no analytics.

Made by [ChathurangaBW](https://github.com/ChathurangaBW). Not affiliated with or endorsed by Anthropic. Screenshots use made-up accounts and activity.

<div align="center">
<table>
  <tr>
    <td align="center"><img src="docs/screenshot.png" width="380" alt="Dropdown with weekly, monthly and session bars"><br><b>Usage at a glance</b><br>White marks show how much time has passed</td>
    <td align="center"><img src="docs/high-usage.png" width="380" alt="Weekly bar in red at 92 percent, session bar in orange at 78 percent, with the limit expected in 40 minutes"><br><b>Close to a limit</b><br>Bars turn orange, then red, with the time you have left</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/accounts.png" width="380" alt="Account menu listing two accounts with Add Account and Remove Account"><br><b>Several accounts</b><br>Click your name to switch, add or remove</td>
    <td align="center"><img src="docs/activity-light.png" width="380" alt="The dropdown over a light desktop"><br><b>At home on any desktop</b><br>Clear glass over light and dark wallpapers</td>
  </tr>
  <tr>
    <td align="center" colspan="2"><img src="docs/sessions-panel.png" width="680" alt="The sessions panel beside the dropdown, listing three sessions with their state, model, context, folder and processor use"><br><b>Every session at a glance</b><br>Rest the pointer on the sessions line to open the list</td>
  </tr>
</table>
</div>

## Requirements

- macOS 14 or later, on Apple silicon or Intel
- [Claude Code](https://code.claude.com), and a Claude subscription. You can sign in from Tokenotch.
- Optional: the Claude desktop app, which the dropdown can open.

## Install

**Homebrew:**

```sh
brew tap chathurangabw/tokenotch https://github.com/ChathurangaBW/tokenotch
brew install --cask chathurangabw/tokenotch/tokenotch
```

From version 1.6.0, Tokenotch updates itself. See [Updates](#updates).

**Or download:** get `Tokenotch.zip` from [Releases](https://github.com/ChathurangaBW/tokenotch/releases), unzip it and move the app to Applications.

Either way, the app is not notarized by Apple, so macOS blocks the first launch. To allow it, open System Settings > Privacy & Security and choose **Open Anyway**.

**Or build it yourself** (needs the Xcode Command Line Tools, `xcode-select --install`):

```sh
git clone https://github.com/ChathurangaBW/tokenotch.git
cd tokenotch
./build.sh
open ~/Applications/Tokenotch.app
```

### Good to know

- The app registers itself to open at login. Turn that off from the gear menu.
- Only one copy runs at a time. If you open a newer version while an older one is running, the older one quits and the new one takes over. Opening an older or identical copy does nothing.
- To uninstall, turn off **Live sync** and **Open at login**, remove any added accounts, quit, then delete the app.

## Reading the bars

- **Weekly** and **Session** are Claude's own numbers.
- **Monthly** is an estimate. Claude has no monthly limit, so the app adds up the weekly usage it sees and compares it with the weekly allowances in a calendar month. It only counts from when you first run it.
- The white mark is how much of the period has passed. A bar that ends before the mark is on pace.
- **At this pace**, under the session bar, estimates when you will reach the limit from your use over the last 45 minutes, or says that it lasts until the reset.
- Bars turn orange, then red, as you approach a limit.

## Limit alerts

You get a Mac notification when the session or weekly limit reaches 75% and again at 90%, once each until that limit resets, and for every account. It says when the limit resets and, for the session, how long it will last at your pace.

<div align="center">
<img src="docs/alert.png" width="340" alt="Clawd in the menu bar with a red exclamation mark, next to an orange and a red usage bar">
</div>

- Clawd in the menu bar also gets a "!" badge until you open the dropdown.
- macOS asks for permission the first time. In a Focus, it keeps notifications silent: add Tokenotch to the allowed apps under System Settings > Focus to see them there too. The badge always shows.
- To turn both off, use **Limit alerts** in the gear menu.

## Themes

Tokenotch follows the calendar by itself. Every season has its own character, bars and scenery. Clawd throws a New Year party under fireworks, shoots hearts as Cupid, hops with a chick in his Easter basket, rides a broom on Halloween and carries presents at Christmas. He wears the same costume in the menu bar.

<div align="center">
<table>
  <tr>
    <td align="center" colspan="2"><img src="docs/themes.png" width="640" alt="The New Year, Valentine, Easter and Halloween themes, each with its own animated character, usage bars and scenery"></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/christmas.png" width="320" alt="The Christmas theme with falling snow, candy-cane bars and Clawd as Santa with a sack of presents"></td>
    <td>

| Theme | When |
|---|---|
| New Year | 30 December to 2 January |
| Valentine | 10 to 14 February |
| Easter | the week up to Easter Monday |
| Halloween | 24 to 31 October |
| Christmas | 1 to 26 December |
| Standard | all other days |

</td>
  </tr>
</table>
</div>

Prefer one look all year? Choose it under **Theme** in the gear menu. With Reduce Motion on in macOS, Clawd and everything that falls stay still.

## Activity

The top of the dropdown has a live graph of what is happening right now. Claude Code is drawn above the centre line in cyan and the Claude app below it in violet, so you can see at a glance which one is busy. The line starts as soon as you open the dropdown, and grows to the last minute. The legend says `idle` when one is quiet and `off` when it isn't running.

- The percentages are processor use, not your usage limit. It measures the CPU time of the `claude` command and of the Claude app and its helpers, the same numbers Activity Monitor shows. It reads no conversations or network traffic, and needs no permissions.
- It only samples, once a second, while the dropdown is open. The rest of the time it only looks for Claude Code sessions, once a minute, which takes well under a millisecond.
- Don't need it? Turn off **CPU graph** in the gear menu. The graph goes away, in the menu bar too, and Tokenotch stops measuring processor use. The line with your sessions stays.

### Sessions

Under the graph, a line tells you how many Claude Code sessions are open and how many of them are working on something right now. On the right, `Today` is how many different sessions Tokenotch has seen since midnight and `peak` is the most it saw at once. Today's numbers are kept in Tokenotch's own settings and start again each day.

<div align="center">
<img src="docs/sessions.png" width="380" alt="The line under the CPU graph, showing how many sessions are open and working, today's total and the peak">
</div>

Rest the pointer on that line and a panel opens beside the dropdown, listing each open session. It stays open while the pointer is on the line or the panel.

<div align="center">
<img src="docs/sessions-panel.gif" width="620" alt="The pointer rests on the sessions line, a panel listing three sessions slides open beside the dropdown, and it closes when the pointer leaves">
</div>

- Click the line to keep the panel open. A pin shows that it is, and another click closes it.
- Click a session to show its folder in Finder.
- Each row shows the session's name, whether it is working or idle and for how long, its folder and its processor use.
- With [Live sync](#live-sync) on, a row also shows the model and a bar for how full the context is, from the session's next reply. The bar turns orange at 70%. While a row has that bar, its processor use only appears at 10% or more.
- Usage limits belong to your account, so they aren't split by session.

Rest the pointer on anything in the dropdown or the sessions panel to see what it is: a limit shows what is left, when it resets and whether you are ahead of the clock, and a session shows its full folder, when it opened and how much context is left.

Where the numbers come from:

- The numbers come from Claude Code itself: it keeps a small file for each open session in `~/.claude/sessions`, which says whether that session is busy or idle. The searches and helpers Claude Code starts are not counted as sessions.
- If a session has no such file, Tokenotch goes by the running `claude` process, and calls it working when it uses at least 3% of a core. With **CPU graph** off, such a session is counted but never shown as working.
- Today's numbers only include sessions that were running when Tokenotch looked, so a session that starts and ends within a minute can be missed. Treat `peak` as a lower bound.
- From those files it reads only the process id, the session's id, name and folder, the start time, and the busy or idle status with when it last changed, never the conversations. All of it stays on your Mac.

### Activity in the menu bar

Turn on **Activity line in menu bar** in the gear menu to draw the last 30 seconds, Claude Code and the Claude app added together, right over the session bar. Tokenotch then samples all the time, which is a very small cost.

<div align="center">
<img src="docs/menubar-activity.png" width="260" alt="Menu bar item with a single activity line over the session bar">
<br><br>
<img src="docs/menubar-contrast.png" width="520" alt="The menu bar line over white, black, orange and red session bars, in dark and light menu bars">
</div>

The line is dark over a light bar and light over a dark one, with a thin opposite edge, so it also shows over the dim track and the warning colours.

## Live sync

Turn on **Live sync with Claude Code** in the gear menu to see new numbers right after each Claude Code reply, with no extra requests to Claude. It is off by default.

- It adds one `statusLine` entry to `~/.claude/settings.json`. Claude Code then passes its [current rate limits](https://code.claude.com/docs/en/statusline) to Tokenotch after each reply.
- If you already have a status line, it keeps running and looks the same. If not, you get a small one, such as `5h 8% · week 15%`.
- Turning it off puts your original setting back. Nothing else in the file changes, not even its layout. A copy of the file from before is kept in `~/Library/Application Support/Tokenotch/settings-backup.json`.
- It updates while you use Claude Code in a terminal, in folders you have trusted. At other times, Tokenotch uses its regular check.

## Accounts

Tokenotch starts with the account Claude Code is signed in to. Click the name in the dropdown to switch accounts, or choose **Add Account** to sign in to another with a Claude subscription or single sign-on (SSO).

<div align="center">
<img src="docs/sign-in.png" width="380" alt="Sign-in screen with Copy Link, Paste Code and Cancel buttons">
</div>

- Sign-in happens on Claude's own page, through the official `claude auth login` command.
- The page uses whichever Claude account your browser is signed in to. To add a different one, choose **Copy Link**, open it in a private window, then use **Paste Code** if the page shows a code.
- Each added account has its own folder in `~/Library/Application Support/Tokenotch/accounts`, separate from your normal Claude Code login. **Remove Account** signs it out and deletes that folder.
- Switching accounts changes what Tokenotch shows. It does not change the account Claude Code uses.
- API (Console) accounts are not supported, because they have no plan limits to show.

## Updates

Tokenotch looks for a new version on GitHub when it starts and twice a day. When there is one, you get a Mac notification, and the dropdown shows an **Update** button.

<img src="docs/update.png" width="380" alt="The dropdown with a new version, a What's New button and an Update button">

- **Update** downloads the new version, checks it, replaces the app and restarts it. It takes a few seconds, and your settings and accounts stay as they are.
- Before anything is replaced, the download must match the checksum GitHub publishes, and must be a complete Tokenotch in the right version that runs on your macOS. If not, your version stays.
- Installed with Homebrew? This works too, and `brew upgrade` then leaves Tokenotch alone.
- To look right away, choose **Check for Updates** in the gear menu. To stop the automatic checks, turn off **Check for updates automatically**.

Versions before 1.6.0 can't do this yet, so update those once with `brew upgrade --cask tokenotch` or the download.

## Options

| Where | What you can do |
|---|---|
| Your name | Switch, add or remove accounts |
| Sync button | Check usage now, at most once a minute |
| Open button | Open the Claude app, or claude.ai if it isn't installed |
| Gear > Menu bar shows | **Session and Weekly** (the limits Claude shows) or **Weekly and Monthly** (an estimate) |
| Gear > CPU graph | Show the [live graph](#activity) and measure processor use for it. On by default |
| Gear > Activity line in menu bar | Draw [recent activity](#activity-in-the-menu-bar) over the session bar. Off by default, and needs the CPU graph |
| Gear > Theme | **Automatic** follows the [calendar](#themes), or keep one theme all year |
| Gear > Limit alerts | [Notifications and the badge](#limit-alerts) at 75% and 90%. On by default |
| Gear > Live sync with Claude Code | [Update after every Claude Code reply](#live-sync). Off by default |
| Gear > Open at login | Start Tokenotch with your Mac |
| Gear > Check for Updates | Look for a [new version](#updates) now |
| Gear > Check for updates automatically | Look by itself, twice a day. On by default |
| Gear > About Tokenotch | See the version and project details |

## How it works

- Every 5 minutes for the account you're looking at (15 for your other accounts), and when you open the dropdown, it runs `claude -p "/usage"`, which makes no model call and uses no tokens. Claude limits how often usage can be checked, so Tokenotch waits longer if a check is refused. With [Live sync](#live-sync), numbers also arrive after each reply.
- It then reads the usage and account details Claude Code stores in `~/.claude.json`, or in the folder of an added account. This file and its format are internal to Claude Code and may change without notice.
- It does not read your password or login token, and has no analytics. Its only connection of its own is to GitHub, to look for a new version. Turn that off with **Check for updates automatically** in the gear menu.

## Development

`./test.sh` runs the tests, using a stand-in for Claude Code so no real account is touched. `./build.sh --zip` packages a release.

Prefer Xcode? Open `Tokenotch.xcodeproj` and run the **Tokenotch** or **Tests** scheme. Quit the installed copy first, because both use the same app ID. The project is made from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen): after adding a file, or for a new version, update it there and run `xcodegen`. `./test.sh` tells you when it doesn't match `build.sh`.

| File | Responsibility |
|---|---|
| `main.swift` | Entry point: the app, or the status line command |
| `AppDelegate.swift` | Menu bar item and dropdown window |
| `Panel.swift`, `Layout.swift` | Dropdown contents and position |
| `Accounts.swift` | Account list, sign-in, sync schedule |
| `Usage.swift` | One account's numbers and the monthly estimate |
| `About.swift` | Version, author and repository details, and the About window |
| `Activity.swift`, `ActivityGraph.swift` | Live activity readings and the graph |
| `Sessions.swift`, `SessionsPanel.swift` | The list of open sessions beside the dropdown, and when it opens and closes |
| `HoverText.swift` | What the hover text says |
| `Menus.swift`, `OpenMenus.swift` | The gear and account menus, which stay still while open |
| `Pace.swift`, `Alerts.swift` | The time-left estimate, when to alert, and the notifications |
| `Season.swift`, `Theme.swift` | When each theme is on, and how it looks |
| `Clawd.swift` | Clawd in the dropdown, and how he moves in each theme |
| `Live.swift` | Live sync samples and the Claude Code settings entry |
| `CLI.swift` | Finds and runs Claude Code |
| `DevTools.swift` | `--open`, `--pin-open`, `--fake-activity`, `--demo-config <file>` and `--snapshot <folder>` for development |

## Contributors

<table>
  <tr>
    <td align="center"><a href="https://github.com/todddube"><img src="https://github.com/todddube.png?size=128" width="64" alt="Todd Dube"><br><b>Todd Dube</b></a><br>Activity graph, session counter,<br>sessions panel, hover text,<br>About window, Xcode project,<br>newest copy takes over,<br>idea for the seasonal themes</td>
    <td align="center"><a href="https://github.com/T0ZSKY"><img src="https://github.com/T0ZSKY.png?size=128" width="64" alt="Tom Limon"><br><b>Tom Limon</b></a><br>Christmas theme</td>
    <td align="center"><a href="https://github.com/AndreaB321"><img src="https://github.com/AndreaB321.png?size=128" width="64" alt="Andrea Boneschi"><br><b>Andrea Boneschi</b></a><br>Option to turn off the CPU graph,<br>npm installs of Claude Code<br>in the graph</td>
  </tr>
</table>

Bug reports and pull requests are welcome.

## License

[MIT](LICENSE). Claude is a trademark of Anthropic.
