# Repositories

Tug shows the repositories of the [account](accounts.md) you chose, and their open [PRs](pull-requests.md).

## The GitHub window

Open it with **GitHub** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘G, or with **GitHub > Show GitHub** in the menu bar. It has three columns:

1. The sidebar: the [account](accounts.md) you chose, and its repositories. Select one.
2. The open [pull requests](pull-requests.md) of the repository you selected.
3. The details of the PR you selected: its checks and comments, and buttons to open it in the browser, [remind you](reminders.md) of it, [run an action](actions.md) on it or [ping its reviewers](ping-reviewers.md).

The first time you open the window after Tug started, it selects the first repository that has open PRs.

## Sections

- **Pinned:** the repositories you pinned. It shows only when you have pins.
- **With open PRs:** the other repositories that have open PRs. Its name is **Others** when you have pins.
- **Without open PRs:** the rest. It starts closed.

Click the name of the last two to open or close them. Tug remembers which ones are open. Next to their names is how many repositories they hold, and **With open PRs** also says how many are with you, such as "2 with you".

## Highlights

A repository is highlighted when you are the author or a reviewer of one of its open PRs. Its name is bold and in the accent color. In each section, highlighted repositories come first, then the others, each from A to Z.

You are a reviewer of a PR when someone asked you for a review, or when you reviewed it: you approved it, asked for changes, or left a review with text. A review asked of a team you belong to doesn't make you a reviewer.

## Pin a repository

Pin the repositories you care about to keep them at the top.

- Move the pointer over a repository and click the pin, or
- right-click it and choose **Pin**.

To unpin it, click the pin again or choose **Unpin**. Each account has its own pins.

## What a row shows

- The name of the repository.
- A warning triangle when Tug couldn't read its PRs at the last refresh: see [When a refresh fails](refresh.md#when-a-refresh-fails).
- An alarm clock when it has a [reminder](reminders.md).
- The number of open PRs.

## Right-click menu

- **Pin** or **Unpin**
- **Remind Me:** see [Reminders](reminders.md)
- **Run Action** and **Choose Folder for Actions…**: see [Actions](actions.md)
