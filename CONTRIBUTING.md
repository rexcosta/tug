# Contributing to Tug

## What you need

- What Tug needs to run: see [Setup](docs/setup.md#what-you-need)
- Xcode 27 or later

## Build and test

Open `Tug.xcodeproj` in Xcode and press ⌘R to run Tug. The tests are in the `Core` package: to run them in Xcode, open `Core/Package.swift` and press ⌘U.

From Terminal:

```sh
cd Core
swift test
cd ..
xcodebuild -project Tug.xcodeproj -scheme Tug -configuration Debug -derivedDataPath build build
```

To try a build without your own data, give it another folder. That folder also gets its own older versions, in `History`. When you go back to one of them, the build opens again with the same folder. All builds share the preferences, such as what Cleanup may delete, the notifications, and the plugin for the [steps](docs/claude-sessions.md#steps) of Claude Code. While the steps are on, each build writes its own version of that plugin. When one build turns them off, they are off for all. A build with another folder doesn't know your own reminders, so it takes their notifications away, again and again while it is open. A reminder that is due then can stay silent. After you quit that build, go to your own Tug, which puts them back.

Always do this with a build that raises `format` in `Core/Sources/StorageFeature/DataFolder.swift`. Once it has opened your own folder, a Tug from before can't open that folder anymore.

```sh
open -n build/Build/Products/Debug/Tug.app --args -dataFolder /tmp/tug-test
```

A click on a notification starts Tug without this option, so with your own folder. To try notifications, give the build a bundle ID of its own, and save the folder for it. Then it also has its own preferences and permissions, and leaves your own Tug alone, except for that plugin:

```sh
xcodebuild -project Tug.xcodeproj -scheme Tug -configuration Debug -derivedDataPath build PRODUCT_BUNDLE_IDENTIFIER=com.example.TugTrial build
defaults write com.example.TugTrial dataFolder /tmp/tug-test
open -n build/Build/Products/Debug/Tug.app
```

If `swift test` or `xcodebuild` says that it requires Xcode, the active developer folder is the Command Line Tools. Put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the command.

## Where the code goes

`Core` is a Swift package with a module for each feature, so that the features don't depend on each other. The [README](README.md#code) lists them.

- A feature imports `Shared` and the packages it wraps, never another feature. `Core/Package.swift` lists nothing else for it. An import that isn't in that list can still build, with only a warning. So a test, `ModuleTests`, fails when a feature imports another one.
- What a feature needs from another one is a protocol in `Shared`, such as `Reminding` for reminders, `NoteTaking` for notes and `ActionRunning` for actions. The app passes in what implements it.
- A feature that keeps data gets a `Storage`, and never writes to the disk itself. Only the plugin in `SessionsFeature` has a folder of its own, because Claude Code reads it there. One type says what a file of it holds. Use `SavedList` for a list that people would miss, such as their reminders: an entry that Tug can't read then doesn't hide the others. The preferences are only for what belongs to this Mac, such as what Cleanup may delete.
- `Shared` has the plain values, the protocols, the views and the helpers that several modules use. It imports no other module of Tug, and none of the packages. Something moves there only when two modules use it.
- Only `App` knows several features. It makes their stores, connects them, and has the windows and the menu bar.
- Only what the app needs of a feature is `public`: its window, its menu, its toolbar button and its stores.
- The tests of a module are in a folder with its name, such as `Core/Tests/NotesFeatureTests`. `Core/Tests/TestSupport` has what several of them use.

## Add a widget to the dashboard

A widget is a type that implements `DashboardWidget` from `Shared`. It belongs to the feature whose data it shows. `UnreadNewsWidget` is an example.

1. Write it in the folder of the feature, such as `Core/Sources/NewsFeature/UnreadNewsWidget.swift`. It is `public`, and gets the store of the feature in its initializer.
2. Write its tests with those of the feature, such as `Core/Tests/NewsFeatureTests/UnreadNewsWidgetTests.swift`: each state, what it says when a refresh fails, and what a click does.
3. Add it to the list in `App/Widgets.swift`. The order of the list is the order on the dashboard.
4. Describe it in `docs/dashboard.md`, in a section with its title.

The dashboard draws the card with the title, the messages and the spinners, and it decides when to refresh. The widget says what there is to show:

- `state` is `needsSetup` while the person has to do something first. When a tool is missing or isn't logged in, use `.needsTool("the GitHub CLI")`. Then the card says to configure the tool, and its button opens the window of the feature, which shows the steps.
- `state` is `loading` until the first answer, `empty` when the answer is that there is nothing, and `ready` otherwise. Never use `empty` before the first answer, because its text would be wrong.
- `problem` says why the last refresh failed. What an earlier one found stays.
- `content` shows only while `state` is `ready`. All cards have the same height, and cut what is too high. For a list, use `WidgetRows` with a `WidgetRow` for each item: it shows as many rows as fit, and how many more there are. The item whose ID you give as `keeping` always has a row. A click on a row selects the item in the store, and opens the window with `@Environment(\.widgetWindow)`.
- `refresh()` reads through the store of the feature, so that the widget and the window show the same data. It doesn't change what the person selected in the window.
- `refreshInterval` says how often the dashboard calls `refresh()` while someone can see it. After a failure, it tries again sooner. A widget has no timer of its own. Leave the interval out when the store reads by itself.
- `isQuick` is `true` when `refresh()` takes only a moment, such as for something in memory. Then the dashboard shows no spinner for it, which would only flicker.

## Branches and pull requests

- `main` accepts changes only through a pull request. Nobody pushes to it.
- Start each change on a new branch from the latest `main`. Give the branch a short name that says what it changes, such as `gh-wrapper`.
- Open a pull request. The template asks for a summary, the changes, a test plan and notes.
- A change that needs another change that is not merged yet can start from that change's branch. Set the base of its pull request to that branch. Merge such a stack in order, from the bottom, with **Create a merge commit**. A squash or a rebase merge makes new commits, and the next pull request of the stack does not have them.
- After the merge, delete the branch.

## Commits

- Write the subject as an instruction, such as "Add the Actions window", in 72 characters or fewer.
- The repository is public, so each commit shows its email address. To keep your own address private, use the noreply address that GitHub gives you: turn on **Keep my email addresses private** in the email settings of your GitHub account, and set that address with `git config user.email`. With that setting, merges in the browser use it too.

## Docs

`docs` describes each feature of Tug for the people who use it.

- When a change alters what people see or do in Tug, update the page of that feature in the same pull request.
- Write each fact in full on one page only. Other pages link to that page, and say no more than a few words about the fact.
- Four pages sum up the others, so they repeat some facts: `README.md` and `docs/README.md` list the pages, `docs/keyboard-shortcuts.md` lists the shortcuts and menu commands, and `docs/your-data.md` lists what Tug keeps and sends. When one of these facts changes, update the summary too.
- Add a new page to the lists in `README.md` and `docs/README.md`.

## Editor settings

`.editorconfig` gives the style of the files: 4 spaces in Swift, 2 in JSON, tabs in the Xcode project file, and a newline at the end of each file. Xcode 16 and later follow it.

## Working notes

Git ignores `docs/superpowers`. Designs and plans that you write while you work can stay there, on your Mac.
