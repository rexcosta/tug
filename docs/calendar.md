# Calendar

Calendar shows the events of your Mac's Calendar app in Tug, next to events that are only in Tug. Tug never changes anything in the Calendar app.

Tug doesn't need your GitHub login for this, so it works even when `gh` isn't logged in.

## Let Tug see your events

Tug can show the events of all accounts that you have in the Calendar app, such as iCloud, Google or Exchange. For that, macOS has to allow it:

1. Open the Calendar window, and click **Allow Access…**.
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

Below each day, a dot stands for a calendar with an event on that day, in the color that it has in the Calendar app. There is room for 4 of them. A ring stands for events that are only in Tug.

### The list

The list starts at the chosen day and covers 60 days. The chosen day always shows, and the others only when they have an event. To see more, choose a later day.

In each day, events that last all day come first, and the rest by time. A row shows when the event starts, its title, until when it lasts, and its calendar. An event over several days has a row on each of them.

Events that were cancelled, and those that you declined, don't show.

### An event

Select a row to see the event on the right: its title, when it is, its calendar, its place and its notes. Choosing another day doesn't change the right side. Tug doesn't show who is invited.

When the event is gone from the Calendar app, nothing is selected anymore.

### Choose the calendars

Click **Calendars** at the top to choose what shows: each calendar, by account, and the events that are only in Tug. The button is filled while something is hidden. This changes only the Calendar window, and Tug remembers it.

At first, all calendars show, and later the new ones too. macOS doesn't tell Tug which ones you ticked in the Calendar app.

## Events that are only in Tug

These never show in the Calendar app, so not on your iPhone either.

- To make one, click **+**, or choose **Calendar > New Event…**. It is on the chosen day and takes an hour, until you change that. With **All day**, it lasts one or more whole days. Without a title, its name is "New Event".
- To change one, select it and click **Edit…**, or right-click its row.
- To delete one, select it and click **Delete…**, or right-click its row. Tug asks first.

After you make or change an event, the window goes to it. When you hid the events that are only in Tug, they show again.

They are in [Tug's folder](data-folder.md). A deleted event stays in its older versions.

## Refresh

macOS tells Tug when something changes in the Calendar app, so a change shows after about a second. Tug also reads the events again when you come back to it.

New events from the internet, such as an invitation, come when your Mac syncs its accounts. To ask for that now, press ⌘R while the Calendar window is in front.

Closing the window ends this. While it is closed, Tug doesn't read your events.

## What Tug can't do

- **Change events of the Calendar app:** open that app to change them, or to answer an invitation.
- **Repeat an event that is only in Tug:** make one for each day. Events of the Calendar app that repeat show on all their days.
