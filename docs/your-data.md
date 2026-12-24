# Your data

Tug has no server and no account of its own. What it keeps stays on your Mac, and what it sends goes only to GitHub and to the websites of your [news](news.md) sources.

## What Tug keeps on your Mac

Tug keeps these in its preferences, on your Mac only:

- the account you chose, the accounts you added, and your pins
- your pings of the last 2 days
- your reminders, and their history of the last 90 days
- your news sources, and which of their items you have read
- your actions, and the folders for them
- the project folders and tools that Tug may [clean](cleanup.md)
- which sections of the sidebar are open

Your [notes](notes.md) and their attachments are files in `~/Library/Application Support/Tug/Notes`, not in the preferences. Deleting a note deletes its files. An [export](notes.md#export-notes) writes a zip file where you choose, and that is the only way notes leave this folder.

The data of PRs, comments and news stays in memory, and is gone when you quit Tug. So is what a scan of [Cleanup](cleanup.md) finds, and what you tick there. `gh` keeps the login: Tug never sees your password or token.

Nothing goes to iCloud, and Tug has no analytics.

## What Tug deletes

Tug deletes files of other tools only in [Cleanup](cleanup.md#delete): what you ticked, after you click **Delete**, and only where you allowed it. They are gone for good, and don't go to the Trash.

## What Tug sends

- Except for news sources on GitHub, such as the releases of a repository, Tug talks to GitHub only through `gh`, with your login.
- It reads the accounts, repositories, PRs and comments that it shows.
- It writes one thing to GitHub: the comment of a [ping](ping-reviewers.md), after you confirm it.
- It reads your news from the websites of your sources, without a login or cookies. When you add a source, it also reads the page that you paste. These websites see the name and version of Tug and, like any website you visit, the internet address of your Mac.
- [Reminders](reminders.md) are notifications of your Mac. No server takes part.
- [Cleanup](cleanup.md) sends nothing.

## Actions

When you run an [action](actions.md), Tug writes nothing to GitHub. Claude Code sends what its own settings allow, and writes to GitHub only if you let it. For the temporary file that holds the prompt, see [Safety](actions.md#safety).
