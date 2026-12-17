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

If `swift test` or `xcodebuild` says that it requires Xcode, the active developer folder is the Command Line Tools. Put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the command.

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
