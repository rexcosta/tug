# Actions

An action is a prompt you write once and run with [Claude Code](https://code.claude.com/docs/en/setup) on something in Tug: a repository, the branch of a PR, a comment, a [news item](news.md), a [work item in Jira](jira.md) or an [event](calendar.md). Tug fills in the details, such as the number of the PR or the text of the comment. Then it opens a Terminal window in your copy of the repository, or for news, Jira and events in the [folder](#folders) you chose, and starts Claude Code with the prompt.

## What you need

- Claude Code. Install it with `curl -fsSL https://claude.ai/install.sh | bash`, or [another way](https://code.claude.com/docs/en/setup). Without it, the Actions window, and any action you run, show how to install it. Tug looks again when you click **Check Again**, and when you come back to Tug.
- Your own copy of the repository on this Mac, such as one you cloned with `git clone` or `gh repo clone`. An action on a news item, a work item or an event needs only a [folder](#folders).

Tug looks for the `claude` command on the `PATH` and in the folders where its installers put it. Then it asks your login shell, which also knows installs such as those of nvm.

## The Actions window

Open it with **Actions** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘A, or with **Actions > Show Actions** in the menu bar.

The list on the left has your actions, and the kind of each. To change the list:

- Click **+** to make an action, and choose its kind: **Repository Action**, **Branch Action**, **Comment Action**, **News Action**, **Jira Action** or **Event Action**.
- Click **−** to delete the selected action. Tug asks first.
- Right-click an action and choose **Duplicate** or **Delete…**.
- Drag the actions into the order you want. The **Run Action** menus use this order.

Select an action to change it on the right:

- **Name:** what the menus show.
- **Runs on:** **Repository**, **Branch**, **Comment**, **News**, **Jira** or **Event**.
- **Prompt:** what Claude Code gets. **Insert** puts a [variable](#variables) where the cursor is.

Tug saves each change as you type.

If Tug [can't read](your-data.md#what-tug-cant-read) one of your actions, the window says so below the list.

## Starter actions

The first time, Tug gives you three actions to start from. Change them or delete them: they don't come back.

| Action | Runs on | What it asks Claude |
| --- | --- | --- |
| **Explain This Repository** | Repository | A short tour of the repository: what it does, how it is built and tested, and where to start reading. No changes to files. |
| **Review This PR** | Branch | The problems in the changes of the PR, the most important first. No changes to files. |
| **Address This Comment** | Comment | The change that the comment asks for, on the branch of the PR, with the diff shown before any commit. For anything other than a change to the code, Claude asks you first. |

## Variables

Words in braces in a prompt are filled in when the action runs. Each kind of action has its own.

| Variable | What it holds | Repository | Branch | Comment | News | Jira | Event |
| --- | --- | :-: | :-: | :-: | :-: | :-: | :-: |
| `{owner}` | The user or organization that owns the repository, such as `your-org` | ✓ | ✓ | ✓ | | | |
| `{repo}` | The name of the repository, such as `app-ios` | ✓ | ✓ | ✓ | | | |
| `{repo_url}` | The address of the repository on GitHub | ✓ | ✓ | ✓ | | | |
| `{branch}` | The branch of the PR | | ✓ | ✓ | | | |
| `{base_branch}` | The branch the PR merges into | | ✓ | ✓ | | | |
| `{pr_number}` | The number of the PR | | ✓ | ✓ | | | |
| `{pr_title}` | The title of the PR | | ✓ | ✓ | | | |
| `{pr_url}` | The address of the PR on GitHub | | ✓ | ✓ | | | |
| `{pr_author}` | The login of the author of the PR | | ✓ | ✓ | | | |
| `{comments}` | All the comments of the PR as text, oldest first | | ✓ | ✓ | | | |
| `{commenter}` | The login of the person or bot who wrote the comment | | | ✓ | | | |
| `{comment}` | The full text of the comment | | | ✓ | | | |
| `{comment_url}` | The address of the comment on GitHub | | | ✓ | | | |
| `{file}` | For a comment on code, the path of the file; otherwise empty | | | ✓ | | | |
| `{line}` | For a comment on code, the line; otherwise empty | | | ✓ | | | |
| `{news_title}` | The title of the news item | | | | ✓ | | |
| `{news_url}` | The address of its page | | | | ✓ | | |
| `{news_source}` | The name of its source, such as `Swift.org` | | | | ✓ | | |
| `{news_text}` | The text of the item, as the source sent it | | | | ✓ | | |
| `{jira_key}` | The key of the work item, such as `TEAM-431` | | | | | ✓ | |
| `{jira_title}` | The title of the work item | | | | | ✓ | |
| `{jira_type}` | Its type, such as `Bug` | | | | | ✓ | |
| `{jira_status}` | Its status, such as `In Progress` | | | | | ✓ | |
| `{jira_url}` | The address of the work item in Jira | | | | | ✓ | |
| `{jira_description}` | The text of its description; empty when it has none | | | | | ✓ | |
| `{jira_comments}` | Its newest 100 comments as text, oldest first | | | | | ✓ | |
| `{event_title}` | The title of the event | | | | | | ✓ |
| `{event_time}` | When it is, such as `2027-01-14 16:00 to 16:30`, or `2027-01-14, all day` | | | | | | ✓ |
| `{event_place}` | Its place; empty when it has none | | | | | | ✓ |
| `{event_notes}` | Its notes; empty when it has none | | | | | | ✓ |

For example, this prompt of a branch action:

```text
Review PR #{pr_number} "{pr_title}" by {pr_author}: {pr_url}
```

reaches Claude as:

```text
Review PR #1831 "Fix the login screen" by alice: https://github.com/your-org/app-ios/pull/1831
```

- The editor warns you about a word in braces that isn't a variable, such as `{reop}`, and about a variable that the kind of action doesn't have, such as `{comment}` in a branch action. Tug leaves both as you wrote them.
- Text from GitHub, a news source, Jira or an event is never filled in again: a comment that holds `{repo}` reaches Claude as written.
- Tug reads `{comments}` from GitHub just before Terminal opens, so it has the latest ones. Each comment starts with its author, its date and time, and what it is, such as a review or a comment on a line of code. If the comments are longer than 100,000 characters, the oldest are left out, and a note says how many.
- `{news_text}` can be the whole article, a few lines or nothing: each source decides what it sends, and many send HTML. Of a text longer than 100,000 characters, Tug uses only the start.
- Tug also reads `{jira_comments}` just before Terminal opens, and writes them like `{comments}`, with the same limit. The other values of a work item are those that the Jira window shows.
- Of `{event_notes}` longer than 100,000 characters, Tug uses only the start.

## Run an action

| Kind | Where to run it |
| --- | --- |
| Repository | In the [GitHub window](repositories.md#the-github-window), right-click a repository and choose **Run Action**, or use **Actions > Run on This Repository**. |
| Branch | Right-click a PR in the GitHub window or on the [dashboard](dashboard.md#waiting-for-my-review), and choose **Run Action**. In the GitHub window, you can also click **Run Action** in the details of the PR, or use **Actions > Run on This PR**. |
| Comment | In the GitHub window, right-click a comment in the details of a PR, or click its **…** button, and choose **Run Action**. |
| News | Right-click an item in the [News window](news.md) and choose **Run Action**. |
| Jira | Right-click a mention or a work item in the [Jira window](jira.md) and choose **Run Action**, or click **Run Action** on the right. |
| Event | Right-click an event in the [Calendar window](calendar.md) or on the [dashboard](dashboard.md#next-events), and choose **Run Action**. In the Calendar window, you can also click **Run Action** on the right. |

Each **Run Action** menu lists your actions of that kind. If you have none, it offers to make one.

Tug runs the action at once:

1. The first time you run an action on a repository, Tug asks for your copy of it. For news, a Jira project or events, it asks for a folder. See [Folders](#folders).
2. Tug fills in the variables.
3. A new Terminal window opens in the folder, and Claude Code starts with the prompt.

Tug doesn't switch branches: say in the prompt what Claude should do, such as "Check out the branch with `gh pr checkout {pr_number}`". When Claude exits, the window stays open in the folder.

If something stops the action, such as comments that can't be read, Tug says why.

## Folders

Tug remembers the folder of your copy of each repository.

- The first time you run an action on a repository, Tug asks you to choose its folder. The panel opens next to the folder you chose last.
- Tug checks the git remotes of the folder. If none of them points to the repository, Tug says so, and you can **Choose Another**, **Use Anyway** or **Cancel**.
- If you move or delete the folder, Tug asks again the next time.
- To choose another folder, right-click the repository in the GitHub window and choose **Choose Folder for Actions…**.

A news item has no repository. So the first time you run an action on one, Tug asks you to choose a folder, and then uses it for all news. Choose one of your projects, or the folder that holds them all. To choose another, use **News > Choose Folder for Actions…**.

A work item has no repository either, but the project that it is in mostly has code of its own. So Tug asks you for a folder the first time you run an action on a work item of each Jira project, and remembers it. To choose another, select a work item of the project and use **Jira > Choose Folder for Actions…**.

For events, there is one folder as for news. Tug asks for it the first time you run an action on an event. To choose another, use **Calendar > Choose Folder for Actions…**.

## Safety

- Comments are written by other people, also on public repositories, and their text can try to give Claude instructions. The starter **Address This Comment** tells Claude to ask you before it does anything other than change the code.
- News, and the work items and comments in Jira, are written by other people too. So are the events that others invite you to: they choose the title, the place and the notes. Say in your prompt what Claude may do, such as "Only tell me about it, and change nothing".
- Claude Code asks before it runs a command or changes a file, unless you turned that off.
- Tug writes nothing to GitHub or Jira for an action. Claude may, in Terminal, if you let it.

The prompt waits in a temporary file that only you can read, until the script in Terminal reads and deletes it. Files that Terminal never read, such as after a crash, are deleted when Tug starts, once they are an hour old. What Claude Code sends follows its own settings.
