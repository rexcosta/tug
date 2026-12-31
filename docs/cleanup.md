# Cleanup

Cleanup finds the disk space that your dev tools leave behind, such as build folders, caches and old logs, and deletes what you choose. Tug looks only where you allow it, and never cleans by itself.

Cleanup doesn't use your GitHub login, so it works even when `gh` isn't logged in.

## Choose what Tug may clean

At first, Tug may look nowhere. To change that, choose **Cleanup > Choose What Tug May Clean…** in the menu bar, or press ⌘, (comma). Then:

- **Your Projects:** click **Add Folder…** and choose the folders that have your projects. In them, up to 6 folders deep, Tug looks for what your tools build and download there, such as `.build`, `Pods` and `node_modules`. It doesn't look for projects in hidden folders, in folders such as `vendor` and `tmp`, or behind links. If you have a project there, add its own folder too.
- **Tools:** turn on the tools whose caches, logs and other files Tug may clean. This is only for what a tool keeps outside your projects. For its folders in your projects, such as `node_modules`, add the project folders.

Allowing something covers both, looking and deleting. Open a row to see the places it stands for before you turn it on. dev-sweep, the part of Tug that finds and cleans them, has the [full list](https://github.com/rexcosta/dev-sweep#what-it-watches).

When Docker or Xcode is on, Tug also runs `docker` or `xcrun simctl`, because only these know what can go.

Tug doesn't take your home folder, a folder that holds it, or your Library, because that would allow almost everything.

## The Cleanup window

Open it with **Cleanup** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘K, or with **Cleanup > Show Cleanup** in the menu bar. It lists what Tug found, the largest first, in three groups:

| Group | What is in it | Ticked at first |
| --- | --- | --- |
| **Safe to clean** | What your tools make again at little cost, such as build folders, and old logs | Yes |
| **Costs a download or a slow build** | What comes back too, but takes time, such as the caches of Gradle and `node_modules` | No |
| **Only shown, you remove it yourself** | What you might never get back, such as Xcode archives, databases and stopped Docker containers. Tug never deletes these. Most of their notes say how you can. | It has no ticks |

Most rows have a note that says what this is, and what to know before you delete it. Each row also shows how many folders and files it stands for, and their size. Open a row to see each of them, and when it last changed. To look at one in Finder, right-click it and choose **Show in Finder**.

Tick what you want to delete: a whole row, or single folders in it. For example, keep the build folder of the project that you work on. Your ticks stay until you quit Tug, also when Tug scans again. A tick on a whole row also counts for what Tug finds for it later.

You can't tick the folder that Tug itself runs from, as when you start Tug from Xcode.

## Scan

Tug scans when you open the window. While it is open, Tug also scans when you change what it may clean, and after it deleted something. To scan again, click **Refresh**, or press ⌘R while the Cleanup window is in front.

Closing the window ends its scan. While it is closed, Tug scans only when you click **Scan** or **Scan Again** in the widget [Disk Space](dashboard.md#disk-space). When you then change what Tug may clean, that scan ends. For the same widget, Tug also reads how much of your disk is free. That is only a number from macOS, and no look at your files.

## Delete

1. Click **Clean 12.1 GB…**. Tug lists everything that goes, with the notes, such as "Quit the IDE first", and the commands that it runs.
2. Click **Delete**.

Tug deletes for good: nothing goes to the Trash. Most of it comes back when you need it. Old logs don't.

Tug deletes one thing after the other, and shows how far it is. This goes on when you close the window. Meanwhile, you can't change what Tug may clean.

- **Stop** ends it after the thing that Tug is deleting.
- If you quit Tug, the rest stays, and the folder that it was deleting can be half gone.

Then the window says how much Tug deleted, and what it couldn't delete and why. Of a folder that it couldn't delete, a part can be gone. What Tug couldn't delete is no longer ticked. macOS can take a while to show the free space.

## When Tug can't look

If Tug can't read a folder or ask Docker, it says so at the top of the window. Otherwise, it would look as if there were nothing to clean.

- **Not found:** the folder was moved or deleted, or its disk isn't connected. Click **Choose Again…** to choose where it is now.
- **No permission:** macOS guards Documents, Desktop, Downloads and other disks. Click **Choose Again…** and choose the same folder, or allow Tug in **System Settings > Privacy & Security > Files and Folders**.
- **It's a link, and Tug doesn't follow links:** the folder, or one on the way to it, is only a link, for example because you moved it to another disk. For a project folder, click **Choose Again…** and choose it again: Tug then takes the folder that the link leads to. What a tool keeps behind a link, Tug can't clean.
- **Tug can't ask Docker:** Docker isn't running, for example. Start it, and refresh. Or it works with another machine, because of its context or `DOCKER_HOST`. Tug cleans only on this Mac.

Tug doesn't notice two things:

- If there is a locked folder deep inside something that Tug measures, the size is too small.
- If `xcrun simctl` doesn't work, the simulators for removed iOS versions are missing from the list. This is so when `xcode-select -p` in Terminal shows the Command Line Tools and not Xcode.
