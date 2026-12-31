# Notes

A note is text that you keep in Tug, with files attached to it, such as screenshots or logs. You can set a [reminder](reminders.md) on a note, so that Tug tells you to look at it later.

## The Notes window

Open it with **Notes** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘N, or with **Notes > Show Notes** in the menu bar.

The list on the left has your notes, the one you changed last at the top. Each row shows the first line of the note and when you last changed it, a paperclip when it has attachments, and an alarm clock when it has a reminder.

- Click **+**, or press ⌘N, to make a note. You can also write one in [Quick Note](dashboard.md#quick-note) on the dashboard, or make one from a [news item](news.md#what-you-can-do-with-an-item), a [work item in Jira](jira.md#what-you-can-do-with-a-work-item), or a [screenshot or video of an emulator](emulators.md#captures).
- Click **−** to delete the selected notes, with their attachments and reminders. Tug asks first. You can [get them back](data-folder.md#get-a-deleted-note-back).
- Right-click a note and choose **Remind Me**, **Export…** or **Delete…**.
- Type in the search field at the top of the list to see only the notes that hold those words.
- To select several notes, ⌘-click or ⇧-click them. ⌘A selects all the notes in the list.

## Write a note

Select a note to see it on the right, and type its text. The first line is its title, in the list and in notifications. The text is plain: it has no fonts or styles.

Tug saves each change as you type. A note that you leave empty, with no text and no attachments, is deleted when you select another note, close the window or quit Tug. While Tug still copies a file into it, it stays, unless you quit. If it had a text before, you can [get it back](data-folder.md#get-a-deleted-note-back) with that text.

What you type in [Quick Note](dashboard.md#quick-note) on the dashboard is a note only after you save it. Until then it stays in its field, also when you close the dashboard. If you quit Tug before you save it, Tug makes a note of it.

## Attachments

To attach files to a note, drag them onto it, or click **Add Files…** and choose them. A file can be of any kind, but you can't attach a folder. For a large file, Tug asks [where to keep it](data-folder.md#large-attachments).

Tug copies each file into the note, so the note keeps it when you move or delete the original.

- The attachments show in the order you added them, each with a small picture of the file or its icon, and its name and size.
- Double-click an attachment to open it in its app. Changes that you make there change the note's copy.
- Right-click an attachment and choose **Open**, or **Remove…** to take it out of the note. Tug asks first. Its copy goes to the [older versions](data-folder.md#older-versions) of your data, or to the Trash if there are none. When nothing else is in the note, all of the note goes there.

## Reminders

Choose **Remind Me** at the top of a note, or in its right-click menu, and then a time. The times are the same as for a PR: see [Set a reminder](reminders.md#set-a-reminder).

A note has one reminder to come at most, as a PR has. When you delete a note, its reminder goes too.

When the reminder goes off, macOS shows a notification with the title of the note. Click it to open the note in Tug, or choose **Remind Me in 1 Hour**. Your reminders of notes also show in the [reminders panel](reminders.md#the-reminders-panel), with those of PRs and repositories.

## Export notes

You can save some of your notes, or all of them, with their attachments, in one zip file.

1. Select the notes in the list, and choose **Export…** in the right-click menu or in the **Notes** menu. With several notes selected, you can also click **Export…** on the right. To export every note, also those that the search hides, choose **Notes > Export All Notes…**.
2. Choose a folder and a name for the zip file, and click **Save**. Tug fills in a name: the title of the note, or "Tug Notes" and the date for several notes, such as "Tug Notes 2026-12-17.zip".

In the zip file, each note is a folder named after its title. The folder holds the text of the note in a text file, its attachments in an `attachments` folder, and `note.json`, a copy of the note in Tug's own format.

Tug makes the zip file while you go on working. If it can't, it says why. If an attachment is missing on your disk, the zip file has everything else, and Tug tells you which file it is without. An export changes nothing in your notes.

## Where notes are kept

Notes and their attachments are in [Tug's folder](data-folder.md), and never go to GitHub. If iCloud Drive syncs your Documents folder and Tug's folder is in there, they go to iCloud too.

When you delete a note, it goes, with its attachments, to the [older versions](data-folder.md#older-versions) of your data. If there are none, it goes to the Trash, in a folder whose name is a long ID. You can [get a deleted note back](data-folder.md#get-a-deleted-note-back) in Tug's settings.

If Tug can't save, such as on a full disk, every window says so at the bottom. What you wrote stays in Tug, and Tug tries again by itself. When you quit before that, it asks first.

Notes don't use GitHub, so they work even when `gh` isn't logged in. If Tug can't read a note, it leaves that note as it is, and the Notes window says how many notes it couldn't read.
