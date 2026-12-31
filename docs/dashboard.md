# Dashboard

The dashboard is Tug's main window. It has a card for each of its widgets. A widget shows at a glance what is new in one feature, and the window of that feature has the rest.

## The cards

- Click the title of a card to open the window of its feature. Click a row to see it there.
- A card shows as many rows as fit. Below them is how many more there are, such as **7 more**. Click that to open the window.
- **If a widget needs something first,** it says what, with a button that takes you there. When a tool is missing or isn't logged in, the button is **Configure…**, and the window that it opens shows the steps. The widget looks for the tool again when you come back to the dashboard.
- **If a widget can't read its data,** it says why. What it read before stays. If it has read nothing yet, it has **Try Again**.

## Today's Reminders

First come the [reminders](reminders.md) that went off and that you haven't read, from any day, the newest first. They have an orange alarm clock. Below them are those that are still to come today, the soonest first. Each row shows what the reminder is about, and its time.

- Click a reminder to see what it is about. A news item opens in your browser. If the reminder went off, it now [counts as read](reminders.md#the-reminders-panel), and leaves the widget.
- Right-click a reminder that went off and choose **Mark as Read**, or **Remind Again** and a new time.
- Right-click a reminder that is still to come and choose **Change** and a new time, or **Delete**.

It needs no setup. Reminders have no window of their own, so you can't click the title of this card, or the line that says how many more there are. The alarm clock in the toolbar has [all your reminders](reminders.md#the-reminders-panel), also those for other days.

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

## Refresh

To refresh all widgets, click **Refresh** in the toolbar, or press ⌘R while the dashboard is in front. They also refresh by themselves:

- **Today's Reminders** follows your reminders at once.
- **Unread News** follows your news, which Tug reads [every 30 minutes](news.md#refresh), also while you can't see the dashboard.
- **Devices** looks every minute which devices run, while you can see the dashboard. For Android, this starts the [server of `adb`](emulators.md#refresh).
