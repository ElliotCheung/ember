# Ember

A small Windows app that takes over the jobs of the retired Intel NUC
Software Studio on a NUC: the case lights, the fan mode and a fixed fan
level, the processor power mode, a monitor and a small desktop widget. It
can also keep a small USB screen showing the computer's numbers, for a
computer that is used from somewhere else. It is an independent project, not
an Intel or ASUS product.

Ember is built for the NUC 11 Enthusiast (Phantom Canyon, NUC11PHK) and
reads what any NUC with the same firmware interface offers.

## Where it stands

Version 0.1.0 was reported working on a NUC 11 Enthusiast, without a
part-by-part check. Version 0.2.0 adds four things, and **none of them has
run on a real NUC yet**: the picture of the case, the desktop widget, the fan
level and the redrawn Cooling page. Version 0.3.0 adds the USB screen, and
**that has not been tried on a real screen at all**: there was none to try
it on. See [USB screen](#usb-screen).

Version 0.3.1 corrects the picture of the case, whose lights were drawn in
the wrong places, and redraws the fan on the Cooling page as a stop-frame
film: ten drawings a second, each in a slightly different hand and a step
further round. It changes nothing in how the fans or lights are set.

Version 0.3.2 corrects how Ember reads a light's answer to "what are you
showing". Intel's specification answers with the indicator's number. Ember
read that answer as a bit first, so a light switched to *Drive activity* or
*Network activity* was reported as unchanged ("still reports Power state")
although the firmware had been told to switch it, and a light already on one
of those was shown, and edited, as another. Ember now reads the number,
recognises from the answers a firmware that uses bits instead, reads the
lights again after a change that fails, and says what the firmware answered.
The correction rests on Intel's specification and on how the Linux driver
for these lights reads the same answer. It was then reported working on a
NUC 11 Enthusiast, without a part-by-part check.

Version 0.3.3 asks before it closes while a fan level is held, hands the fans
back when Windows ends the session, keeps a list of the changes it tried for
the hardware report, offers to put the last chosen fan mode and power preset
back, and reads less while nobody can see it. **None of that has run on a real
NUC yet.**

Everything is built and tested against a pretend NUC that follows Intel's
published light interface, the behaviour of Intel's own service and, for the
fan table, Intel's NUC Performance Driver itself. The Windows build is
compiled and started on a plain Windows machine by the workflow in
`.github/workflows/windows.yml`, which has no NUC firmware.

| Part | Based on | Checked on a NUC |
|---|---|---|
| Lights | Intel's published "WMI Interface for Intel NUC" specification | Reported working (0.1.0), then switching what a light shows was reported failing (0.3.1). Reported working again with the 0.3.2 correction |
| Picture of the case | Intel's own drawings of the NUC 11 Enthusiast: the front panel figure in its Technical Product Specification and the lid in its logo plate guide | No. That the three small front lights count 1, 2, 3 from the left is Ember's reading; Intel's drawing shows them but does not number them |
| Fan mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Fan level | How Intel's NUC Performance Driver stores a fan table | **No** |
| Processor power mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Monitor | Windows counters and the NVIDIA driver | Reported working (0.1.0) |
| Desktop widget | The same readings as the monitor | No. Its window was only compiled and started on a plain Windows machine |
| USB screen, 3.5-inch | The wire format as the open-source project turing-smart-screen-python describes it | **No, and not on a real screen either** |
| USB screen, 5.2-inch | The same project's description, and Windows' own WinUSB | **No, and not on a real screen either** |
| Hardware report | Reads all of the above | Not seen |
| Installer | Inno Setup | No. Installed, started and uninstalled on a plain Windows machine at every build |

## What it does, and what it leaves out

- **Lights.** Each light the firmware lists (power button, skull, front
  lights): what it shows, brightness, style, speed and colour, for each
  state of the computer. Changes go to the firmware at once and are read
  back. *Keep after restart* asks the firmware to save them. A drawing of
  the case shows each light as it is set now, and a click on a light picks
  it. The drawing follows Intel's own drawings of the case: the skull on the
  lid as a lit outline, the three small front lights in a row between the
  card slot and the Thunderbolt socket, and the six-sided power button at
  the far right. A light the firmware lists but Intel's drawings show no
  place for, such as a drive light, is named under the drawing and left out
  of it.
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
  shows processor load, temperature, memory, the graphics card, the fan and
  the fan mode or held level. It only reads. See [Desktop widget](#desktop-widget).
- **USB screen.** Keeps a small screen on a USB cable showing the computer
  at a glance, with no video signal and no program from the screen's maker.
  It only reads. See [USB screen](#usb-screen).
- **Hardware report.** A read-only text of everything the firmware and
  drivers answer, to copy when something does not match. It ends with every
  change tried in this run and the one before and what came of each, which
  Ember also keeps in `%LOCALAPPDATA%\Ember\last-run.txt`. Names, folders
  and network addresses are left out of both.

Left out on purpose: processor core temperatures and clock speeds. The old
app read those through the WinRing0 driver, which is the part Windows now
flags (CVE-2020-14979). Ember has no kernel driver of its own.

Fan and power changes last until the next restart; then the computer starts
from its BIOS settings again. Ember does not start with Windows and does not
apply anything by itself. It remembers the fan mode and power preset last
chosen, and when the computer is on others the Cooling page says so, with one
button to put them back and one to forget them. It puts them back only if the
firmware still lists them unchanged, and it never remembers a held fan level.
The one thing it does unasked is to let go of a held fan level: when the
computer runs hot, when it can no longer read the temperature, and when
Windows ends the session. The one part that starts at
sign-in is the USB screen's, and only after it has been switched on.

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
  curve and says so. It does the same when it could read a temperature and
  then cannot for three readings in a row (a driver that stopped answering):
  Ember does not hold fans it cannot watch. It does not wait for another
  change to finish first, and if handing back fails it tries again at every
  reading. It does all this while the window is minimised or the Remote
  Desktop session is disconnected too. **With Ember closed, nothing does
  that.** The desktop widget does not do it either.
- So closing the window while a level is held asks first: *Back to
  automatic, then close*, *Close and keep holding* or *Cancel*. If the fans
  cannot be handed back, the window stays open and says so. When Windows
  signs out or shuts down, Ember lets go without asking.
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

The widget and the window take a reading every two seconds, and none while
they are minimised or the Remote Desktop session is disconnected.

## USB screen

For a computer that sits without a monitor and is used through Remote
Desktop or the like: a small screen on a USB cable that shows the host name
and the time, processor load with its last two minutes, temperature, memory,
the graphics card, the fans, whether someone is connected through Remote
Desktop, the network addresses and the uptime. It takes no video signal, so
Windows does not see it as a monitor and nothing changes for the remote
session.

Ember draws for two screens, and talks to both itself. **No program from the
screen's maker is needed, and none should be running**, because only one
program can hold the screen at a time.

| Screen | How Windows sees it | Picture |
|---|---|---|
| 3.5-inch "Turing Smart Screen" (the first version, often sold as a "3.5 inch IPS USB-C secondary screen" for a PC case) | A serial port whose device names itself `USB35INCHIPS` or `USB35INCHIPSV2`, or has the USB id `1A86:5722` | 480 by 320, sent in the pieces that changed |
| 5.2-inch Turing Smart Screen | A plain USB device with the id `1CBE:0050` | 1280 by 720, sent whole |

Other screens that look alike use other wire formats and are not drawn for:
the 3.5-inch "revision B" and "flagship" screens of another maker, the
5-inch and 7-inch ones on a serial port, and the other sizes of the 5.2-inch
one's family, which carry other USB ids. Shops mix these up, so the names
above are the thing to check.

Switch it on under **USB screen** in Ember. That starts a second, unseen
copy of Ember (`ember.exe --screen`) and adds one value named
`Ember USB screen` under this person's `Run` key in the registry, so that it
starts again at sign-in. While no screen is found that copy only looks for
one, every ten seconds. The page shows how it stands, a preview of the
picture, the brightness and a switch to turn the picture upside down.
Switching it off darkens the screen, ends that copy and takes the value
away. There is no Windows service: the screen is kept up to date for as long
as someone is signed in, at the computer or remotely, and not before
sign-in.

What Ember sends to a USB device, and to which, is limited in
`native/ember_hw.cpp`: it opens only a device that names itself as one of
the two screens above, and nothing is sent to any device while the switch is
off. Started at sign-in the screen's copy runs plainly, without
administrator rights, so the fan speed is shown only when it was started
from Ember's window as administrator.

What has and has not been checked:

- Both wire formats were written from the description in the open-source
  project [turing-smart-screen-python](https://github.com/mathoudebine/turing-smart-screen-python),
  without its code, and are tested against pretend screens that follow the
  same description. **No real screen has been connected to Ember yet.**
- The 3.5-inch screen should need no driver beyond the serial one in
  Windows 10 and later. The 5.2-inch one is reached through WinUSB, which
  is part of Windows; whether Windows uses it for this screen without being
  told to has not been seen. If it does not, the USB screen page says which
  driver Windows runs the screen with.
- The unseen copy draws its picture with no window on any monitor. Every
  build does that on the build machine, for both sizes, and keeps the two
  pictures; it has not been done inside a Remote Desktop session.

## How it reaches the hardware

- The NUC firmware's own WMI class, `CISD_WMI` in `root\WMI`, for the lights
  and for the lists of fan and power presets.
- Intel's **NUC Performance Driver** (`PerformanceDriver.sys`, device
  `ACPI\INTC1036`), which is already on a NUC that had NUC Software Studio,
  for fan speeds, the fan table and the processor power limit. Ember only
  sends the handful of requests listed in `native/ember_hw.cpp`, each with
  an exact size; anything else is refused before it reaches the driver.

- For the USB screen, the serial port Windows gives the 3.5-inch screen, or
  WinUSB for the 5.2-inch one.

Windows only lets an administrator use the first two, so Ember offers to restart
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
   colour, then change it back. Then switch what one light shows, say the
   power button to *Drive activity*, watch the light itself, and switch it
   back. If Ember says a light did not change, its message gives the
   firmware's answer, and the Lights part of the Hardware report says how
   Ember read every light's answer.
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
widget have to be closed first, and setup asks for that. The unseen copy
that draws the USB screen is closed by setup itself, and starts again when
Ember is next opened. Uninstalling closes it too and takes away its start at
sign-in. Preferences live in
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
./tool/build.ps1                      # format check, analyze, tests, release build
```

`tool/build.ps1` leaves the app in `build\windows\x64\runner\Release`. It
stops at the first step that fails. `-SkipTests` leaves the tests out (the
format check and the analysis still run), and `-Flutter <flutter.bat>` names
another SDK than the pinned one. The tests run against a pretend NUC and
pretend screens: building touches no firmware, fan or light.

To build the installer as well, with [Inno Setup 6](https://jrsoftware.org/isinfo.php)
installed (`winget install JRSoftware.InnoSetup`):

```powershell
./tool/build.ps1 -Installer           # the above, then dist\setup\Ember-<version>-setup.exe
./tool/installer.ps1                  # only the setup, from the app already built
./tool/installer.ps1 -Install         # and install it over the installed copy
```

`tool/installer.ps1` prints where the setup is and its SHA-256. It takes the
version from `pubspec.yaml` and finds Inno Setup by itself; `-Version`,
`-Source` (the folder with `ember.exe`), `-OutputDir` and `-Iscc` change
those. `-Install` runs the setup silently (`/VERYSILENT /SUPPRESSMSGBOXES
/NORESTART`), which is how an installed Ember is updated from a checkout:
Windows asks for an administrator first, and Ember and its widget have to
be closed. Imprint, Folio and Platen have the same two scripts with the
same switches.

To try the built helper on the computer you are at (read only):

```powershell
$env:EMBER_HW_DLL = 'build\windows\x64\runner\Release\ember_hw.dll'
& $flutter test test/native_test.dart
```

## Layout

Work on the interface follows [AGENTS.md](AGENTS.md): build on the shared `paper_clay` package first.

| Path | What is there |
|---|---|
| `native/ember_hw.cpp` | The only code that touches Windows hardware interfaces: WMI calls, the driver requests on the list, Windows sensors |
| `lib/hw/` | The protocol, in Dart: `leds.dart`, `cooling.dart`, `monitor.dart`, `report.dart`; `worker.dart` is the one isolate every hardware call runs on, given up and replaced when a call hangs; `timings.dart` keeps how long each call took; `sim.dart` is the pretend NUC |
| `lib/screen/` | The USB screen: `turing.dart` and `turing_usb.dart` are the two wire formats, `des.dart` and `png.dart` what the large one needs, `runner.dart` and `program.dart` the unseen copy that draws, `sim_screen.dart` the pretend screens |
| `lib/hub.dart` | The app's picture of the computer; every request has a time to answer in and every write is read back; the heat guard for a held fan level; what was last chosen |
| `lib/tries.dart` | The list of changes tried and what came of them, for the report and `last-run.txt` |
| `lib/ui/` | Screens; the theme, the layout kit, the shared page widgets and the icon font come from the paper_clay package, shared with folio and imprint (`theme.dart` and `widgets/kit.dart` re-export it); `hand.dart` and the pictures in `widgets/` are the hand-drawn parts; `desk_widget.dart` is the desktop widget; `close_question.dart` asks before closing on a held level; `screen_panel.dart` is the picture for the USB screen |
| `windows/runner/` | The window: the usual one, the small borderless one for `--widget`, or one that is never shown for `--screen` |
| `test/` | `hw_test.dart`, `hub_test.dart`, `worker_test.dart`, `settings_test.dart`, `tries_test.dart`, `close_test.dart`, `last_choice_test.dart`, `sampling_test.dart`, `app_test.dart`, `states_test.dart`, `navigation_test.dart`, `text_scale_test.dart`, `rules_test.dart` and `screen_test.dart` run anywhere against the pretend NUC and pretend screens; `native_test.dart` runs on Windows against the built helper |
| `installer/` | The Inno Setup script for the installer, the page it shows first and its mark |
| `tool/` | `build.ps1` checks, tests and builds; `installer.ps1` builds the setup and, with `-Install`, updates the installed copy; `bootstrap_flutter.ps1` fetches the pinned Flutter; `draw_icon.dart` draws the icon |
