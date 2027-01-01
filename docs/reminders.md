# Reminders

A reminder is a Mac notification that tells you to look at a PR, a repository, a [note](notes.md), a [news item](news.md) or a [work item in Jira](jira.md) later. It can also tell you about an [event](calendar.md#reminders-of-an-event), before or after it. Reminders come even when Tug is closed.

## Set a reminder

Choose **Remind Me** in one of these places:

- the right-click menu of a PR or a repository
- the details of a PR
- the **GitHub** menu in the menu bar, while the GitHub window is in front: **Remind Me About This PR** or **Remind Me About This Repository**, for the ones you selected
- a note in the Notes window, or in [Quick Note](dashboard.md#quick-note) on the dashboard: see [Notes](notes.md#reminders)
- an item in the News window: see [News](news.md#what-you-can-do-with-an-item)
- a work item in the Jira window: see [Jira](jira.md#what-you-can-do-with-a-work-item)
- an event in the Calendar window. Events have other times than those below, such as **1 Hour Before** and **1 Month After**: see [Reminders of an event](calendar.md#reminders-of-an-event).

Then choose a time:

- **In 30 Minutes**, **In 1 Hour** or **In 3 Hours**
- **Tomorrow at 9:00**
- **In 3 Days**
- **Custom…**: after a number of minutes, hours or days, from 1 to 999, or on a date and at a time you choose

Each PR, repository, note, news item or work item has one reminder to come at most, so a new time replaces the old one. To delete a reminder, open **Remind Me** again and choose **Delete Reminder for** followed by its time. Only an event can have several reminders to come, and there **Remind Me** adds one more.

The first time, macOS asks whether Tug may send notifications. If you said no, Tug says that reminders need notifications, with a button that opens System Settings. Turn on notifications for Tug there, in **Notifications**, and set the reminder again.

## See your reminders

- An alarm clock next to a PR, a repository, a note, a news item, a work item or an event means that it has a reminder. The alarm clock is orange when the reminder went off and you haven't seen it yet. Hold the pointer over it to see the time.
- The details of a PR or a work item say when its reminder goes off, or went off. An event lists all of its reminders.
- The widget [Today's Reminders](dashboard.md#todays-reminders) on the dashboard shows the reminders that went off and that you haven't seen, and those that are still to come today.
- The Calendar window shows [each reminder on its day](calendar.md#show-reminders-in-the-calendar).
- The alarm clock in the toolbar of the [dashboard](dashboard.md) opens the [panel](#the-reminders-panel) with all your reminders. When reminders went off that you haven't seen, it is orange and shows how many.

## When a reminder goes off

macOS shows a notification, such as **Look at app-ios #1831** with the title of the PR. You can:

- click it to see the PR or the repository in the GitHub window. Tug opens if it isn't open.
- choose **Open in Browser** to see it on GitHub.
- choose **Remind Me in 1 Hour**.

If the PR was merged or closed, or the repository was archived or renamed, Tug says that it can't find it, and offers to open it in the browser.

The notification of a note says **Look at** and the title of the note. If you change the title after you set the reminder, the notification says the new one. It has no **Open in Browser**: click it to see the note in the Notes window.

The notification of a news item says **Look at** and the title of the item. Click it to open the page in your browser.

The notification of a work item says **Look at** and its key, such as **Look at TEAM-431**, with its title. It has the same buttons as that of a PR. Click it to see the work item in the Jira window, also when it is no longer in your lists.

The notification of an event has the title of the event. It says when the event is, such as **Starts in 10 minutes, at 16:00**, or when it was, such as **You did this a month ago, on 14 January**. It has no **Open in Browser**: click it to see the event in the Calendar window.

## The reminders panel

Click the alarm clock in the toolbar of the dashboard. The panel has two tabs.

**Upcoming** lists the reminders to come, the soonest first. Click one to see its PR, repository, note, work item or event, or to open the page of a news item in your browser. **Change** gives it another time, and **Delete** removes it. One that says **Not in Calendar anymore** doesn't come, unless [its event comes back](calendar.md#when-an-event-changes).

**History** lists the reminders that went off in the last 90 days, the newest first.

- A reminder that went off is unread until you open the history, click its notification, or click it on the [dashboard](dashboard.md#todays-reminders). A dot marks the unread ones, and the toolbar counts them. While you have unread ones, the panel opens on the history.
- Right-click a reminder and choose **Mark as Unread**, or **Mark as Read** if it is unread.
- **Remind Again** gives a reminder a new time, and moves it back to **Upcoming**.
- **Clear History** deletes the history.

The reminders you have read also leave Notification Center.

If Tug can't read a reminder in its [file](your-data.md), the panel says so at the bottom. That can happen when a newer Tug made the reminder, or when someone changed the file. Such a reminder doesn't come, but Tug leaves it as it is in the file, so a newer Tug can still use it.

## How many reminders

You can have as many reminders as you like, but macOS lets an app have only 64 notifications waiting at once. Tug gives macOS the next 64, and adds more while it is open. So if you have more than 64 reminders, open Tug now and then.
