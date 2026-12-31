# Jira

Jira shows the open work of a person, and the comments that mention them. It opens on you, and you can switch it to someone else. The description and the comments of a work item show in Tug too, so you can read them without your browser.

Tug doesn't need your GitHub login for this, so it works even when `gh` isn't logged in.

## What you need

- an account on a Jira Cloud site, such as `mysite.atlassian.net`. Tug can't read a Jira that runs on a company's own servers.
- `acli`, the command line tool of Atlassian, version 1.3.43 or later: install it with `brew tap atlassian/homebrew-acli && brew install acli`, or [another way](https://developer.atlassian.com/cloud/acli/guides/install-macos/)

Tug finds `acli` where Homebrew, MacPorts and other installers put it, and in the `PATH`.

## Set it up

Tug checks `acli` and its login when you open the Jira window:

- **If `acli` is missing,** Tug shows the command that installs it. Run it in Terminal. Tug looks again when you come back to it, or when you click **Check Again**.
- **If `acli` isn't logged in,** Tug shows **Log in to Jira**.

To log in:

1. Type the address of your site, such as `mysite.atlassian.net`, or paste the address of any of its pages.
2. Click **Log In with Atlassian**. Your browser opens Atlassian's website.
3. Accept there, and come back to Tug.

To stop waiting, click **Cancel**. You can also log in in Terminal with `acli jira auth login --web`, and then come back to Tug.

`acli` keeps the login, for Tug and for Terminal. Tug never sees your password or token. To use another account or site, run `acli jira auth switch` in Terminal, and refresh.

## The Jira window

Open it with **Jira** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘J, or with **Jira > Show Jira** in the menu bar. On the left are the lists: first the [mentions](#mentions), then the [work](#work). On the right is the [work item](#a-work-item) that you select.

### The person

Each time you open the window, it shows your own work and mentions. To see those of someone else, choose them in the menu at the top. It has:

- you
- the people with open work in the projects of your lists, at most 30
- the last 10 people that you looked up
- **Someone Else…**, to look up a person by their full name or email address. When several people have the name, Tug lists them, each with one of their work items, and you choose.

Jira can't list people for Tug. So Tug finds only those who are assigned to a work item, or who reported one.

### Mentions

**Mentions** has the work items with a comment from the last 30 days that mentions the person, the newest first. These can be work items of anyone, also ones that are done. Each row shows the newest of these comments: who wrote it, when, and how it starts. When there are more, the row says how many, such as "2 mentions".

A dot marks a mention that you haven't read, and the title says how many work items have one, such as "2 new". A mention counts as read when you:

- select its row
- open its work item in your browser from Tug, or click a [reminder](reminders.md) of it
- write a comment on the work item after it
- right-click it and choose **Mark as Read**

**Mark as Unread** brings the dot back, and **Jira > Mark All as Read** takes all dots away. Selecting the same work item under **In Progress** or **To Do** changes nothing, because then you may only want to read its description.

The mentions from before Tug first read your Jira count as read, so only what comes later is new. For someone else, there are no dots.

### Work

**In Progress** and **To Do** have the open work items that are assigned to the person, the last updated first. Jira itself puts each status in one of these groups: "In Review", for example, is mostly in progress. Work that is done doesn't show.

Each row shows the title, the key, the status and the priority. The symbol in front stands for the type, such as a bug. Hold the pointer over it to see which one.

Tug shows at most 100 work items of a person. When there are that many, a line at the end says that they are the ones that changed last.

### A work item

Select a row to see the work item on the right: its title, status, priority and type, who reported it, when it was last updated, its description and its comments. When it isn't assigned to the person that you are looking at, it also says who has it, or that nobody does.

- The comments are the newest 100, the oldest first. Those that mention the person have a colored frame. When you select a mention, the page opens at the newest of them.
- All text is plain. Pictures, files and formatting show only in your browser.
- When the work item leaves the lists, such as when it is done, it stays on the right until you select another one.

## What you can do with a work item

Use the buttons on the right, or right-click a row and choose:

- **Open in Browser**, or press ⌘O for the one on the right. From a mention, the page opens at the comment.
- **Copy Link**, only in the right-click menu.
- **Remind Me**, and then a time: see [Set a reminder](reminders.md#set-a-reminder).
- **Make a Note**, to make a [note](notes.md) with the key, the title and the link of the work item. The Notes window opens on it.
- **Run Action**, to run one of your [actions](actions.md) on the work item. For example, ask Claude Code to look for the cause of a bug.

Reminders and notes keep the title and the link of the work item, also when it is gone from the lists.

Tug changes nothing in Jira. To write a comment or change the status, open the work item in your browser.

## Refresh

Tug reads Jira when you open the window and when you choose someone else, and again every 10 minutes while the window is open. To read it now, click **Refresh**, or press ⌘R while the Jira window is in front. The title bar says when Tug last read it, such as "Updated 10:42".

Closing the window ends this. While it is closed, Tug doesn't read Jira, so it can't tell you about new mentions.

Tug runs `acli` once for each work item whose comments it reads, at most 6 at the same time. So the first time can take a while. After that, it reads only the comments of work items that changed.

If a refresh fails, a red bar at the bottom of the lists says why, and what Tug read before stays. Tug tries again after a minute.

## When something is missing

Tug says when it couldn't read something. Otherwise, it would look as if there were nothing.

- **Can't read the comments of 2 work items:** they may mention the person. Tug tries again at the next refresh.
- **Some mentions may be missing:** Jira gives Tug at most 100 work items, and the newest 100 comments of each. Here, there can be more.
- **Jira doesn't say who you are:** `acli` can't tell Tug whose login it is. So Tug finds out from a work item that you created, or that is assigned to you, and you have none yet.
- **The work item is on another site:** you clicked a reminder of a site that `acli` isn't logged in to. Click **Open in Browser**, or run `acli jira auth switch` in Terminal and refresh.
- **No dates in the lists:** `acli` gives none for a list. Select a work item to see when it was last updated.
- **No mentions from descriptions, or of a team that you are in:** Tug looks only for you, and only in comments.
