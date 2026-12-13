# Tug

A Mac app that shows the open pull requests of any GitHub user or organization you can read. It gets everything through the [GitHub CLI](https://cli.github.com) (`gh`) and its login, so it never handles a token.

## Requirements

- macOS 14 or later
- `gh`: `brew install gh`. The app checks for it at launch, and can log you in.
- Claude Code, for actions only: `curl -fsSL https://claude.ai/install.sh | bash`, or one of the [other ways to install it](https://code.claude.com/docs/en/setup). The app checks for it when you open Actions.
- Xcode 27 or later, to build it

## Run

Open `Tug.xcodeproj` in Xcode and press ⌘R. To build the app from Terminal:

```sh
xcodebuild -project Tug.xcodeproj -scheme Tug -configuration Release -derivedDataPath build
open build/Build/Products/Release/Tug.app
```

If `xcodebuild` says it requires Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it. The same goes for `swift test` below.

Don't run the app from a temporary folder such as `/tmp`. macOS refuses its notifications there.

## What it does

- **Setup:** at launch, the app looks for `gh` and its login. If `gh` is missing, it shows how to install it and checks again when you come back to the app. If `gh` is logged out, **Log In with GitHub** gives you a code to enter on github.com. `gh` keeps the login.
- **Accounts:** choose your own account, one of your organizations, or add any other by name.
- **Repositories:** pin the ones you care about. Repositories where you are an author or reviewer are highlighted and come first. Archived ones are left out.
- **PRs:** yours come first, drafts last, then by latest activity. Each shows its review status, checks and comment count without bots. Its details list all its comments, oldest first: in the conversation, reviews with text, and comments on the code with their file and line. For a repository with more than 100 open PRs, the app reads the 100 most recently updated.
- **Ping reviewers:** on someone else's PR with no activity for more than 48 hours, posts a comment that mentions its reviewers. It shows the comment and asks first. You can ping the same PR again after 2 days. If GitHub doesn't answer in time, the ping counts too, because it may have arrived. This comment is the only thing the app writes to GitHub.
- **Reminders:** get a Mac notification to look at a PR or repository later. See below.
- **Actions:** run Claude Code on a repository, the branch of a PR, or a comment, with prompts you write once. See below.
- **Refresh:** every 5 minutes, or with ⌘R. If a refresh fails, the last data stays.

### Reminders

Right-click a PR or repository and choose **Remind Me**, or use the button in the PR details or the **Reminders** menu. Pick 30 minutes, 1 hour, 3 hours, tomorrow at 9:00, 3 days, or **Custom…** for any other time. Each PR or repository has one upcoming reminder at most, so a new time replaces the old one.

macOS asks to allow notifications the first time. If you said no, turn them on in System Settings > Notifications > Tug.

- **When a reminder goes off,** macOS notifies you, even if the app is closed. Click the notification to see the PR or repository in the app, or choose **Open in Browser** or **Remind Me in 1 Hour**.
- **The alarm clock in the toolbar** opens your reminders. **Upcoming** has those still to come, where you can change or delete them. **History** has those that went off in the last 90 days.
- **Reminders in the history are unread** until you open it, and the toolbar shows how many there are. Right-click one to mark it as unread again. **Remind Again** moves it back to Upcoming.

You can have as many reminders as you like, but macOS limits how many can wait at once. The app gives it the next 64 and adds more while it is open, so after 64 notifications you need to open the app again.

### Actions

An action is a prompt you write once and run with [Claude Code](https://code.claude.com/docs/en/setup) on something in the dashboard. Click **Actions** in the toolbar, or press ⇧⌘A, to make and change them. The app starts you off with three examples.

Each action runs on one kind of thing:

- **Repository:** right-click a repository in the sidebar and choose **Run Action**.
- **Branch:** the branch of a PR. Right-click the PR, or use **Run Action** in its details.
- **Comment:** right-click a comment in the details of a PR.

The **Actions** menu also runs them on the repository or the PR you selected.

Words in braces in a prompt are filled in when the action runs, such as `{repo}`, `{branch}`, `{commenter}` or `{comment}`. **Insert** lists the ones each kind of action has. `{comments}` holds all the comments of the PR. The editor warns you about a word in braces that isn't one of them.

The first time you run an action on a repository, the app asks for your copy of it on this Mac and remembers it. To change it, right-click the repository and choose **Choose Folder for Actions…**. The app then opens a new Terminal window in that folder and starts Claude Code with your prompt. It doesn't switch branches: say in the prompt what Claude should do. When Claude exits, the window stays open in the folder.

Comments are written by other people, also on public repositories, and their text can try to give Claude instructions. Claude Code asks before it runs a command or changes a file, unless you turned that off. The app writes nothing to GitHub for an action; Claude may, in Terminal, if you let it.

### Shortcuts

| Keys | Action |
| --- | --- |
| ⌘R | Refresh |
| ⌘O | Open the selected PR in the browser |
| ⇧⌘A | Show the actions |

### Your data

The app keeps its settings, reminders and history in its preferences on your Mac. PR data stays in memory, and `gh` keeps the login. Nothing goes to iCloud, and the app has no analytics.

Your actions and the folders of your repositories are in the preferences too. When you run an action, its prompt waits in a temporary file that only you can read, until the script in Terminal reads and deletes it. What Claude Code sends follows its own settings.

## Code

- `App`: the SwiftUI views and the Mac notifications
- `Core`: a Swift package with the rules, the queries to GitHub, the reminders and the state of the window
- [gh-wrapper](https://github.com/rexcosta/gh-wrapper): the Swift package that runs `gh`. `Core` gets it from GitHub, version 1.0.0 or a later 1.x.

```sh
cd Core
swift test
LIVE_OWNER=cli swift test --filter LiveTests   # reads a real account through your gh
```

## Before you share a build

Change the bundle identifier from `com.example.Tug`, and sign and notarize the app with your Apple Developer account. The app cannot use the App Sandbox, because it runs `gh`, so it cannot go on the Mac App Store.
