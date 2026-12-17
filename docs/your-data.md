# Your data

## What Tug keeps on your Mac

Tug keeps these in its preferences, on your Mac only:

- the account you chose, the accounts you added, and your pins
- your pings of the last 2 days
- your reminders, and their history of the last 90 days
- your actions, and the folder of each repository for actions
- which sections of the sidebar are open

The data of PRs and comments stays in memory, and is gone when you quit Tug. `gh` keeps the login: Tug never sees your password or token.

Nothing goes to iCloud, and Tug has no analytics.

## What Tug sends

- Tug talks only to GitHub, and only through `gh`, with your login.
- It reads the accounts, repositories, PRs and comments that it shows.
- It writes one thing to GitHub: the comment of a [ping](ping-reviewers.md), after you confirm it.
- [Reminders](reminders.md) are notifications of your Mac. No server takes part.

## Actions

When you run an [action](actions.md), its prompt waits in a temporary file that only you can read, until the script in Terminal reads and deletes it. Claude Code then works in your copy of the repository. What it sends follows its own settings. Tug writes nothing to GitHub for an action; Claude may, in Terminal, if you let it.
