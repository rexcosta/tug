# Dashboard

The dashboard is Tug's main window. It has a card for each of its widgets. A widget shows at a glance what is new in one feature, and the window of that feature has the rest.

## The cards

- Click the title of a card to open the window of its feature. Click a row to see it there. A session of [Claude Code](#claude-sessions) shows in its own app.
- A card shows as many rows as fit. Below them is how many more there are, such as **7 more**. Click that to open the window.
- **If a widget needs something first,** it says what, with a button that takes you there. When a tool is missing or isn't logged in, the button is **Configure…**, and the window that it opens shows the steps. The widget looks for the tool again when you come back to the dashboard.
- **If a widget can't read its data,** it says why. What it read before stays. If it has read nothing yet, it has **Try Again**.

## Claude Sessions

The sessions of [Claude Code](claude-sessions.md) that are open on your Mac. Each row shows the name, the project, and what the session is doing, such as "app-ios · Needs your OK". With the [steps](claude-sessions.md#steps) turned on, it says more, such as "website · Editing theme.css". Those that wait for you come first, with an orange dot. The order and the words are [those of the window](claude-sessions.md#the-list).

- Click a session to go [straight to its tab](claude-sessions.md#show-in-terminal) in Terminal, or to the app in which it runs. When no app shows it, such as in the background, you see it in the Claude Sessions window.
- Right-click a session and choose **Show in Terminal** or **Show Folder in Finder**.

It needs Claude Code: see [What you need](claude-sessions.md#what-you-need).

## Waiting for My Review

The open [PRs](pull-requests.md) in all of GitHub that wait for your review, or for a review by one of your teams. Drafts are left out. Each row shows the title, the repository with the number, the author, and how long the PR has waited, such as "tug #29 · anna · 3 days ago". The PR that has waited longest comes first.

The time counts from the newest request to you. If nobody asked you yourself, it counts from the newest request to a team.

- Click a PR to see it in the GitHub window. That window has only [your account, your organizations and the accounts you added](accounts.md#choose-an-account). A PR from anywhere else, such as an open source project, opens in your browser.
- Right-click a PR to **Open in Browser**, choose **Remind Me**, or **Run Action** on its branch.

It needs `gh` and its login: see [Setup](setup.md#what-you-need).

## My Pull Requests

Your own open PRs in all of GitHub. Each row shows the title, the repository with the number, and one status, which says what the PR needs or what it waits for. It is the first of these that is true: **Draft**, **Has conflicts**, **Checks failed**, **Changes requested**, **Ready to merge**, **Checks running**, **Review required**, **Approved**. When none is true, there is no status.

The PRs that need you come first: those with conflicts, failed checks or requested changes, and those that are ready to merge. Then come the PRs that wait for others, and then the drafts. In each of these groups, the newest PR comes first.

A click and a right-click do the same as in [Waiting for My Review](#waiting-for-my-review), and it needs `gh` too.

## Today's Reminders

First come the [reminders](reminders.md) that went off and that you haven't read, from any day, the newest first. They have an orange alarm clock. Below them are those that are still to come today, the soonest first. The next one always has a row, also when you missed more than fit in the card. Each row shows what the reminder is about, and its time. For an event, it also says which of its reminders it is, such as "1 hour before".

- Click a reminder to see what it is about. A news item opens in your browser. If the reminder went off, it now [counts as read](reminders.md#the-reminders-panel), and leaves the widget.
- Right-click a reminder that went off and choose **Mark as Read**, or **Remind Again** and a new time.
- Right-click a reminder that is still to come and choose **Change** and a new time, or **Delete**.

It needs no setup. Reminders have no window of their own, so you can't click the title of this card, or the line that says how many more there are. The alarm clock in the toolbar has [all your reminders](reminders.md#the-reminders-panel), also those for other days.

## Next Events

What comes next in your [calendar](calendar.md): the events of your Mac's Calendar app and those that are only in Tug, for the next 60 days. Today's events come first. Each row shows the title, when the event is, and its calendar. An event over several days has only one row. When an event is over, it leaves the widget.

Calendars that you [hid in the Calendar window](calendar.md#choose-the-calendars) don't show here either.

- Click an event to see it in the Calendar window.
- Right-click an event and choose **Remind Me** and [a time](calendar.md#reminders-of-an-event), or **Run Action**.

To show the events of the Calendar app, Tug needs your permission. Click **Allow Access…** to [give it](calendar.md#let-tug-see-your-events). Events that are only in Tug show also without it.

## Quick Note

A field for a new [note](notes.md), and your notes below it, the one you changed last at the top. A row shows the same as in the list of the [Notes window](notes.md#the-notes-window).

- Type a note in the field. Return starts a new line, and the first line is the title. To save the note, click **Save Note**, or press ⌘Return. The field is empty then, for the next one. What you don't save [isn't lost](notes.md#write-a-note).
- Click a note to see it in the Notes window.
- Right-click a note and choose **Remind Me**.

## Unread News

The [news](news.md) sources that have items you haven't read. Each row shows how many, and the title and the age of the newest one. The sources with the fewest unread items come first, so that a website that writes all day doesn't hide the others.

- Click a source to see its items in the News window.
- Right-click a source and choose **Mark All as Read**.

It needs at least one source. Click **Add Source…** to [add the first](news.md#add-a-source).

## Devices

The Android emulators and iOS simulators of your Mac, each with its state and its system. Those that run come first, in the order in which they came up. Then come those that are off, the most likely one first: the one that you selected last in the [Emulators window](emulators.md#the-emulators-window), then the simulators by their last start, and then the others as in the list of that window. A device that you start keeps its place until it runs.

- Click **Start** or **Stop** next to a device. Both do the [same as in the window](emulators.md#start-and-stop). A spinner takes the place of the button until the device is done.
- If something goes wrong, such as a start, the device has the same red triangle as in the list of the window. Hold the pointer over the triangle to see why.
- Click a device to see it in the Emulators window.

It needs Android Studio or Xcode. One of them is enough: see [What you need](emulators.md#what-you-need).

## Disk Space

How much of your disk is free. When less than a tenth is, the bar is red, and there is a warning triangle. Below that is what the last scan of [Cleanup](cleanup.md) found: how much is in each of its [groups](cleanup.md#the-cleanup-window), in the same order. If Tug couldn't look everywhere, the widget says so, and the Cleanup window [says where](cleanup.md#when-tug-cant-look).

- Click a group to open the Cleanup window. Only there can you delete something.
- Click **Scan** or **Scan Again** to look for what you can get back. The scan goes on when you close the dashboard. Nothing else in this window starts one, not even **Refresh**.

To scan, Tug has to know where it may look. Click **Choose What Tug May Clean…** to [choose that](cleanup.md#choose-what-tug-may-clean). The free space shows also without it.

## Computer

How much of your Mac's memory is free, and how busy the processor is. Below that is what uses the most memory: apps, simulators, emulators, Docker, and programs such as `node`. So when your Mac gets slow, you see at once what may be the reason. The rows are [those of the Computer window](computer.md#the-list), without **System** and **Other programs**.

When memory gets short, the widget says so, and the bar turns yellow or red, [as in the window](computer.md#this-mac).

- Click a row to see it in the Computer window.

## Refresh

To refresh all widgets, click **Refresh** in the toolbar, or press ⌘R while the dashboard is in front. They also refresh by themselves:

- **Claude Sessions** asks Claude Code every 5 seconds while you can see the dashboard.
- **Waiting for My Review** and **My Pull Requests** read GitHub every 5 minutes while you can see the dashboard. The first one has 50 PRs at most, the oldest, and the other one your 20 newest.
- **Today's Reminders** and **Quick Note** follow your reminders and your notes at once.
- **Next Events** follows the Calendar app, [as the Calendar window does](calendar.md#refresh), also while you can't see the dashboard. While you can see it, Tug also looks every minute which events are over.
- **Unread News** follows your news, which Tug reads [every 30 minutes](news.md#refresh), also while you can't see the dashboard.
- **Devices** looks every minute which devices run, while you can see the dashboard. For Android, this starts the [server of `adb`](emulators.md#refresh).
- **Disk Space** reads how much is free every 5 minutes while you can see the dashboard, and after Tug deleted something in Cleanup.
- **Computer** reads your Mac every 10 seconds while you can see the dashboard. While you can also see the Computer window, it follows [the window](computer.md#refresh).
