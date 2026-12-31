# Firebase

Firebase shows how your apps are doing, and above all how they crash: how often, for how many people, in which versions, on which devices, and where in the code. The numbers come from Crashlytics, the part of Google's Firebase that collects crashes.

Tug doesn't need your GitHub login for this, so it works even when `gh` isn't logged in.

## What you need

- an app that reports its crashes to Crashlytics
- a Google account that can see the project of that app on [Firebase's website](https://console.firebase.google.com)
- `firebase`, the command line tool of Firebase, version 16 or later: install it with `brew install firebase-cli`, or [another way](https://firebase.google.com/docs/cli)

Tug finds `firebase` where Homebrew, MacPorts, npm, pnpm and the version managers of Node.js put it, and in the `PATH`.

## Set it up

Tug checks `firebase` and its login when you open the Firebase window:

- **If `firebase` is missing, or it or its Node.js is too old,** Tug shows the command that installs or updates it. Run it in Terminal. Tug looks again when you come back to it, or when you click **Check Again**.
- **If `firebase` isn't logged in,** Tug shows **Log in to Firebase**.

To log in:

1. Click **Log In with Google**. Tug shows a session ID.
2. Click **Open the Login Page**. Check that the page in your browser shows the same session ID, and log in there.
3. The page gives you a code. Paste it in Tug and click **Log In**.

After a wrong code, start again with step 1. You can also log in in Terminal with `firebase login`, and then come back to Tug.

`firebase` keeps the login, for Tug and for Terminal. Tug never sees your password or token. To use another Google account, run `firebase logout` in Terminal, and refresh. Tug then shows the login again.

## The Firebase window

Open it with **Firebase** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘F, or with **Firebase > Show Firebase** in the menu bar. At the side are the projects that your Google account can see. Select one.

The first time that you select a project, Tug asks before it reads the crashes: `firebase` reads them through Google's Crashlytics API, and when that is off in the project, `firebase` turns it on. Click **Read Crashes** to allow it. Tug changes nothing else in Firebase, and asks only once for each project.

In the row at the top, choose what the numbers count:

- **The app.** Each app of a project has its own numbers. An app for iPhone and Android is two apps in Firebase.
- **The time:** the last 24 hours, 7 days, 30 days or 12 weeks.
- **The events:** **Crashes**, **Non-fatals** or **All**. Non-fatals are errors that the app reported, and that didn't end it. Android apps also have **ANRs**, when the app didn't respond. For a web app, Firebase doesn't tell the errors apart, so there is no choice.

Tug remembers what you chose.

### The numbers of an app

| Part | What it shows |
| --- | --- |
| **Crash-free users** and **Crash-free sessions** | How many of the people, and of the times that they used the app, had no crash. These are only about crashes, whatever events you chose. Web apps don't have them. |
| **Crashes**, or the events that you chose | How often it happened |
| **Affected users** | How many people it happened to |
| The chart | When it happened. Hold the pointer over a bar to see its number. The last bar is lighter, because its time isn't over. |
| **Latest Versions** | The crash-free users of the 5 latest versions. A web app has **Top Versions** instead: the 5 with the most events. |
| **Issues** | The 100 issues with the most events. Crashlytics puts events with the same cause into one issue. |

Next to the name of an issue is what Crashlytics noticed about it, such as **Fresh** or **Regressed**, and whether someone closed or muted it. Hold the pointer over such a word to see what it means.

### An issue

Click an issue to open its page. It shows:

- when the issue was first and last seen, and in which versions
- the 5 versions, devices and systems with the most events. For a web app, browsers take the place of devices.
- the 10 latest events, one at a time. Use the arrows to see the others.

Each event says which version, device and system it comes from, and has three tabs:

- **Stack Trace:** where in the code it happened. A small triangle marks where Crashlytics thinks the cause is. **Copy Stack Trace** copies it, for example for an issue on GitHub.
- **Keys:** the values that the app noted for Crashlytics
- **Logs:** what the app logged before it happened, and the breadcrumbs that Google Analytics saw

To close or mute an issue, or to comment on it, click **Open in Browser**. Tug can't do that.

## Refresh

Tug reads the numbers when you open the window, and when you select something. The title bar says when, such as "Updated 10:42". They don't change by themselves after that. To read them again, click **Refresh**, or press ⌘R while the Firebase window is in front. When you come back to numbers that are more than 5 minutes old, Tug reads them again too.

`firebase` counts the events of a whole time, and not of each day in it. So Tug runs it once for each bar of the chart, at most 4 at the same time. This is why the last 30 days take longer than the last 7. When you select something else or close the window, Tug stops reading.

## When something is missing

Tug says when it couldn't read something. Otherwise, it would look as if there were no crashes.

- **A question mark in the chart:** Tug couldn't read this bar. The line below the chart says why.
- **Nothing from This App:** Crashlytics has none of the events that you chose, and doesn't know if anyone used the app. Maybe nobody did, or the app doesn't report to Crashlytics.
- **A dash in place of the crash-free users:** Firebase doesn't know how many people used the app.
- **Can't Read the Crashes,** the first time in a project: when `firebase` just turned on the API, Google can take a few minutes until it works. Then click **Try Again**.
- **The caller does not have permission:** your Google account can't read the crashes of this project. Ask someone who manages the project for access to Crashlytics.
- **(no symbol)** in a stack trace: Crashlytics doesn't have the symbols of this version, so it can't name the function.

Google only estimates how many users and sessions there are, so small differences are normal.
