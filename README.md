# Tug

Tug is a Mac app that keeps your pull requests moving. It shows the open PRs of any GitHub user or organization you can read, with yours first, and helps you follow up: ping the reviewers of a PR that waits, get a reminder to look at it later, or hand it to Claude Code.

Tug reads GitHub through the [GitHub CLI](https://cli.github.com) (`gh`) and its login, so it never handles a token.

## Features

- **[Dashboard](docs/dashboard.md):** the main window. Its widgets show at a glance what is new in the other features.
- **[Setup](docs/setup.md):** Tug looks for `gh` and its login, and can log you in.
- **[Accounts](docs/accounts.md):** show your own account, one of your organizations, or any other by name.
- **[Repositories](docs/repositories.md):** pin the ones you care about. Those where you are an author or reviewer are highlighted and come first.
- **[Pull requests](docs/pull-requests.md):** each with its review status, checks and comments. Yours come first, drafts last.
- **[Ping reviewers](docs/ping-reviewers.md):** on someone else's PR with no activity for more than 48 hours, post a comment that mentions its reviewers. Tug shows the comment and asks first.
- **[Reminders](docs/reminders.md):** get a Mac notification to look at a PR or repository later, or before and after an event.
- **[Notes](docs/notes.md):** keep notes with attached files, set reminders on them, and export some or all of them as a zip file.
- **[Calendar](docs/calendar.md):** see the events of your Mac's Calendar app, next to events that are only in Tug. Set reminders before and after them, and run actions on them.
- **[News](docs/news.md):** follow the websites you choose, and see what you haven't read. Set reminders, make notes and run actions on the items.
- **[Cleanup](docs/cleanup.md):** find the disk space that your dev tools leave behind, and delete what you choose. Tug looks only where you allow it.
- **[Firebase](docs/firebase.md):** see how often your apps crash, for how many people, and where in the code. The numbers come from Firebase Crashlytics.
- **[Jira](docs/jira.md):** see the work that is assigned to you, and the comments that mention you. You can switch to someone else.
- **[Emulators](docs/emulators.md):** see which of your Android emulators and iOS simulators run, start and stop them, take screenshots, and record videos.
- **[Computer](docs/computer.md):** see how busy your Mac is, how much memory and disk are free, and what uses them. A simulator or an emulator counts as one thing. Docker shows its containers.
- **[Claude Sessions](docs/claude-sessions.md):** see the sessions of Claude Code that are open on your Mac, and which of them wait for you. A click brings you to the tab in Terminal. If you want, you also see what Claude does, step by step.
- **[Actions](docs/actions.md):** run Claude Code on a repository, the branch of a PR, a comment, a news item, a work item in Jira or an event, with prompts you write once.
- **[Refresh](docs/refresh.md):** every 5 minutes, or with ⌘R. If a refresh fails, the last data stays.

Also see [keyboard shortcuts and menus](docs/keyboard-shortcuts.md) and [your data](docs/your-data.md). The [docs](docs/README.md) describe each feature in full.

## Requirements

- macOS 14 or later
- The GitHub CLI (`gh`), only for the GitHub window and its widgets: see [Setup](docs/setup.md#what-you-need)
- Claude Code, only for actions, and for the Claude Sessions window and its widget: see [Actions](docs/actions.md#what-you-need) and [Claude Sessions](docs/claude-sessions.md#what-you-need)
- The Firebase CLI (`firebase`), for the Firebase window only: see [Firebase](docs/firebase.md#what-you-need)
- The Atlassian CLI (`acli`), for the Jira window only: see [Jira](docs/jira.md#what-you-need)
- Android Studio or Xcode, only for the Emulators window and its widget: see [Emulators](docs/emulators.md#what-you-need)
- Docker, only for its containers in the Computer window and for what Cleanup can remove of it: see [Computer](docs/computer.md#docker) and [Cleanup](docs/cleanup.md)
- Xcode 27 or later, to build it

## Build and run

Open `Tug.xcodeproj` in Xcode and press ⌘R. To build Tug from Terminal:

```sh
xcodebuild -project Tug.xcodeproj -scheme Tug -configuration Release -derivedDataPath build
open build/Build/Products/Release/Tug.app
```

If `xcodebuild` says it requires Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it. The same goes for `swift test` below.

Don't run Tug from a temporary folder such as `/tmp`. macOS refuses its notifications there.

## Code

- `App`: the app itself. It makes the features, connects them, and has their windows and the menu bar.
- `Core`: a Swift package with a module for each feature:
  - `Shared`: what several features use
  - `ActionsFeature`: the actions that run Claude Code, with their window
  - `CalendarFeature`: the events of the Calendar app and those that are only in Tug, with their window
  - `CleanupFeature`: the cleanup, with its window and its settings
  - `ComputerFeature`: what uses the Mac, with its window
  - `DashboardFeature`: the main window, which shows the widgets of the other features
  - `EmulatorsFeature`: the Android emulators and iOS simulators, with their window
  - `FirebaseFeature`: the crashes from Firebase, with their window
  - `GitHubFeature`: the repositories and PRs from GitHub, with their window
  - `JiraFeature`: the work and the mentions in Jira, with their window
  - `NewsFeature`: the news from RSS and Atom feeds, with their window
  - `NotesFeature`: the notes, with their window
  - `RemindersFeature`: the reminders, with their panel and the Mac notifications
  - `SessionsFeature`: the open sessions of Claude Code, with their window, and the plugin that notes their steps
  - `StorageFeature`: the folder with the files of the features, and what the windows show when Tug can't use it
- [gh-wrapper](https://github.com/rexcosta/gh-wrapper): the Swift package that runs `gh`. `Core` gets it from GitHub, version 1.0.0 or a later 1.x.
- [feed-readers](https://github.com/rexcosta/feed-readers): the Swift package that reads the news feeds, RSS and Atom. `Core` gets it from GitHub, version 1.0.0 or a later 1.x.
- [dev-sweep](https://github.com/rexcosta/dev-sweep): the Swift package that finds and cleans what dev tools leave behind. `Core` gets it from GitHub, version 1.0.0 or a later 1.x.
- [firebase-wrapper](https://github.com/rexcosta/firebase-wrapper): the Swift package that runs `firebase`. `Core` gets it from GitHub, version 1.0.0 or a later 1.x.
- [jira-wrapper](https://github.com/rexcosta/jira-wrapper): the Swift package that runs `acli`. `Core` gets it from GitHub, version 1.1.0 or a later 1.x.
- [mobile-emulators](https://github.com/rexcosta/mobile-emulators): the Swift package that runs the Android emulators and the iOS simulators. `Core` gets it from GitHub, version 1.0.1 or a later 1.x.
- [versioned-folder](https://github.com/rexcosta/versioned-folder): the Swift package that reads and writes this folder. It also keeps their older versions with git, through [git-wrapper](https://github.com/rexcosta/git-wrapper). `Core` gets it from GitHub, version 1.0.0 or a later 1.x.
- `docs`: the description of each feature

```sh
cd Core
swift test
LIVE_OWNER=cli swift test --filter LiveTests   # reads a real account through your gh
LIVE_FIREBASE_APP=1:1234567890:ios:321abc456def7890 swift test --filter LiveFirebaseTests   # reads the app with this ID through your firebase
LIVE_JIRA=1 swift test --filter LiveJiraTests   # reads your work in Jira through your acli, and prints only numbers
LIVE_EMULATORS=1 swift test --filter LiveEmulatorTests   # lists the emulators and simulators of your Mac, and prints only numbers
LIVE_COMPUTER=1 swift test --filter LiveComputerTests   # reads the programs of your Mac, asks Docker and runs three small commands, and prints only numbers
LIVE_SESSIONS=$(which claude) swift test --filter LiveSessionTests   # lists your sessions of Claude Code, and prints only numbers. Tries the plugin too, with settings that are only for the test
```

## Before you share a build

Change the bundle identifier from `com.example.Tug`, and sign and notarize the app with your Apple Developer account. Tug cannot use the App Sandbox, because it runs `gh`, `claude`, `firebase`, `acli`, `docker` and the tools of Android Studio and Xcode, reads the other programs of your Mac, and controls Terminal, so it cannot go on the Mac App Store.

If you used an older Tug yourself, start this version once before you change the identifier. It moves your reminders, your actions, and what you chose for GitHub, Firebase, Jira and the news, from the preferences to the [data folder](docs/data-folder.md). With another identifier, Tug cannot find the old preferences.

## License

Tug is under the MIT License. See [LICENSE](LICENSE).
