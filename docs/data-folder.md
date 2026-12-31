# The data folder

Tug keeps your notes, reminders, actions, news sources, the events that are only in Tug and what you chose in its windows as files in one folder. You choose where it is. With git on your Mac, Tug also keeps older versions of these files.

## Choose the folder

The first time, each window of Tug asks where to keep your data:

- Click **Use This Folder** to use `~/Documents/Tug`.
- Click **Choose Another Folder…** to use another one. Tug uses an empty folder as it is. In a folder with other files, it makes a folder named `Tug`.

macOS can ask then if Tug may use the folder. Allow it.

If you used an older Tug, your data moves there from `~/Library/Application Support/Tug`. Tug copies it, compares the copy with the original, and only then puts the original in the Trash. If Tug stops in the middle, choose the same folder again, and Tug goes on. If your older Tug changed the original after the copy, the original stays where it is.

When the folder already has data of Tug, Tug says when it was last changed, and asks before it uses it.

### Change the folder later

1. Choose **Tug > Settings…**, click **Data**, and then **Change…**.
2. Choose a folder. Tug asks first:
   - If the folder has no data of Tug, Tug moves yours there.
   - If it has data of Tug, Tug uses that data from then on, and yours stays where it is.

Tug then quits, and opens again by itself. When it moves your data, it copies it, compares the copy with the original, and only then puts the original in the Trash. Other files in the old folder stay, such as your screenshots. The older versions stay on this Mac, and go on. If something goes wrong, Tug opens with your data in its old place, and says why. If the original can't go to the Trash, such as on some disks in a network, Tug says so. You can delete it yourself then.

## What is in it

- `Data`: your data. [Your data](your-data.md#what-tug-keeps-on-your-mac) lists the files.
- `Large Files`: [large attachments](#large-attachments). A small text file in the note says which one belongs to it. They have no older versions.

The screenshots and videos of [Emulators](emulators.md#captures) are always in `~/Documents/Tug`, so they can be next to these two.

You can read the files with any app, but change them only while Tug is closed.

## Large attachments

When you attach a file over 10 MB, Tug asks where to keep it:

- **Keep in Large Files:** The file takes up its size once. If you change it, there is no older version of it.
- **Keep in Git:** Tug keeps its older versions too. That takes its size a second time, and again with each change.

In both cases, the file comes back with its note when you go back to an older version. For several files, Tug asks once. Tick **Don't ask again** to use your answer from then on.

In **Settings > Data**, you choose which size counts as large, and whether Tug asks. This counts for files that you attach from then on. The choice is in the data folder, so it comes along to another Mac.

Files over 100 MB always go to `Large Files`. So do large files when your Mac has no git.

## Older versions

Tug makes a version about 10 seconds after your last change, during long work every 5 minutes, and when you quit. For this it needs git 2.32 or later, which comes with Xcode and its Command Line Tools. Without git, Tug saves your data all the same, but keeps no older versions.

The versions are in `~/Library/Application Support/Tug/History`, and so only on this Mac. They are no backup for a broken disk: for that, use Time Machine or another backup of the whole Mac.

To see them, choose **Tug > Settings…** and click **Data**. The list says when each version was made, and what changed. The newest one is what you had when the list was read. Tug reads it again when you come back to the Settings window.

**What you delete stays in the older versions.** This is so for a deleted note, its attachments, and also a password that was in it. To get rid of it, see [Delete the older versions](#delete-the-older-versions).

### Get a deleted note back

1. In **Settings > Data**, select the version that says "1 note deleted", or any version before it that still had the note.
2. Click **Bring Back Notes…**. Tug shows the notes of that version, and of the one before it, that aren't there now.
3. Tick the ones that you want, and click **Bring Back**.

The notes come back with their attachments, and everything else stays as it is. If a large attachment isn't in `Large Files` anymore, the note comes back without it, and Tug says so. Their reminders don't come back.

If the note isn't in any version, look in the Trash: Tug puts it there when git doesn't have it.

### Go back with everything

1. In **Settings > Data**, select a version.
2. Click **Go Back…**, and then **Go Back**. Tug quits, and opens again by itself.

Everything in the folder is then as it was: notes, reminders, actions, news, the events that are only in Tug and what you chose. So a reminder that you have deleted since then is there again. What you had before you went back stays in the list, so you can also go forward again. What Cleanup may delete doesn't change.

If going back doesn't work, or Tug is stopped in the middle, Tug opens with the data that you had, and says so at the bottom of its windows.

### Delete the older versions

In **Settings > Data**, click **Delete Older Versions…**, for example to get rid of a password or to free space. Your data of now stays, but you can't go back anymore, and deleted notes are gone for good. Large attachments that no note has anymore go to the Trash. Backups of your Mac, such as Time Machine, can still have all of it.

### Use git yourself

The older versions are a normal git repository. Quit Tug first. The ID of your folder is in `Data/tug.json`.

```sh
cd ~/Documents/Tug/Data
export GIT_DIR="$HOME/Library/Application Support/Tug/History/<ID of the folder>.git" GIT_WORK_TREE="$PWD"
git log --oneline
```

## Another Mac, and iCloud

- **A new Mac:** copy the whole folder to it, and choose it at the first start of Tug there. The older versions stay on the old Mac.
- **iCloud:** Tug sends nothing to iCloud itself. But if iCloud Drive syncs your Documents folder, it also has your data, without the older versions.
- **Use the folder on one Mac at a time.** Tug doesn't notice when another Mac changes the files, and saves over them.

## When Tug can't use the folder

Tug doesn't start without your data, because it could save over it later. The windows say what is wrong:

| What Tug says | What you can do |
| --- | --- |
| **Tug Can't Find Your Data** | Connect the disk, or put the folder back where it was, and click **Try Again**. If you moved it, click **Choose Another Folder…**. If it is gone, click **Put It Back**: Tug makes it anew from the newest version. Attachments in `Large Files` aren't in the versions. If `Large Files` is in the Trash, put it back yourself. |
| **Tug Can't Use Your Folder** | Click **Open System Settings**, allow the folder for Tug, and click **Try Again**. |
| **Another Tug Is Open** | Quit the other one, and click **Try Again**. |
| **Your Data May Not Be Complete** | Tug's file `tug.json` is missing, so someone may have deleted more. **Put It Back** brings the newest version back, and keeps what is there now in a folder named `Data (replaced …)`. If nothing is missing, click **Use It As It Is**. |
| **Your Data Needs a Newer Tug** | A newer Tug has used this folder. It can keep things there that an older one doesn't know and would lose, such as the reminders of events. So the older one leaves the folder alone. Install the newer one, or choose another folder. |
| **Tug Can't Use This Folder** | It has a folder named `Data` or `Large Files` that isn't Tug's. Choose another one. |
| **Start Without Your Data?** | Tug can't use your data now, and the folder that you chose has none. **Start Empty** begins anew there. Your data stays where it is. If it is lost, **Put It Back** puts its newest version there. |
| **Can't Open Your Data** | Tug says the reason. If you can, do something about it, and click **Try Again**. |

If a disk with your data is broken or lost, the older versions of your notes and other files are still on this Mac, in `~/Library/Application Support/Tug/History`. To use them, click **Choose Another Folder…**, choose an empty folder, and click **Put It Back**: Tug puts the newest version there. **Start Empty** doesn't delete them.

If the disk with the folder goes away while Tug is open, every window says so at the bottom. What you write stays in Tug, and Tug saves it when the disk is back.
