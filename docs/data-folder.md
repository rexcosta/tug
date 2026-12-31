# The data folder

Tug keeps your notes, reminders, actions, news sources and what you chose in its windows as files in one folder. You choose where it is. With git on your Mac, Tug also keeps older versions of these files.

## Choose the folder

The first time, each window of Tug asks where to keep your data:

- Click **Use This Folder** to use `~/Documents/Tug`.
- Click **Choose Another Folder…** to use another one. Tug uses an empty folder as it is. In a folder with other files, it makes a folder named `Tug`.

macOS can ask then if Tug may use the folder. Allow it.

If you used an older Tug, your data moves there from `~/Library/Application Support/Tug`. Tug copies it, compares the copy with the original, and only then puts the original in the Trash. If Tug stops in the middle, choose the same folder again, and Tug goes on. If your older Tug changed the original after the copy, the original stays where it is.

When the folder already has data of Tug, Tug says when it was last changed, and asks before it uses it.

So far, Tug has no command to move the folder later. To do it yourself, quit Tug and move the folder. At the next start, click **Choose Another Folder…** and choose it.

## What is in it

- `Data`: your data. [Your data](your-data.md#what-tug-keeps-on-your-mac) lists the files.
- `Large Files`: the attachments over 10 MB. A small text file in the note says which one belongs to it. They have no older versions.

The screenshots and videos of [Emulators](emulators.md#captures) are always in `~/Documents/Tug`, so they can be next to these two.

You can read the files with any app, but change them only while Tug is closed.

## Older versions

Tug makes a version about 10 seconds after your last change, during long work every 5 minutes, and when you quit. For this it needs git 2.32 or later, which comes with Xcode and its Command Line Tools. Without git, Tug saves your data all the same, but keeps no older versions.

The versions are in `~/Library/Application Support/Tug/History`, and so only on this Mac. They are no backup for a broken disk: for that, use Time Machine or another backup of the whole Mac.

**What you delete stays in the older versions.** This is so for a deleted note, its attachments, and also a password that was in it.

### Get a deleted note back

Tug can't show the older versions yet, but Terminal can:

1. Quit Tug.
2. Open Terminal, and find the ID of your folder. If your folder is another one, use its path.

   ```sh
   cd ~/Documents/Tug/Data
   cat tug.json
   ```

3. Tell git where the older versions are. This counts until you close the Terminal window.

   ```sh
   export GIT_DIR="$HOME/Library/Application Support/Tug/History/<ID of the folder>.git" GIT_WORK_TREE="$PWD"
   ```

4. List the versions in which notes changed:

   ```sh
   git log --oneline -- Notes
   ```

5. Find the version that says "1 note deleted", and see which note it was. Its ID is the long name after `Notes/`.

   ```sh
   git show --name-status <version>
   ```

6. Bring the note back from the version before it, which is what `~1` means:

   ```sh
   git restore --source=<version>~1 -- Notes/<ID of the note>
   ```

7. Close the Terminal window, and open Tug. The note's reminder doesn't come back.

If the note isn't in any version, look in the Trash: Tug puts it there when git doesn't have it.

## Another Mac, and iCloud

- **A new Mac:** copy the whole folder to it, and choose it at the first start of Tug there. The older versions stay on the old Mac.
- **iCloud:** Tug sends nothing to iCloud itself. But if iCloud Drive syncs your Documents folder, it also has your data, without the older versions.
- **Use the folder on one Mac at a time.** Tug doesn't notice when another Mac changes the files, and saves over them.

## When Tug can't use the folder

Tug doesn't start without your data, because it could save over it later. The windows say what is wrong:

| What Tug says | What you can do |
| --- | --- |
| **Tug Can't Find Your Data** | Connect the disk, or put the folder back where it was, and click **Try Again**. If you moved it, click **Choose Another Folder…**. If it is gone, click **Put It Back**: Tug makes it anew from the newest version. Attachments over 10 MB aren't in the versions. If `Large Files` is in the Trash, put it back yourself. |
| **Tug Can't Use Your Folder** | Click **Open System Settings**, allow the folder for Tug, and click **Try Again**. |
| **Another Tug Is Open** | Quit the other one, and click **Try Again**. |
| **Your Data May Not Be Complete** | Tug's file `tug.json` is missing, so someone may have deleted more. **Put It Back** brings the newest version back, and keeps what is there now in a folder named `Data (replaced …)`. If nothing is missing, click **Use It As It Is**. |
| **Your Data Needs a Newer Tug** | A newer Tug changed the data. Install that one, or choose another folder. |
| **Tug Can't Use This Folder** | It has a folder named `Data` or `Large Files` that isn't Tug's. Choose another one. |
| **Start Without Your Data?** | Tug can't use your data now, and the folder that you chose has none. **Start Empty** begins anew there. Your data stays where it is. |
| **Can't Open Your Data** | Tug says the reason. If you can, do something about it, and click **Try Again**. |

If a disk with your data is broken or lost, the older versions of your notes and other files are still on this Mac, in `~/Library/Application Support/Tug/History`. So far, only git can get them out of there. **Start Empty** doesn't delete them.

If the disk with the folder goes away while Tug is open, every window says so at the bottom. What you write stays in Tug, and Tug saves it when the disk is back.
