# Emulators

Emulators shows the Android emulators and the iOS simulators of your Mac in one list, and which of them run. You can start and stop them, take screenshots, and record videos.

Tug doesn't need your GitHub login for this, so it works even when `gh` isn't logged in.

## What you need

One of these is enough:

- **For Android emulators:** [Android Studio](https://developer.android.com/studio), and an emulator that you made in its Device Manager.
- **For iOS simulators:** [Xcode](https://apps.apple.com/app/xcode/id497799835), and a simulator from its **Settings > Components**. The Command Line Tools alone have no simulators.

Tug finds the Android tools in `~/Library/Android/sdk`, where Android Studio puts them. It finds Xcode where `xcode-select` points, or in your Applications folder.

If your Android SDK is in another folder, set `ANDROID_HOME` to that folder. An app opened from the Finder doesn't get the variables of your shell. So quit Tug, and open it from Terminal, such as with `open -a Tug`.

If neither is there, Tug shows where to get them. It looks again when you come back to it, or when you click **Check Again**. If only one is missing, a line at the end of the list says so.

## The Emulators window

Open it with **Emulators** in the toolbar of the [dashboard](dashboard.md), with ⇧⌘E, or with **Emulators > Show Emulators** in the menu bar. On the left is the list of your devices. In Tug, a device is an emulator or a simulator. On the right is the [device](#a-device) that you select.

### The list

- **All Captures** has every screenshot and video that you took. It shows once you took the first one.
- **Running** has the devices that start, run or stop, also those that you started somewhere else.
- **Android**, and the groups for Apple's systems, such as **iOS 27.2**, have the devices that are off.

To find a device, type a part of its name or of its system in the search field. For example, "ipad 26" finds the iPads with iOS 26.

Phones that are plugged in don't show, and neither do simulators whose system you removed from Xcode. To make, change or delete a device, use Android Studio or Xcode.

### A device

On the right are the state of the device, its buttons, its [captures](#captures), and a picture of its screen. The picture isn't live. The time under it says when Tug took it. Tug takes a new one when:

- you select the device
- the device has started
- you come back to the window
- you click **Refresh**

Tug doesn't save these pictures. To keep one, take a [screenshot](#screenshots-and-videos).

An iPhone Duo has two screens. Choose the outer or the inner one above the picture. Your choice also counts for screenshots and videos. The screen that is off is black, and only Device Hub can open and close the phone.

## Start and stop

Click **Start** or **Stop** on the right, or right-click the device in the list. The widget [Devices](dashboard.md#devices) has these buttons too. A start can take half a minute. You can start several devices at the same time.

- An Android emulator opens its own window.
- A simulator shows in Device Hub, the app of Xcode for simulators, and Tug opens it. Before Xcode 27, the app is Simulator.

**Stop** also works for a device that you started somewhere else. Tug doesn't ask first. Your devices keep running when you close the window, and when you quit Tug.

If a start or a stop fails, Tug says why below the buttons. In the list, the device has a red triangle until you have seen the reason and select something else.

## Screenshots and videos

While a device runs, you can use these buttons, also in its right-click menu:

- **Screenshot**, or ⌘S, saves what the screen shows now, as a PNG in full size.
- **Record**, or ⇧⌘S, starts a video. **Stop Recording**, or ⇧⌘S again, ends and saves it. Videos have no sound.

You can record several devices at the same time, and take screenshots meanwhile.

A recording goes on when you close the window. Until it ends, **Emulators** in the toolbar of the dashboard is red. Tug also ends and saves a video when:

- **you click Stop.** If Tug can't save the video, the device stays on, and Tug says why. Click **Stop** again to stop it anyway.
- **you quit Tug.** This can take some seconds. If a video isn't saved after 30 seconds, or can't be saved, Tug stays open and says so. Quit again to quit anyway.
- **an emulator with a system before Android 14 has recorded for 3 minutes.** Android doesn't record longer there.
- **a simulator goes off or starts again,** such as when you stop it in Xcode. The video ends there, and Tug saves it up to that point. After a restart, Tug says so.

An Android emulator keeps its video until Tug has copied it. So if you close its window while it records, the video is lost. Use **Stop** in Tug instead.

## Captures

A capture is a screenshot or a video. Captures are files in the folder `Tug` in your Documents folder. Tug makes this folder when you take the first one, if [your data](data-folder.md) isn't in it already.

If you didn't allow it before, macOS can ask then if Tug may use your Documents folder. Tug takes and records nothing before you allow it. If you didn't, Tug says so. Click **Open System Settings**, allow it for Tug, and try again.

**Its Captures** on the right has those of the device, and **All Captures** in the list has all of them, the newest first. The name of the file says which device it shows, and when, such as `iPhone 18 Pro (iOS 27.2) 2026-12-25 at 21.41.07.png`. Two devices with the same name and system share their captures.

Double-click a capture to open it. You can also drag it into another app, such as a PR in your browser. Or right-click it and choose:

- **Open**
- **Copy**, to paste it as a file. You can also paste a screenshot as a picture, where an app takes pictures.
- **Make a Note**, to make a [note](notes.md) with a copy of it. The Notes window opens. For a large video, Tug asks [where to keep it](data-folder.md#large-attachments).
- **Show in Finder**
- **Move to Trash**, or press Delete after a click on the capture. Tug doesn't ask first, because you can take it back out of the Trash.

You can also change the files in Finder, and the window follows. When you rename a capture, it shows only under **All Captures**. If you only add a space and some words at the end of its name, it stays with its device. Other pictures and videos that you put in the folder show under **All Captures** too.

## Refresh

While you can see the window, Tug looks every 5 seconds which devices run and what is in the folder. So a device that you start or stop somewhere else shows soon. To look now, click **Refresh**, or press ⌘R while the Emulators window is in front.

While you can't see the window, Tug looks only when a device records. For the widget [Devices](dashboard.md#devices), it also looks every minute which devices run, as long as you can see the dashboard.

If Tug can't read your devices, a red bar at the bottom of the list says why, and what Tug read before stays.

To read Android emulators, Tug starts the server of `adb` when it isn't running. If you have Android Studio, this happens soon after Tug starts, because the dashboard shows your devices too. The server goes on when you quit Tug, as it does with Android Studio.

## When something goes wrong

- **There is no picture of a simulator:** on a busy Mac, Xcode's tool can take half a minute for one, or not answer at all. Click **Try Again**.
- **An Android emulator doesn't answer:** on a busy Mac, it can be silent for a while, above all when it starts. Tug waits for about half a minute, and then says that it took too long or is offline. Try again a little later.
- **Tug couldn't move a video to Documents/Tug:** the video is complete, but still in a temporary folder. If you can, do something about the reason, and click **Try Again**. Or click **Show in Finder**, and move the video to a place of your own.
- **Tug couldn't copy a video from an emulator:** the video is complete, but still on the emulator. Do something about the reason, such as a full disk, and click **Try Again**. When the emulator stops, or when you quit Tug, the video is lost.
- **macOS can't play a video:** a part of it can be missing. Tug keeps the file in the folder, because another app may be able to play it.
- **A video is gone after Tug crashed:** Tug saves a video when its recording ends, and a crash leaves no time for that.
- **macOS asks for your Documents folder again:** it can do that after each new build of Tug.
