# Calendar

Calendar shows the events of your Mac's Calendar app in Tug, next to events that are only in Tug. You can set [reminders](#reminders-of-an-event) before and after each event, and run [actions](#run-an-action) on it. Tug never changes anything in the Calendar app.

Tug doesn't need your GitHub login for this, so it works even when `gh` isn't logged in.

## Let Tug see your events

Tug can show the events of all accounts that you have in the Calendar app, such as iCloud, Google or Exchange. For that, macOS has to allow it:

1. Open the Calendar window, and click **Allow Access…**. The widget [Next Events](dashboard.md#next-events) has this button too.
2. macOS asks whether Tug may have full access to your calendar. Allow it.

macOS has no access for reading only. So it also says that Tug could change your events, but Tug never does.

- **If you refused it,** macOS doesn't ask again. Click **Open System Settings**, and give Tug full access under **Privacy & Security > Calendars**. When you come back, Tug shows your events.
- **If there is no button,** this Mac doesn't allow it. That can be so on a Mac of your company.
- **If you built Tug yourself,** macOS can ask again after a new build.

Events that are only in Tug need no access.

## The Calendar window

Open it with **Calendar** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘C, or with **Calendar > Show Calendar** in the menu bar. On the left are a small month and the [list](#the-list). On the right is the [event](#an-event) that you select.

### The month

When you open the window, today is chosen. Click another day to choose it. **‹** and **›** go to the month before and after, and **Today** goes back to today. So does **Calendar > Go to Today** in the menu bar.

Below each day, a dot stands for a calendar with an event on that day, in the color that it has in the Calendar app. There is room for 4 of them. A ring stands for events that are only in Tug, and a gray dot for [reminders](#show-reminders-in-the-calendar).

### The list

The list starts at the chosen day and covers 60 days. The chosen day always shows, and the others only when they have an event or a [reminder](#show-reminders-in-the-calendar). To see more, choose a later day.

In each day, events that last all day come first, and the rest by time. A row shows when the event starts, its title, until when it lasts, and its calendar. An alarm clock means that the event [has a reminder](reminders.md#see-your-reminders). An event over several days has a row on each of them.

Events that were cancelled, and those that you declined, don't show.

The widget [Next Events](dashboard.md#next-events) on the dashboard shows what comes next.

### An event

Select a row to see the event on the right: its title, when it is, its calendar, its place, its reminders and its notes. Choosing another day doesn't change the right side. Tug doesn't show who is invited.

When the event is gone from the Calendar app, nothing is selected anymore.

### Choose the calendars

Click **Calendars** at the top to choose what shows: each calendar, by account, and the events that are only in Tug. The button is filled while something is hidden. This changes what the Calendar window and the widget [Next Events](dashboard.md#next-events) show, and nothing in the Calendar app. Tug remembers it.

At first, all calendars show, and later the new ones too. macOS doesn't tell Tug which ones you ticked in the Calendar app.

### Show reminders in the calendar

The window also shows all [reminders](reminders.md) of Tug, each on the day when it comes or came. These can also be reminders of a PR, a note or anything else. To hide or show them, click the alarm clock at the top, or choose **Calendar > Show Reminders**. Tug remembers your choice. It changes only this window: hidden reminders still come.

- Select a reminder of an event to see the event on the right. For any other reminder, the right side says what it is about, and **Show** takes you there. A double-click does the same.
- An orange alarm clock marks a reminder that went off and that you haven't seen yet.
- On the days of an event, its own reminders have no rows. There, the alarm clock in the row of the event stands for them.
- The reminders of events that you hid don't show either.

## Reminders of an event

An event has no reminder until you add one. It can have as many as you like, before and after it: for example one 10 minutes before a call, and one a month after the dentist.

- To add one, select the event, click **Add Reminder**, and choose a time. Or right-click the event, also [on the dashboard](dashboard.md#next-events), and choose **Remind Me**. For an event that is only in Tug, you can also do it while you [make or change it](#events-that-are-only-in-tug).
- To delete one, click the trash next to it on the right.

| Time | When the reminder comes |
| --- | --- |
| **When It Starts**, **10 Minutes Before**, **1 Hour Before** | Exactly then |
| **1 Day Before**, **1 Week Before** | On that day, at the time when the event starts |
| **1 Day After**, **1 Week After**, **1 Month After** | On that day at 9:00, counted from the last day of the event |
| **Custom…** | 0 to 999 minutes, hours, days, weeks or months, before the start or after the end |

An event that lasts all day counts as if it started and ended at 9:00. It has **On the Day** in place of the minutes and hours, or **On the First Day** when it lasts several days.

You can't choose a time that is already over. If it passes before you save, Tug says that it can't set the reminder. When an event repeats, a reminder is only for the day that you selected.

When the reminder comes, macOS shows a [notification](reminders.md#when-a-reminder-goes-off). The [panel](reminders.md#the-reminders-panel) with all your reminders has those of events too. There you can also change them.

### When an event changes

Its reminders go along with it. For an event of the Calendar app, Tug has to be open for that, but the Calendar window doesn't.

| What happened | What becomes of its reminders |
| --- | --- |
| It is at another time, or in another calendar | They move with it. One that went off comes again if its new time is still to come. |
| It is sooner, and the new time of a reminder is already over | The reminder comes at once. If the event has started already, it goes to the [history](reminders.md#the-reminders-panel) without a notification, and is unread there. |
| It is deleted or cancelled, or you decline it, before it starts | They don't come, and say **Not in Calendar anymore**. When the event comes back, they come again. If it isn't back about an hour after it should have started, Tug deletes them. |
| It is deleted after it started | They stay, and come. Some accounts delete old events by themselves. |
| Its whole calendar is gone, or Tug may not see your events anymore | They stay, and come at the time that Tug knew last. |

In another time zone, the reminders that come at 9:00, such as **1 Month After**, come at 9:00 there.

## Run an action

Click **Run Action** on the right, or right-click an event and choose **Run Action**, to run one of your [actions](actions.md) on it. For example, ask Claude Code to prepare a meeting from its notes.

## Events that are only in Tug

These never show in the Calendar app, so not on your iPhone either.

- To make one, click **+**, or choose **Calendar > New Event…**. It is on the chosen day and takes an hour, until you change that. With **All day**, it lasts one or more whole days. Without a title, its name is "New Event". It can also be in the past, for example to be reminded of it a month later.
- To change one, select it and click **Edit…**, or right-click its row. When you move it, its [reminders](#reminders-of-an-event) move too: the list says when each one comes. One that is **already over** goes to the history when you save, and is unread there if its time passed while you made the change.
- To delete one, select it and click **Delete…**, or right-click its row. Tug asks first. Its reminders go too.

After you make or change an event, the window goes to it. When you hid the events that are only in Tug, they show again.

They are in [Tug's folder](data-folder.md). A deleted event stays in its older versions. If Tug [can't read](your-data.md#what-tug-cant-read) one of these events, the window says so below the list. Its reminders still come.

## Refresh

macOS tells Tug when something changes in the Calendar app, so a change shows after about a second. Tug also reads the events again when you come back to it.

New events from the internet, such as an invitation, come when your Mac syncs its accounts. To ask for that now, press ⌘R while the Calendar window is in front.

While the window is closed, Tug still reads your events for the widget [Next Events](dashboard.md#refresh). It also reads them if one of them has a reminder, so that the reminder can [go along with it](#when-an-event-changes).

## What Tug can't do

- **Change events of the Calendar app:** open that app to change them, or to answer an invitation.
- **Repeat an event that is only in Tug:** make one for each day. Events of the Calendar app that repeat show on all their days.
