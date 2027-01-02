# Setup

Tug reads GitHub through the [GitHub CLI](https://cli.github.com) (`gh`), with the login of `gh`. Tug never sees your password or token.

## What you need

- macOS 14 or later
- `gh`, only if you use the [GitHub](repositories.md#the-github-window) window, or the [widgets with PRs](dashboard.md#waiting-for-my-review) on the dashboard: install it with `brew install gh`, or [another way](https://cli.github.com)
- git 2.32 or later, only for [older versions](data-folder.md#older-versions) of your data. It comes with Xcode and its Command Line Tools: install them with `xcode-select --install`.
- [Claude Code](https://code.claude.com/docs/en/setup), only if you use [actions](actions.md), or the [Claude Sessions](claude-sessions.md#what-you-need) window and its [widget](dashboard.md#claude-sessions)
- `jq`, only for the [steps](claude-sessions.md#steps) of Claude Code sessions on macOS 14. macOS 15 and later have it.
- `firebase`, only if you use the [Firebase](firebase.md#what-you-need) window
- `acli`, only if you use the [Jira](jira.md#what-you-need) window
- Android Studio or Xcode, only if you use the [Emulators](emulators.md#what-you-need) window or the widget [Devices](dashboard.md#devices)
- Docker, only if you want its containers in the [Computer](computer.md#docker) window, or what [Cleanup](cleanup.md) can remove of it
- your permission to read the events of the Calendar app, only if you want them in the [Calendar](calendar.md#let-tug-see-your-events) window and the widget [Next Events](dashboard.md#next-events)
- your permission to control Terminal, only if you want Tug to [show the tab](claude-sessions.md#show-in-terminal) of a Claude Code session

## The first start

Tug asks where to keep your data. Click **Use This Folder** for `~/Documents/Tug`, or choose another folder. See [The data folder](data-folder.md#choose-the-folder).

## When you open the GitHub window

Tug checks `gh` and its login each time you open the GitHub window:

- **If `gh` is missing,** Tug shows **Install the GitHub CLI** and the command to run in Terminal. Tug looks again when you come back to it, or when you click **Check Again**.
- **If `gh` isn't logged in,** Tug shows **Log in to GitHub**. See [Log in](#log-in).
- **If GitHub can't be reached,** Tug shows **Can't read GitHub** and the reason. Click **Try Again**.

Otherwise, the window shows your repositories and their PRs. The [widgets with PRs](dashboard.md#waiting-for-my-review) on the dashboard need `gh` too. The rest of Tug works without it.

An app opened from the Finder doesn't get the `PATH` of your shell. So besides the `PATH`, Tug looks for `gh` in the folders where Homebrew, MacPorts and other installers put it: `/opt/homebrew/bin`, `/usr/local/bin`, `/opt/local/bin`, `~/.local/bin` and `~/bin`.

## Log in

1. Click **Log In with GitHub**. Tug asks GitHub for a code.
2. Click **Copy Code and Open GitHub**. The code goes on the clipboard, and your browser opens the page on GitHub where it goes.
3. Paste the code there and allow the login. The code works for 15 minutes. Only enter it on github.com.

Tug reads GitHub as soon as you are logged in. To stop waiting, click **Cancel**.

You can also log in in Terminal with `gh auth login`, and then come back to Tug.

## Which login Tug uses

Tug uses the account that is active in `gh`, and only that one. To use another account, switch to it in Terminal with `gh auth switch`, then press ⌘R in the GitHub window and on the dashboard.

If `gh` loses its login later, Tug shows the login step again at the next [refresh](refresh.md).
