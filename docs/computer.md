# Computer

Computer shows how busy your Mac is, how much memory and disk are free, and what uses the memory and the processor. An app counts with its helpers, and a simulator or an emulator counts as one thing. So you see what each of them costs, which Activity Monitor doesn't tell you. When your Mac has Docker, you also see its containers.

Tug needs no login and no other tool for this. Only the containers of Docker need the `docker` command: see [Docker](#docker).

## The Computer window

Open it with **Computer** in the toolbar, with ⌥⌘C, or with **Computer > Show Computer** in the menu bar. On the left is **This Mac**, and under it the list of what uses your Mac. On the right is what belongs to the row that you select. When the window opens, **This Mac** is selected. When you open it with a click on a row of the widget [Computer](dashboard.md#computer) on the dashboard, that row is selected.

The window only shows. Nothing in it changes your Mac.

### This Mac

The first row has three numbers, each with a bar: how busy the processor is, how much memory is free, and how much of the disk is free. While it is selected, the right side has them in large:

- **Processor:** the share of all cores that is busy, and how many cores your Mac has.
- **Memory:** how much is free, and how much of your Mac's memory is in use. The line under it says **Pressure: normal**. When macOS says that memory gets short, the bar turns yellow and the line says **Getting short**. When memory is nearly out, the bar turns red and the line says **Nearly out**. When your Mac uses swap, one more line says how much.
- **Disk:** how much is free on the disk with your home folder, its size and its name. When less than a tenth is free, the bar turns red and a line says **Almost full**.

Under them, **Simulators and emulators** has the iOS simulators and Android emulators that run, each with its memory and its share of the processor. Click one to see what is inside it. When none runs, the box says so.

Under that, **Docker** has the containers that run: see [Docker](#docker).

### The list

Each row is something that uses your Mac, with its name and one number. **Sort by** chooses the number and the order: **Memory** or **Processor**. Tug remembers what you chose.

A row is one of these:

- **An app, with its helpers.** Safari counts with the programs that show its web pages, and Xcode with the compilers that it starts. The line under the name says how many processes that is.
- **A program that you started in a shell,** such as `claude` or `node`, under its own name. Programs with the same name are one row. They don't count as Terminal.
- **A simulator or an emulator,** with all the programs inside it.
- **Docker:** Docker Desktop, with its helpers and its virtual machine. The line under the name says how many containers run, or how many processes Docker has when it gives no answer.
- **A program of macOS that works for you,** such as `iconservicesagent`, under its own name.
- **System:** macOS itself.
- **Other programs:** everything that is too small for a row of its own.

A row of its own needs 100 MB of memory or 0.5% of the processor. A row that gets smaller stays for a minute, so that rows don't come and go. The row that you selected stays until its program quits.

### What's inside a row

Select a row to see its memory and its share of the processor, and under **What's inside** its programs with theirs. They are in the order of the list. Programs with the same name are one line. After 30 lines, one line holds the rest.

Inside **System** are the programs of macOS that Tug can ask about. The kernel isn't one of them, because macOS doesn't list it. Its work counts in the share of **System**.

Inside **Docker** are its containers: see [Docker](#docker).

## Docker

When the `docker` command is on your Mac, Tug asks it which containers run. Tug looks for the command where Docker Desktop, Homebrew, OrbStack and Rancher Desktop put it.

- **On This Mac,** the box **Docker** has each container that runs, with its image, its memory and its share of the processor. Next to the title is how many run, and how much memory Docker itself holds.
- **In the list,** Docker Desktop is the row **Docker**, with its helpers, its virtual machine and its own window. The line under the name says how many containers run, or how many processes Docker has when it gives no answer. Select the row to see the containers, and how much of Docker's memory they use.

The containers are in the order of the list.

Only Docker Desktop is the row **Docker**. The programs of OrbStack, colima and Rancher Desktop are rows under their own names, as other apps and programs are, and the box has their containers all the same.

What the numbers of a container mean:

- **Its memory** is the number that `docker stats` shows.
- **Its share of the processor** is a share of the whole Mac, as everywhere in this window. Docker counts one core as 100%, so Tug divides Docker's number by the cores of your Mac. The result is close and not exact, because Docker's virtual machine has cores of its own.
- **The memory of the containers is a part of the memory of Docker.** Docker keeps memory for its virtual machine, and the containers use a part of that. So the row can hold much more than its containers use.

Tug asks Docker every 10 seconds while you can see the window, and at once when you come back to the window or refresh.

In place of the containers, the box can say one of these:

- **Docker isn't on this Mac:** Tug found no `docker` command.
- **Docker isn't running:** Docker gave no answer, or not within 10 seconds. Hold the pointer over the line to read what Docker said. Start Docker, and the containers show within 10 seconds. Tug doesn't see what you set only in your shell, such as `DOCKER_HOST`: then Tug can say this while `docker ps` works in Terminal.
- **Docker works with another machine:** the context of Docker, or `DOCKER_HOST`, sends its commands to another machine. Tug shows only what runs on this Mac.
- **No container runs:** Docker answered, and has none.
- **Tug can't find the docker command on this Mac:** Docker Desktop runs, and its command is not where Tug looks.

## What the numbers mean

- **A share of the processor is a share of the whole Mac.** On a Mac with 14 cores, a program that uses one whole core shows 7.1%. Activity Monitor counts one core as 100%, and shows 100% for that program. So here the shares of all rows add up to the number of **This Mac**.
- **The memory of a row** is what Activity Monitor shows as **Memory** for its programs, added up.
- **The memory of the rows doesn't add up to the memory in use.** The number of a program also counts what macOS has compressed, at its full size. So together the rows can have more memory than your Mac has. That is the same in Activity Monitor.
- **The memory in use** is what Activity Monitor calls **Memory Used**. **Free** is the rest of your Mac's memory. That includes what macOS only uses to keep files ready, and gives back at once.
- **The memory of System** is what Activity Monitor calls **Wired Memory**: what macOS itself holds and can't give back. Inside **System**, the memory of a program is what it has in memory right now. Activity Monitor counts it in another way, so its number can be more or less.
- **Disk** is the number that Finder shows. It also counts what macOS deletes when something needs the room.

## Refresh

While you can see the window, Tug reads your Mac every 2 seconds, the disk once a minute, and Docker every 10 seconds. It reads at once when you come back to the window, press ⌘R, or click **Refresh**.

While the window is closed, minimised, covered by other windows or on another Space, Tug reads your Mac only for the widget [Computer](dashboard.md#computer): every 10 seconds, as long as you can see the dashboard. The widget needs neither `ps` nor `docker`.

When you see the window again, the shares of the processor show as "–" for half a second: a share needs two readings, and the one from before is too old. Inside **System**, they show as "–" for 6 seconds.

## What Tug reads and keeps

Tug keeps nothing of what it reads here, and sends nothing. See [your data](your-data.md).

- It reads which programs run, with their memory and their processor time.
- While **System** is selected, it runs `ps` every 6 seconds, because only `ps` can read the programs of macOS itself.
- Of a simulator, and of each program whose name starts with `qemu-system-`, such as an Android emulator, it reads what the program was started with. It takes the name of the device from that, and keeps nothing else of it. For the name that Android Studio shows for an emulator, it asks the tools of Android once.
- It asks macOS once for the model of your Mac, with `system_profiler`, and keeps only the name of the model.
- When the `docker` command is on your Mac, it runs `docker context inspect`, `docker stats` and `docker ps` every 10 seconds. It takes the names, the images, the memory and the processor of the containers from their answers.

## When something goes wrong

- **A number shows as "–":** Tug doesn't know it yet. The shares of the processor come with the second reading, half a second after the first, and inside **System** after 6 seconds.
- **Refresh failed, at the bottom of the list:** macOS gave no numbers. What Tug read before stays, and it tries again every 2 seconds.
- **Tug can't look inside macOS's own programs:** `ps` didn't answer. The rest of the window works.
- **An emulator has a name such as `Medium_Phone`:** Tug couldn't read the name that Android Studio shows for it.
- **A program counts as Terminal:** it left its shell, as a program does that you start with `nohup`. Or macOS started it for a tool that you ran in Terminal, as it does with `SourceKitService`. You find its name inside the row of Terminal.
