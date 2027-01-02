# Claude Sessions

Claude Sessions shows the sessions of [Claude Code](https://code.claude.com/docs/en/overview) that are open on your Mac. Each has its name, its project, and what it is doing. Those that wait for you come first. So when several of them work at the same time, you see at once which one needs you, and a click brings you to its tab in Terminal.

Tug only looks, and can't answer for you. It changes nothing in Claude Code, unless you turn on the [steps](#steps).

## What you need

- Claude Code. Without it, the window shows how to install it. While you can see the window or the dashboard, Tug looks every few seconds in the folders where the installers put it. When you click **Check Again** or come back to Tug, it also asks your login shell, [as for actions](actions.md#what-you-need).
- A Claude Code that can list its sessions. When yours is too old for that, the window says so. Update it with `claude update`.

## The Claude Sessions window

Open it with **Claude Sessions** in the toolbar, with ⇧⌘L, or with **Claude > Show Claude Sessions** in the menu bar. On the left are the sessions, and on the right is the one that you select. When the window opens, the first one is selected.

### The list

Each session has its name, and under it its project and what it is doing. They are in four groups. A group without a session doesn't show. In each group, the session that started last comes first.

- **Needs You,** with an orange dot: Claude waits for you, and does nothing until you answer. The line under the name says what it needs:
  - **Needs your OK:** Claude asks whether it may do something, such as run a command.
  - **Needs your OK to use the network:** a command in the [sandbox](https://code.claude.com/docs/en/sandboxing) of Claude Code wants to reach a website.
  - **Has a question for you:** Claude needs an answer from you to go on.
  - **Has a dialog open:** a menu or a dialog of Claude Code is open there.
  - **Waits for you:** Claude Code doesn't say for what.
- **Working,** with a blue dot: Claude works.
- **Failed,** with a red cross: a [background session](#background-sessions) ended with an error.
- **Idle,** with an empty circle: Claude has finished, and it's your turn.

With the [steps](#steps) turned on, the line also says what Claude does right now, such as "website · Editing theme.css", and which step needs your OK, such as "app-ios · Needs your OK: Run the tests".

**The name** is the one that you gave the session, such as with `/rename` in Claude Code. Without one, it is the name that Claude Code made, or that of the project.

**The project** is the name of the folder in which the session runs. For a worktree that Claude Code made, it is the project with the worktree, such as "tug (fix)".

### The selected session

The right side has the name of the session, its project, when it started, and what it is doing. Below that is the button that [brings you there](#show-in-terminal), and the folder of the session with **Show in Finder**. At the bottom are its [steps](#steps).

Right-click a session in the list to choose **Show in Terminal** or **Show Folder in Finder**.

## Show in Terminal

Click **Show in Terminal**, or press ⌘O, to bring the tab of the session to the front. Tug finds the tab in all windows of Terminal, also in one that is in the Dock.

**The first time, macOS asks whether Tug may control Terminal.** Tug uses this only to find the tab and to show it. Without your permission, Tug still brings Terminal to the front, and the window says where you can change your answer: in System Settings > Privacy & Security > Automation. If you build Tug yourself, macOS can ask again after a build, because each build can be another app for it.

- **In another app,** such as Visual Studio Code or iTerm, the button has the name of that app. It brings the app to the front, but can't choose the tab.
- **Without an app,** there is no button. So it is with a session in `tmux`, and with one that a job in the background started.

## Background sessions

A session can also run [in the background](https://code.claude.com/docs/en/agent-view), such as one that you started with `claude --bg`. It has no tab. In place of the button, the window has the command that opens it in Terminal, such as `claude attach 7c5dcf5d`, with **Copy**.

A background session shows while its process runs, and while it works or waits for you. When it fails, it stays in the list until you delete it in `claude agents`.

## Steps

Claude Code tells other programs that a session works, but not what it does. If you want to see that too, Tug adds a small plugin to Claude Code. The steps are off until you turn them on.

**To turn them on,** select a session, and click **Turn On…** under **Steps**. Tug says what the plugin notes, and adds it after you click **Turn On**. In a session that was open before that, the steps start with your next prompt. When its Claude Code is older than 2.1.339, type `/reload-plugins` in it first, or start it again.

**Steps** has the last 20 steps of the selected session, the newest first, each with the time of its start:

- **Thinking:** you sent a prompt, and Claude hasn't started a step since.
- **A command** has the short description that Claude gives it, such as "Run the tests", or the name of the program, such as "Running git".
- **Editing** and **Reading** come with the name of the file.
- **Searching the code,** **Looking things up online,** **Asking you something** and **Showing you its plan**
- **Subagent:** Claude gave a part of the work to another agent. The steps of that agent have its kind in front, such as "Explore · Searching the code".
- **Using:** any other tool, or the name of an MCP server.

**To turn them off,** click **Turn Off…** under the steps. Tug takes the plugin out of Claude Code, and deletes what it noted. Nothing is noted from then on, also in a session that is still open.

Tug doesn't write to the settings of Claude Code itself: it uses the commands of Claude Code for plugins. In `/plugin`, Claude Code shows the plugin as `tug-steps`. You can turn it off or take it out there too.

**Before you delete Tug,** turn the steps off. Otherwise, the plugin stays in Claude Code. The button is there only while a session is open. Without it, run `claude plugin marketplace remove tug-mac-app` in Terminal.

### What the plugin notes

Claude Code calls the plugin when you send a prompt, before each step, when it asks for your OK, and when the session ends. The plugin adds one short line to a file for this session: the time, the tool and one detail.

- For a command, the detail is the short description that Claude gives it. Without one, it is the name of the program, such as `git`. When the plugin can't be sure of that name, it notes none.
- For a file, it is the name without the folder.
- For a subagent, it is the short description of its task. Each step of the subagent has its kind.
- For any other tool, there is no detail.

It never notes your prompts, a whole command, or what is in a file. But Claude writes the descriptions, and they can name what you work on.

- **Only you can read the files.** They are in `~/Library/Application Support/Tug/Claude Code`, and not in your [data folder](data-folder.md).
- **They don't stay.** The plugin deletes the file of a session when the session ends. Tug deletes the files that are left after a crash.
- **Nothing leaves your Mac.**
- **No step waits for the plugin,** and an error in it can't stop one.

The plugin needs `jq`, which is a part of macOS 15 and later. On macOS 14, Tug shows how to install it.

## Refresh

While you can see the window, Tug asks Claude Code every 3 seconds. It asks at once when you come back to the window, press ⌘R, or click **Refresh**.

While the window is closed, minimised, covered by other windows or on another Space, Tug asks only for the widget [Claude Sessions](dashboard.md#claude-sessions): every 5 seconds, as long as you can see the dashboard.

## What Tug reads and keeps

- Tug runs `claude agents --json --all`. This is how Claude Code tells other programs about its sessions. The answer has the name, the folder, the start and the state of each session. Your prompts and the answers of Claude aren't in it, but when you give a session no name, Claude Code can make one from your first prompt.
- For each session, it asks macOS in which app it runs, and in which tab of Terminal.
- With the [steps](#steps) turned on, it reads [what the plugin notes](#what-the-plugin-notes). Once a minute, and when you come back to the window, it asks Claude Code whether the plugin is still on.

Tug sends nothing of this. It keeps only the notes of the plugin, until the session ends. See [your data](your-data.md).

## When something goes wrong

- **Claude Code couldn't list its sessions:** the command failed, or gave no answer within 10 seconds. Hold the pointer over the text to read what Claude Code said. Update Claude Code with `claude update`. Tug tries again with the next reading, or at once when you click **Try Again** or **Refresh**. What it read before stays in the list.
- **A session isn't in the list:** it runs on another Mac or in the cloud. Tug shows only the sessions of this Mac. Tug also doesn't see what you set only in your shell, such as `CLAUDE_CONFIG_DIR`: then it can miss sessions that `claude agents` shows in Terminal.
- **A session has no steps:** when it was open before you turned them on, they start with your next prompt. When its Claude Code is older than 2.1.339, type `/reload-plugins` in it. Or the settings of Claude Code, such as those of your company, turn off its hooks.
- **Claude Code didn't change the plugin:** under this is what Claude Code said. Some companies allow only the plugins that they chose.
- **Terminal comes to the front, but not the tab:** you closed the tab a moment ago. Or macOS doesn't let Tug control Terminal: then the window [says so](#show-in-terminal).
