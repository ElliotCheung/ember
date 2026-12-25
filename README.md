# Ember

A small Windows app that takes over from Intel's retired NUC Software Studio: the lights of the
case, the fans, the processor's power, a monitor, a desktop widget, and a small USB screen that
shows how the computer is doing. It is an independent project, not an Intel or ASUS product.

Ember is built for the **NUC 11 Enthusiast** (Phantom Canyon, NUC11PHK) and shows what any NUC with
the same firmware interface offers.

## What it does

- **Lights.** What each one shows, its colour, brightness, style and speed, set on a drawing of the
  case.
- **Cooling.** Quiet, Balanced or Cool, or the fans held at one level from 30 to 99 percent.
- **Processor power.** The presets of the BIOS, such as Max performance or Low power.
- **Monitor.** Processor, memory, drives, graphics card, fans and temperatures.
- **Desktop widget.** The same at a glance, on top of the other windows.
- **USB screen.** The same on a small screen on a USB cable, for a computer that is used from
  somewhere else. It needs no program from the screen's maker.
- **Hardware report.** All that the firmware and drivers answer, to copy when something is off.

It has no custom fan curve, and shows no core temperatures or clock speeds: those took the driver
that Windows now flags. Ember brings no driver of its own.

Fan and power changes last until the next restart. Ember applies nothing by itself, and starts with
Windows only where you ask for it: for the widget, or for the USB screen.
[docs/guide.md](docs/guide.md) has all of it in full.

## Where it stands

| | On a real NUC |
|---|---|
| Lights, fan mode, processor power, monitor | Reported working on a NUC 11 Enthusiast |
| Fan level, desktop widget | **Not tried yet** |
| USB screen | **Not tried yet, nor with a real screen** |

Everything is tested against a pretend NUC. GitHub builds each change on Windows, then installs,
starts and uninstalls it. [docs/hardware.md](docs/hardware.md) says what each part rests on.

## Before you hold the fans at a level

A held level does not follow the temperature. While Ember's window is open it watches, and gives the
fans back at 90 °C, or when it can no longer read the temperature. **With Ember closed, nothing
does that**, so it asks before it closes. Read [docs/fan-level.md](docs/fan-level.md) first.

## Installing

On GitHub, open **Actions** and the latest green *Windows build*, and download **Ember-setup** (or
**Ember-windows-x64**, to unzip anywhere). Run the `Ember-<version>-setup.exe` in it. It asks for
administrator rights, because Ember itself needs them for the lights and the fans. It installs no
driver or service, changes no setting of the computer, and leaves NUC Software Studio as it is.

**To update**, run a newer setup over it, with Ember and its widget closed. Your preferences stay,
also when Ember is uninstalled.

Ember needs the **Intel NUC Performance Driver**, which a NUC that had NUC Software Studio already
has. Keep that one; what to do about the old app is in
[docs/hardware.md](docs/hardware.md#the-old-nuc-software-studio).

The setup is not code-signed, so Windows will most likely show "Windows protected your PC":
*More info*, then *Run anyway*. The build log has its SHA-256.

## The first time

1. `ember.exe --demo` shows every page on a pretend NUC and touches nothing.
2. Open Ember, choose **Restart as administrator**, then **Hardware report**, and press **Read this
   computer**. That only reads.
3. Change one light's colour, and change it back. A wrong light does no harm.
4. Then the fans, and the processor's power last.

[docs/first-run.md](docs/first-run.md) says what to look for at each step.

## Building

Needs Windows 10 or later, Visual Studio 2022 with the C++ desktop workload, and PowerShell 7.

```powershell
./tool/bootstrap_flutter.ps1     # the pinned Flutter: once, and again when its version moves
./tool/build.ps1                 # checks, tests and the app; no firmware, fan or light is touched
./tool/build.ps1 -Installer      # and the setup, in dist\setup
```

[docs/building.md](docs/building.md) has the rest, and where things are in the code.

## Read more

| | |
|---|---|
| [docs/guide.md](docs/guide.md) | What each part does, and what is left out |
| [docs/first-run.md](docs/first-run.md) | The first run on a NUC |
| [docs/fan-level.md](docs/fan-level.md) | Holding the fans at a level |
| [docs/usb-screen.md](docs/usb-screen.md) | Which USB screens, and how |
| [docs/hardware.md](docs/hardware.md) | How Ember reaches the hardware, what was checked, and the old NUC Software Studio |
| [docs/building.md](docs/building.md) | Building, the setup, and the layout of the code |
| [docs/releases](docs/releases) | What each release brought |
| [AGENTS.md](AGENTS.md) | For whoever changes the code |
