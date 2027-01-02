# Refresh

Tug reads the selected account from GitHub when you open the [GitHub window](repositories.md#the-github-window), and again every 5 minutes while it is open. To refresh now, click **Refresh** in its toolbar. You can also press ⌘R or choose **View > Refresh** while the window is in front. Choosing another [account](accounts.md) reads that account at once. The [dashboard](dashboard.md#refresh), your [news](news.md#refresh), [Cleanup](cleanup.md#scan), [Firebase](firebase.md#refresh), [Jira](jira.md#refresh), [Calendar](calendar.md#refresh), [Emulators](emulators.md#refresh), [Computer](computer.md#refresh) and [Claude Sessions](claude-sessions.md#refresh) have a refresh of their own. The one of the dashboard reads GitHub too, but only the PRs that its widgets show.

The title bar of the window says when Tug last read the account, such as "Updated 10:42". While Tug reads, a spinner takes the place of the **Refresh** button.

## What a refresh reads

- your login, and the organizations you belong to
- the [repositories](accounts.md#what-an-account-shows) of the selected account
- the open PRs of each of these repositories, up to a [limit](pull-requests.md#the-list), with their reviews, review requests, checks and recent comments

Tug reads 6 repositories at a time, because GitHub limits clients that ask for too much at once. It reads all the comments of a PR when you open its details: see [Comments](pull-requests.md#comments).

## When a refresh fails

- **If the whole refresh fails,** a red bar at the bottom of the sidebar says **Refresh failed**, why, and when the last good refresh was. The data of that refresh stays. If Tug has no data yet, it says **Can't read GitHub**, with **Try Again**.
- **If the PRs of one repository can't be read,** a warning triangle shows next to it, and the PRs that Tug read before stay. Hold the pointer over the triangle to see why.
- **If `gh` is missing or not logged in,** Tug shows the [setup](setup.md) steps again. When you come back to Tug, it checks again at once.
