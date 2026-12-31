# Pull requests

The middle column of the [GitHub window](repositories.md#the-github-window) lists the open PRs of the selected [repository](repositories.md). Select a PR to see its details on the right.

The widgets [Waiting for My Review](dashboard.md#waiting-for-my-review) and [My Pull Requests](dashboard.md#my-pull-requests) show the PRs in all of GitHub that concern you.

## The list

The PRs where you are the author or a [reviewer](repositories.md#highlights) come first, under **With you**. The others follow under **Other open PRs**, or **Open PRs** when none is with you.

In each group, drafts come last. The others are ordered by their latest activity, newest first. Activity is the newest of: the opening of the PR, its last commit, its comments, its reviews and the comments on its code, from anyone.

Each row shows:

- the title, with **Author** or **Reviewer** when the PR is with you
- the review status: see below
- the checks: how many passed, failed and are pending, or **No checks**
- the number, the author, and the time since the latest activity, such as "#1831 by alice, 2 h ago"
- an alarm clock when the PR has a [reminder](reminders.md)

Right-click a PR to **Open in Browser**, choose **Remind Me**, or **Run Action** on its branch.

Some repositories have thousands of open PRs. Tug reads the 100 most recently updated ones, and says so under the list when there are more.

## Review status

| Status | Meaning |
| --- | --- |
| **Draft** | The PR is a draft. |
| **Approved** | GitHub says the PR is approved. |
| **Changes requested** | GitHub says a reviewer asked for changes. |
| **Review required** | Neither of the above. |

## Checks

Tug shows the checks of the last commit of the PR: check runs, such as those of GitHub Actions, and commit statuses.

- A check that hasn't finished is pending.
- A check that ended with success, neutral or skipped passed.
- Any other check failed.

## The details

From the top, the details show:

- The title and the number of the PR, its review status, and **Author** or **Reviewer**. You can select the title and copy it.
- Who opened it, and the time since the latest activity.
- How many comments it has. Only people count: bots are left out.
- **Open in Browser** (⌘O), **Remind Me**, **Run Action**, and **Ping Reviewers…** when you can [ping its reviewers](ping-reviewers.md).
- When its [reminder](reminders.md) goes off, if it has one.
- **Checks:** the failed and pending ones by name. The ones that passed are counted, such as **5 passed**: click that to see their names.
- **Comments:** see below.

## Comments

The details list all the comments of the PR, oldest first:

- the comments in its conversation
- the reviews that have text, with their state, such as **Approved** or **Changes requested**
- the comments on its code, with the file and the line. **Resolved** and **Outdated** mark the threads that are.

A **bot** tag marks the comments of bots. A long comment shows its first 12 lines: click **Show More** to read the rest. You can select the text of a comment and copy it.

Right-click a comment, or click the **…** button next to it, to:

- **Run Action** on it: see [Actions](actions.md)
- **Open in Browser**
- **Copy Link**

Tug reads the comments when you open the details, and again when the PR changes. If it can't, it says why, with **Try Again**. For a very long PR, Tug reads the latest 100 comments of its conversation, its latest 50 reviews, and its latest 100 threads on the code, with up to 50 comments each.
