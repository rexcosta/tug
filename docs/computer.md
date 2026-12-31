# Computer

Computer shows how busy your Mac is, how much memory and disk are free, and what uses the memory and the processor. An app counts with its helpers, and a simulator or an emulator counts as one thing. So you see what each of them costs, which Activity Monitor doesn't tell you.

Tug needs no login and no other tool for this.

## The Computer window

Open it with **Computer** in the toolbar, with ⌥⌘C, or with **Computer > Show Computer** in the menu bar. On the left is **This Mac**, and under it the list of what uses your Mac. On the right is what belongs to the row that you select. When the window opens, **This Mac** is selected.

The window only shows. Nothing in it changes your Mac.

### This Mac

The first row has three numbers, each with a bar: how busy the processor is, how much memory is free, and how much of the disk is free. While it is selected, the right side has them in large:

- **Processor:** the share of all cores that is busy, and how many cores your Mac has.
- **Memory:** how much is free, and how much of your Mac's memory is in use. The line under it says **Pressure: normal**. When macOS says that memory gets short, the bar turns yellow and the line says **Getting short**. When memory is nearly out, the bar turns red and the line says **Nearly out**. When your Mac uses swap, one more line says how much.
- **Disk:** how much is free on the disk with your home folder, its size and its name. When less than a tenth is free, the bar turns yellow and a line says **Almost full**.

Under them, **Simulators and emulators** has the iOS simulators and Android emulators that run, each with its memory and its share of the processor. Click one to see what is inside it. When none runs, the box says so.

### The list

Each row is something that uses your Mac, with its name and one number. **Sort by** chooses the number and the order: **Memory** or **Processor**. Tug remembers what you chose.

A row is one of these:

- **An app, with its helpers.** Safari counts with the programs that show its web pages, and Xcode with the compilers that it starts. The line under the name says how many processes that is.
- **A program that you started in a shell,** such as `claude` or `node`, under its own name. Programs with the same name are one row. They don't count as Terminal.
- **A simulator or an emulator,** with all the programs inside it.
- **System:** macOS itself.
- **Other programs:** everything that is too small for a row of its own.

A row of its own needs 100 MB of memory or 0.5% of the processor. A row that gets smaller stays for a minute, so that rows don't come and go.

### What's inside a row

Select a row to see its memory and its share of the processor, and under **What's inside** its programs with theirs. They are in the order of the list. Programs with the same name are one line. After 30 lines, one line holds the rest.

Inside **System** are the programs of macOS that Tug can ask about. The kernel isn't one of them, because macOS doesn't list it. Its work counts in the share of **System**.

## What the numbers mean

- **A share of the processor is a share of the whole Mac.** On a Mac with 14 cores, a program that uses one whole core shows 7.1%. Activity Monitor counts one core as 100%, and shows 100% for that program. So here the shares of all rows add up to the number of **This Mac**.
- **The memory of a row** is what Activity Monitor shows as **Memory** for its programs, added up.
- **The memory of the rows doesn't add up to the memory in use.** The number of a program also counts what macOS has compressed, at its full size. So together the rows can have more memory than your Mac has. That is the same in Activity Monitor.
- **The memory in use** is what Activity Monitor calls **Memory Used**. **Free** is the rest of your Mac's memory. That includes what macOS only uses to keep files ready, and gives back at once.
- **The memory of System** is what Activity Monitor calls **Wired Memory**: what macOS itself holds and can't give back. Inside **System**, the memory of a program is what it has in use right now, which is less than Activity Monitor shows for it.
- **Disk** is the number that Finder shows. It also counts what macOS deletes when something needs the room.

## Refresh

While you can see the window, Tug reads your Mac every 2 seconds, and the disk once a minute. It reads at once when you come back to the window, press ⌘R, or click **Refresh**.

While the window is closed, minimised, covered by other windows or on another Space, Tug reads nothing. When you see it again, the shares of the processor show as "–" for half a second: a share needs two readings, and the one from before is too old.

## What Tug reads and keeps

Tug keeps nothing of what it reads here, and sends nothing. See [your data](your-data.md).

- It reads which programs run, with their memory and their processor time.
- While **System** is selected, it runs `ps` every 6 seconds, because only `ps` can read the programs of macOS itself.
- Of a simulator and of an emulator, it reads what the program was started with, to know which device it is. For the name that Android Studio shows for an emulator, it asks the tools of Android once.

## When something goes wrong

- **A number shows as "–":** Tug doesn't know it yet. The shares of the processor come with the second reading, half a second after the first.
- **Refresh failed, at the bottom of the list:** macOS gave no numbers. What Tug read before stays, and it tries again every 2 seconds.
- **Tug can't look inside macOS's own programs:** `ps` didn't answer. The rest of the window works.
- **An emulator has a name such as `Medium_Phone`:** Tug couldn't read the name that Android Studio shows for it.
- **A program that you started in Terminal counts as Terminal:** it left its shell, as a program does that you start with `nohup`. You find its name inside the row of Terminal.
