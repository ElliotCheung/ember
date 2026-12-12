# Ember

A small Windows app that takes over the jobs of the retired Intel NUC
Software Studio on a NUC: the case lights, the fan mode and a fixed fan
level, the processor power mode, a monitor and a small desktop widget. It is
an independent project, not an Intel or ASUS product.

Ember is built for the NUC 11 Enthusiast (Phantom Canyon, NUC11PHK) and
reads what any NUC with the same firmware interface offers.

## Where it stands

Version 0.1.0 was reported working on a NUC 11 Enthusiast, without a
part-by-part check. Version 0.2.0 adds four things, and **none of them has
run on a real NUC yet**: the picture of the case, the desktop widget, the fan
level and the redrawn Cooling page.

Everything is built and tested against a pretend NUC that follows Intel's
published light interface, the behaviour of Intel's own service and, for the
fan table, Intel's NUC Performance Driver itself. The Windows build is
compiled and started on a plain Windows machine by the workflow in
`.github/workflows/windows.yml`, which has no NUC firmware.

| Part | Based on | Checked on a NUC |
|---|---|---|
| Lights | Intel's published "WMI Interface for Intel NUC" specification | Reported working (0.1.0) |
| Picture of the case | Photos of the NUC 11 Enthusiast | No. Which front bar is "Front light 1, 2, 3" is a guess |
| Fan mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Fan level | How Intel's NUC Performance Driver stores a fan table | **No** |
| Processor power mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Monitor | Windows counters and the NVIDIA driver | Reported working (0.1.0) |
| Desktop widget | The same readings as the monitor | No. Its window was only compiled and started on a plain Windows machine |
| Hardware report | Reads all of the above | Not seen |
| Installer | Inno Setup | No. Installed, started and uninstalled on a plain Windows machine at every build |

## What it does, and what it leaves out

- **Lights.** Each light the firmware lists (power button, skull, front
  lights): what it shows, brightness, style, speed and colour, for each
  state of the computer. Changes go to the firmware at once and are read
  back. *Keep after restart* asks the firmware to save them. A drawing of
  the case shows each light as it is set now, and a click on a light picks
  it.
- **Fan mode.** Quiet, Balanced or Cool. Ember asks the firmware for its own
  preset for that mode and hands it, unchanged, to the fan controller, then
  reads the controller back. There is **no custom fan curve**.
- **Fan level.** Holds every fan at one share of its full speed, from 30 to
  99 percent. See [Fan level](#fan-level) before using it.
- **Processor power.** The power presets from the BIOS (for example Max
  performance, Balanced, Low power): steady watts, burst watts and burst
  time. Ember changes only those three fields of the processor's limit,
  refuses figures outside a sane range, and checks the result.
- **Monitor.** Processor load, memory, drives, uptime, the graphics card
  (through the NVIDIA driver) and, where the hardware gives them, fan speeds
  and temperatures.
- **Desktop widget.** A small window that stays on top of the others and
  shows processor load, temperature, memory, the graphics card and the fan.
  It only reads. See [Desktop widget](#desktop-widget).
- **Hardware report.** A read-only text of everything the firmware and
  drivers answer, to copy when something does not match.

Left out on purpose: processor core temperatures and clock speeds. The old
app read those through the WinRing0 driver, which is the part Windows now
flags (CVE-2020-14979). Ember has no kernel driver of its own.

Fan and power changes last until the next restart; then the computer starts
from its BIOS settings again. Ember does not start with Windows and does not
apply anything by itself. The one thing it does unasked is to let go of a
held fan level when the computer runs hot.

## Fan level

**The fans cannot be set to a number of turns a minute.** The fan controller
takes a share of full speed, in percent, and reports the speed that comes of
it. So Ember offers a level in percent and shows the rpm next to it.

A held level is different from a fan mode in one way that matters: **the
fans stop following the temperature.** They stay at the level however warm
the computer gets. For that reason:

- The level goes from 30 to 99 percent and no lower. Intel's own code
  allowed 1 to 99.
- While a level is held and Ember's window is open, Ember keeps reading the
  temperatures, on any page. When the warmest one it can read is 90 °C or
  more on two readings in a row, it hands the fans back to the firmware's
  curve and says so. **With Ember closed, nothing does that.** The desktop
  widget does not do it either.
- *Back to automatic*, or choosing a fan mode, lets go of the level.
- A restart should return the fans to the BIOS setting, as it does for a fan
  mode. That has not been checked for a held level.

How it is sent: Ember takes the firmware's own preset for the mode in use
and sets one byte for each fan in it, the hold byte, to the level. It goes to
the controller by the same driver request as a fan mode, and Ember reads the
controller back and fails if the level is not there. The layout of that byte
was read from Intel's driver, not from documentation, and the old app never
used it. Intel's driver has a separate request for a fixed fan level; Ember
does not send it, because that request trusts the caller with the size of
its input and counts fans differently from Intel's own library.

The first time, try it with the computer idle, at a level near what the fans
already do, and watch the temperatures.

## Desktop widget

Press **Open desktop widget** on the Monitor page, or run `ember.exe --widget`.
The widget appears at the bottom right of the screen, stays on top, can be
dragged anywhere and remembers where it was put. The first button on it
opens Ember's window, the second closes the widget. Only one runs at a time.

Fan speed and the controller's temperatures need administrator rights, so
they show when the widget is started from Ember's window as administrator.
Started plainly, the widget shows what Windows itself reports.

To have it at sign-in, tick that box in the installer, or put a shortcut to
`ember.exe --widget` in the Startup folder (`shell:startup`). Ember does not
do that by itself. Started at sign-in it runs plainly, without administrator
rights.

## How it reaches the hardware

- The NUC firmware's own WMI class, `CISD_WMI` in `root\WMI`, for the lights
  and for the lists of fan and power presets.
- Intel's **NUC Performance Driver** (`PerformanceDriver.sys`, device
  `ACPI\INTC1036`), which is already on a NUC that had NUC Software Studio,
  for fan speeds, the fan table and the processor power limit. Ember only
  sends the handful of requests listed in `native/ember_hw.cpp`, each with
  an exact size; anything else is refused before it reaches the driver.

Windows only lets an administrator use either, so Ember offers to restart
itself as administrator. Without that it still shows the Windows parts of
the monitor.

## First run

1. Get Ember: on GitHub, open **Actions** and the latest green *Windows
   build*. Either download **Ember-setup** and run the installer in it (see
   [Installing](#installing)), or download **Ember-windows-x64**, unzip it
   anywhere and keep the files together.
2. Look around without touching anything: run `ember.exe --demo`. This shows
   every screen against a pretend NUC.
3. Run `ember.exe`, choose **Restart as administrator**, open **Hardware
   report** and press **Read this computer**. It only reads. Check that it
   lists firmware methods 3 to 9 (the lights), a fan controller layout, the
   fan presets and the power presets. If something is missing or looks
   wrong, copy the report; it says exactly what the firmware answered.
4. **Lights** first, because a wrong light is harmless: change one light's
   colour, then change it back.
5. **Cooling**: note the fan speeds, switch to *Cool*, and watch that the
   card shows *Running now* and the fans respond. Then try the mode you
   want. Watch the temperatures for a few minutes. A restart returns to the
   BIOS setting whatever happened.
6. **Fan level**, if you want one: with the computer idle, hold a level
   close to what the fans do now. Check that the page says *Held at* that
   level and that the speeds settle. Then press *Back to automatic* and
   check that the mode shows *Running now* again. If the hold is refused,
   the Hardware report lists what the controller holds for each fan.
7. **Processor power** last. The line under the cards shows what the
   processor is set to now.

If the report shows a fan controller layout Ember does not handle (the 2023
layout, or one mode per fan), the Cooling page says so and stays read-only.

## Installing

`Ember-<version>-setup.exe` copies Ember into `C:\Program Files\Ember`, adds
**Ember** and **Ember desktop widget** to the Start menu, and lists Ember
under *Installed apps* so it can be uninstalled from there. It asks for
administrator rights, because the files of an app that itself runs as
administrator should not be open to change by anyone else.

Two boxes are offered, both unticked: a desktop shortcut, and opening the
desktop widget at sign-in.

What it does not do: it installs no driver and no service, leaves NUC
Software Studio as it is, and changes no light, fan or power setting.
Installing a newer version over an older one replaces it; Ember and its
widget have to be closed first, and setup asks for that. Preferences live in
`%LOCALAPPDATA%\Ember` and stay when Ember is uninstalled. A copy of Ember
that was unzipped somewhere is not touched, and can simply be deleted.

The installer is **not code-signed**. Windows will most likely show
"Windows protected your PC" when it is opened; *More info* and then *Run
anyway* continue. The build log prints the installer's SHA-256 for anyone
who wants to compare.

Every build installs it on the build machine, starts the installed copy,
installs over it and uninstalls it, and fails if anything is left behind.
It has not been run on a NUC.

## The old NUC Software Studio

Ember does not need the old app or its service, and does not remove them.
What it does need is the **Intel NUC Performance Driver**, so keep that
installed.

The part Windows flags is the old service, `NucSoftwareStudioService`, which
carries WinRing0. It was installed by a separate driver package from the
Performance Driver itself (`PerformanceDriverExtension.inf` as against
`PerformanceDriver.inf`), so the two can be parted. Turning the service off
is reversible; from an administrator PowerShell:

```powershell
sc.exe stop NucSoftwareStudioService
sc.exe config NucSoftwareStudioService start= disabled
```

Do this only once Ember has shown it can do what you need, and check the
Hardware report again afterwards. Whether Windows Update offers the
extension package again, and whether Windows still flags a leftover
WinRing0 file, has not been checked on a NUC.

## Building

Needs Windows 10 or later, Visual Studio 2022 with the C++ desktop workload,
and PowerShell 7.

```powershell
./tool/bootstrap_flutter.ps1          # pinned Flutter into %LOCALAPPDATA%\EmberDev
$flutter = "$env:LOCALAPPDATA\EmberDev\flutter\bin\flutter.bat"
& $flutter pub get
& $flutter analyze
& $flutter test
& $flutter build windows --release    # build\windows\x64\runner\Release
```

To build the installer as well, with [Inno Setup 6](https://jrsoftware.org/isinfo.php)
installed:

```powershell
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /DAppVersion=0.2.0 installer\ember.iss   # dist\setup
```

To try the built helper on the computer you are at (read only):

```powershell
$env:EMBER_HW_DLL = 'build\windows\x64\runner\Release\ember_hw.dll'
& $flutter test test/native_test.dart
```

## Layout

| Path | What is there |
|---|---|
| `native/ember_hw.cpp` | The only code that touches Windows hardware interfaces: WMI calls, the driver requests on the list, Windows sensors |
| `lib/hw/` | The protocol, in Dart: `leds.dart`, `cooling.dart`, `monitor.dart`, `report.dart`; `sim.dart` is the pretend NUC |
| `lib/hub.dart` | The app's picture of the computer; every write is read back; the heat guard for a held fan level |
| `lib/ui/` | Screens; `theme.dart` and `widgets/kit.dart` are shared with folio and imprint; `hand.dart` and the pictures in `widgets/` are the hand-drawn parts; `desk_widget.dart` is the desktop widget |
| `windows/runner/` | The window: the usual one, or the small borderless one for `--widget` |
| `test/` | `hw_test.dart` and `app_test.dart` run anywhere against the pretend NUC; `native_test.dart` runs on Windows against the built helper |
| `installer/` | The Inno Setup script for the installer, the page it shows first and its mark |
| `tool/draw_icon.dart` | Draws the icon |
