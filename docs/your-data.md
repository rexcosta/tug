# Your data

Tug has no server and no account of its own. What it keeps is in a folder on your Mac, and what it sends goes only to GitHub, to the websites of your [news](news.md) sources, to Google when you use the [Firebase](firebase.md) window, and to Atlassian when you use the [Jira](jira.md) window.

## What Tug keeps on your Mac

Your data is in the folder `Data` of the [folder that you chose](data-folder.md), which is `~/Documents/Tug` unless you chose another one:

- `Notes`: your [notes](notes.md) and their attachments. A [large attachment](data-folder.md#large-attachments) can be in `Large Files` next to `Data`. Then a small text file in the note says which one.
- `actions.json`: your [actions](actions.md), and the folders for them
- `calendar.json`: what you hid in the [Calendar](calendar.md#choose-the-calendars) window, with the name and the account of each calendar, and whether reminders show there
- `events.json`: your [events that are only in Tug](calendar.md#events-that-are-only-in-tug)
- `firebase.json`: what you chose in the [Firebase](firebase.md) window, and the projects whose crashes Tug may read
- `github.json`: the account you chose, the accounts you added, your pins, and your pings of the last 2 days
- `jira.json`: for each login of [Jira](jira.md), with its site and email address: when Tug first read it, which comments you read or marked and which work items you opened in the last 30 days, and the last 10 people that you looked up
- `news.json` and `news-read.json`: your [news](news.md) sources, and which of their items you have read
- `reminders.json`: your [reminders](reminders.md), and their history of the last 90 days. One of an event also has the title and the time of the event, and the name and the account of its calendar.

With git on your Mac, Tug keeps [older versions](data-folder.md#older-versions) of these files in `~/Library/Application Support/Tug/History`.

Only one Tug at a time can use this folder. You can read the files with any app, but change them only while Tug is closed: with its next save, Tug replaces a file that you changed. Yours is in the older versions then, or in the Trash if there are none.

Tug keeps these in its preferences:

- which folder has your data
- the project folders and tools that Tug may [clean](cleanup.md)
- the device that you selected last in [Emulators](emulators.md), and that Tug made the folder for your captures
- the order of the list in [Computer](computer.md)
- which sections of the sidebar are open in the GitHub window

With the [steps](claude-sessions.md#steps) of Claude Sessions turned on, a small plugin for Claude Code is in `~/Library/Application Support/Tug/Claude Code`, with [what it notes](claude-sessions.md#what-the-plugin-notes). The notes of a session go when it ends. After you turn the steps off, the plugin goes too, as soon as no session is open.

An [export](notes.md#export-notes) of notes writes a zip file where you choose.

The screenshots and videos that you take in [Emulators](emulators.md#captures) are files in the folder `Tug` in your Documents folder. They stay there until you delete them.

The data of PRs, comments and news stays in memory, and is gone when you quit Tug. So are the crashes from Firebase, the work items and comments from Jira, the events of the Calendar app except for what their reminders keep, how much of your disk is free, what a scan of [Cleanup](cleanup.md) finds, what you tick there, the picture of a device that [Emulators](emulators.md#a-device) shows, what [Computer](computer.md#what-tug-reads-and-keeps) reads about your Mac, its programs and the containers of Docker, and what [Claude Sessions](claude-sessions.md#what-tug-reads-and-keeps) reads about the sessions of Claude Code. `gh` keeps the login of GitHub, `firebase` the one of Google and `acli` the one of Jira: Tug never sees your passwords or tokens. While `firebase` runs, its log is in a temporary folder that only you can read. Tug deletes this folder right after. If you quit Tug in the middle, macOS does it later. A video that Tug records, and each picture of a simulator, is in a temporary folder too, until it is complete.

Tug sends nothing to iCloud itself, and has no analytics. But if iCloud Drive syncs your Documents folder, everything in `~/Documents/Tug` goes there too: your notes with their attachments, your reminders, your events that are only in Tug, your other data with the names and email addresses in it, and your screenshots and videos. If you don't want that, [choose a folder](data-folder.md#choose-the-folder) somewhere else for your data.

## What Tug can't read

When someone changed a file, or a newer Tug wrote it, there can be something in it that Tug can't read:

- **A whole `.json` file** of the [list above](#what-tug-keeps-on-your-mac): Tug starts without it, tells you, and keeps it under another name, such as `actions (unreadable 2026-12-30 180203).json`.
- **One action, event, news source or reminder** in its file: the others show as usual, and below them, Tug says how many it can't read. It leaves these as they are in the file, so a newer Tug can still use them. If you don't need one anymore, quit Tug, and delete it in the file.

## What Tug deletes

Tug deletes files of other tools only in [Cleanup](cleanup.md#delete): what you ticked, after you click **Delete**, and only where you allowed it. They are gone for good, and don't go to the Trash.

A [note](notes.md) that you delete goes, with its attachments, to the [older versions](data-folder.md#older-versions) of your data, or to the Trash if there are none. So does an attachment that you remove. An [event that is only in Tug](calendar.md#events-that-are-only-in-tug) stays in the older versions too, if there are any. Tug deletes older versions only when you choose [**Delete Older Versions…**](data-folder.md#delete-the-older-versions).

Your screenshots and videos go to the Trash when you choose **Move to Trash** in [Emulators](emulators.md#captures), and only then.

If Tug crashes while it records an Android emulator, the video stays on that emulator. Tug deletes it there when you record that emulator again.

## What Tug sends

- Except for news sources on GitHub, such as the releases of a repository, Tug talks to GitHub only through `gh`, with your login.
- It reads the accounts, repositories, PRs and comments that it shows, in the GitHub window and on the [dashboard](dashboard.md#refresh).
- It writes one thing to GitHub: the comment of a [ping](ping-reviewers.md), after you confirm it.
- It reads your news from the websites of your sources, without a login or cookies. When you add a source, it also reads the page that you paste. These websites see the name and version of Tug and, like any website you visit, the internet address of your Mac.
- It reads your Firebase projects, their apps and the crashes of an app through `firebase`, with its login. It changes nothing in Firebase, except that `firebase` turns on Google's Crashlytics API in a project when it is off. Tug [asks you before](firebase.md#the-firebase-window).
- It reads work items in Jira and their comments through `acli`, with its login. When you look up a person, it sends the name or the email address that you typed to Jira. It changes nothing there.
- [Reminders](reminders.md) are notifications of your Mac. No server takes part.
- It reads the events of the [Calendar](calendar.md) app through macOS, which keeps them on your Mac and syncs them with your accounts. Tug changes nothing there, and sends your events nowhere. Only an [action](#actions) that you run on an event gives it to Claude Code.
- [Cleanup](cleanup.md), [Emulators](emulators.md), [Computer](computer.md) and [Claude Sessions](claude-sessions.md) send nothing.

## Actions

When you run an [action](actions.md), Tug writes nothing to GitHub or Jira. Claude Code sends what its own settings allow, and writes to them only if you let it. For the temporary file that holds the prompt, see [Safety](actions.md#safety).
