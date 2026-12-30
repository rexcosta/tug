# Your data

Tug has no server and no account of its own. What it keeps stays on your Mac, and what it sends goes only to GitHub, to the websites of your [news](news.md) sources, to Google when you use the [Firebase](firebase.md) window, and to Atlassian when you use the [Jira](jira.md) window.

## What Tug keeps on your Mac

Tug keeps these in its preferences, on your Mac only:

- the account you chose, the accounts you added, and your pins
- your pings of the last 2 days
- your reminders, and their history of the last 90 days
- your news sources, and which of their items you have read
- your actions, and the folders for them
- the project folders and tools that Tug may [clean](cleanup.md)
- what you chose in the [Firebase](firebase.md) window, and the projects whose crashes Tug may read
- for each login of [Jira](jira.md), with its site and email address: when Tug first read it, which comments you read or marked and which work items you opened in the last 30 days, and the last 10 people that you looked up
- the device that you selected last in [Emulators](emulators.md), and that Tug made the folder for your captures
- which sections of the sidebar are open

Your [notes](notes.md) and their attachments are files in `~/Library/Application Support/Tug/Data`, not in the preferences. An attachment over 10 MB is in `Large Files` next to it, and a small text file in the note says which one. Only one Tug at a time can use these folders. An [export](notes.md#export-notes) writes a zip file where you choose.

The screenshots and videos that you take in [Emulators](emulators.md#captures) are files in the folder `Tug` in your Documents folder. They stay there until you delete them.

The data of PRs, comments and news stays in memory, and is gone when you quit Tug. So are the crashes from Firebase, the work items and comments from Jira, what a scan of [Cleanup](cleanup.md) finds, what you tick there, and the picture of a device that [Emulators](emulators.md#a-device) shows. `gh` keeps the login of GitHub, `firebase` the one of Google and `acli` the one of Jira: Tug never sees your passwords or tokens. While `firebase` runs, its log is in a temporary folder that only you can read. Tug deletes this folder right after. If you quit Tug in the middle, macOS does it later. A video that Tug records, and each picture of a simulator, is in a temporary folder too, until it is complete.

Tug sends nothing to iCloud, and has no analytics. But if iCloud Drive syncs your Documents folder, your screenshots and videos go there too.

## What Tug deletes

Tug deletes files of other tools only in [Cleanup](cleanup.md#delete): what you ticked, after you click **Delete**, and only where you allowed it. They are gone for good, and don't go to the Trash.

A [note](notes.md) that you delete goes to the Trash with its attachments, and so does an attachment that you remove. They are gone for good when you empty the Trash.

Your screenshots and videos go to the Trash when you choose **Move to Trash** in [Emulators](emulators.md#captures), and only then.

If Tug crashes while it records an Android emulator, the video stays on that emulator. Tug deletes it there when you record that emulator again.

## What Tug sends

- Except for news sources on GitHub, such as the releases of a repository, Tug talks to GitHub only through `gh`, with your login.
- It reads the accounts, repositories, PRs and comments that it shows.
- It writes one thing to GitHub: the comment of a [ping](ping-reviewers.md), after you confirm it.
- It reads your news from the websites of your sources, without a login or cookies. When you add a source, it also reads the page that you paste. These websites see the name and version of Tug and, like any website you visit, the internet address of your Mac.
- It reads your Firebase projects, their apps and the crashes of an app through `firebase`, with its login. It changes nothing in Firebase, except that `firebase` turns on Google's Crashlytics API in a project when it is off. Tug [asks you before](firebase.md#the-firebase-window).
- It reads work items in Jira and their comments through `acli`, with its login. When you look up a person, it sends the name or the email address that you typed to Jira. It changes nothing there.
- [Reminders](reminders.md) are notifications of your Mac. No server takes part.
- [Cleanup](cleanup.md) and [Emulators](emulators.md) send nothing.

## Actions

When you run an [action](actions.md), Tug writes nothing to GitHub or Jira. Claude Code sends what its own settings allow, and writes to them only if you let it. For the temporary file that holds the prompt, see [Safety](actions.md#safety).
