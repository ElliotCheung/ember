# Ember

A small Windows app that takes over the jobs of the retired Intel NUC
Software Studio on a NUC: the case lights, the fan mode, the processor power
mode and a monitor. It is an independent project, not an Intel or ASUS
product.

Ember is built for the NUC 11 Enthusiast (Phantom Canyon, NUC11PHK) and
reads what any NUC with the same firmware interface offers.

## Where it stands

Version 0.1.0 has **not yet run on a real NUC**. Everything was built and
tested against a pretend NUC that follows Intel's published light interface
and the behaviour of Intel's own service. The Windows build is compiled and
started on a plain Windows machine by the workflow in
`.github/workflows/windows.yml`, which has no NUC firmware.

So treat the first run on a NUC as the test, in the order under
[First run](#first-run).

| Part | Based on | Checked on a NUC |
|---|---|---|
| Lights | Intel's published "WMI Interface for Intel NUC" specification | No |
| Fan mode | How Intel's NUC Software Studio service does it | No |
| Processor power mode | How Intel's NUC Software Studio service does it | No |
| Monitor | Windows counters and the NVIDIA driver | Windows parts only |
| Hardware report | Reads all of the above | No |

## What it does, and what it leaves out

- **Lights.** Each light the firmware lists (power button, skull, front
  lights): what it shows, brightness, style, speed and colour, for each
  state of the computer. Changes go to the firmware at once and are read
  back. *Keep after restart* asks the firmware to save them.
- **Fan mode.** Quiet, Balanced or Cool. Ember asks the firmware for its own
  preset for that mode and hands it, unchanged, to the fan controller, then
  reads the controller back. There is **no custom fan curve and no fixed fan
  speed**: Ember cannot send a table that the firmware did not supply.
- **Processor power.** The power presets from the BIOS (for example Max
  performance, Balanced, Low power): steady watts, burst watts and burst
  time. Ember changes only those three fields of the processor's limit,
  refuses figures outside a sane range, and checks the result.
- **Monitor.** Processor load, memory, drives, uptime, the graphics card
  (through the NVIDIA driver) and, where the hardware gives them, fan speeds
  and temperatures.
- **Hardware report.** A read-only text of everything the firmware and
  drivers answer, to copy when something does not match.

Left out on purpose: processor core temperatures and clock speeds. The old
app read those through the WinRing0 driver, which is the part Windows now
flags (CVE-2020-14979). Ember has no kernel driver of its own.

Fan and power changes last until the next restart; then the computer starts
from its BIOS settings again. Ember does not start with Windows and does not
apply anything by itself.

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

1. Get the build: on GitHub, open **Actions**, the latest green *Windows
   build*, and download the **Ember-windows-x64** artifact. Unzip it anywhere
   and keep the files together.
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
6. **Processor power** last. The line under the cards shows what the
   processor is set to now.

If the report shows a fan controller layout Ember does not handle (the 2023
layout, or one mode per fan), the Cooling page says so and stays read-only.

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
| `lib/hub.dart` | The app's picture of the computer; every write is read back |
| `lib/ui/` | Screens; `theme.dart` and `widgets/kit.dart` are shared with folio and imprint |
| `test/` | `hw_test.dart` and `app_test.dart` run anywhere against the pretend NUC; `native_test.dart` runs on Windows against the built helper |
| `tool/draw_icon.dart` | Draws the icon |
