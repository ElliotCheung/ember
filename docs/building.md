# Building Ember

Needs Windows 10 or later, Visual Studio 2022 with the C++ desktop workload,
and PowerShell 7.

```powershell
./tool/bootstrap_flutter.ps1          # pinned Flutter into %LOCALAPPDATA%\EmberDev
./tool/build.ps1                      # format check, analyze, tests, release build
```

`tool/build.ps1` leaves the app in `build\windows\x64\runner\Release`. It stops
at the first step that fails. It takes the Flutter it finds, so run
`tool/bootstrap_flutter.ps1` again when the pinned version moves: another
version that is there is put aside as `flutter-<version>`, and can be deleted.
The version is in `tool/flutter.pin`, and
[paper_clay's steps](https://github.com/ElliotCheung/paper_clay#a-new-flutter)
say how to move it.
`-SkipTests` leaves the tests out (the format check and the analysis still
run), and `-Flutter <flutter.bat>` names another SDK than the pinned one. The
tests run against a pretend NUC and pretend screens: building touches no
firmware, fan or light.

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
be closed.

To try the built helper on the computer you are at (read only):

```powershell
$env:EMBER_HW_DLL = 'build\windows\x64\runner\Release\ember_hw.dll'
& $flutter test test/native_test.dart
```

The pretend NUC answers for its lights as the firmware of a NUC 11 Enthusiast
does. To compare the two again, after a BIOS update or a change to
`lib/hw/sim.dart`, put two files in one folder: `acpiexec.exe` from ACPICA's
Windows tools, and as `dsdt.aml` the NUC's own DSDT table, which Windows keeps
in the registry under `HKLM\HARDWARE\ACPI\DSDT`. The table's code runs in that
simulator and not on the computer, which takes about four minutes:

```powershell
$env:EMBER_ACPI = 'C:\a\folder'
& $flutter test test/firmware_test.dart
```

The table is Intel's, so it stays out of this repository.

GitHub builds every push on Windows. It tries the helper in the same way, then
installs the setup, starts the installed copy, installs over it and uninstalls
it, and fails if anything is left behind.

## A release

A release is a `v*` tag on `main`. First write its notes as `docs/releases/<tag>.md`, and set the
version in `pubspec.yaml` and `lib/version.dart`. A test holds the two together.

## Where things are

Work on the interface follows [AGENTS.md](../AGENTS.md): build on the shared `paper_clay` package first.

| Path | What is there |
|---|---|
| `native/ember_hw.cpp` | The only code that touches Windows hardware interfaces: WMI calls, the driver requests on the list, Windows sensors |
| `lib/hw/` | The protocol, in Dart: `leds.dart`, `cooling.dart`, `monitor.dart`, `report.dart`; `worker.dart` is the one isolate every hardware call runs on, given up and replaced when a call hangs; `timings.dart` keeps how long each call took; `sim.dart` is the pretend NUC |
| `lib/screen/` | The USB screen: `turing.dart` and `turing_usb.dart` are the two wire formats, `des.dart` and `png.dart` what the large one needs, `runner.dart` and `program.dart` the unseen copy that draws, `sim_screen.dart` the pretend screens |
| `lib/hub.dart` | The app's picture of the computer; every request has a time to answer in and every write is read back; the heat guard for a held fan level; what was last chosen |
| `lib/tries.dart` | The list of changes tried and what came of them, for the report and `last-run.txt` |
| `lib/ui/` | Screens; the window, the look and the pieces come from the paper_clay package (`theme.dart` passes it on); the pictures in `widgets/` are the hand-drawn parts; `desk_widget.dart` is the desktop widget; `close_question.dart` asks before closing on a held level; `screen_panel.dart` is the picture for the USB screen |
| `windows/runner/` | The window: the usual one, the small borderless one for `--widget`, or one that is never shown for `--screen` |
| `test/` | `hw_test.dart`, `hub_test.dart`, `worker_test.dart`, `settings_test.dart`, `tries_test.dart`, `close_test.dart`, `last_choice_test.dart`, `sampling_test.dart`, `app_test.dart`, `states_test.dart`, `navigation_test.dart`, `lights_page_test.dart`, `text_scale_test.dart`, `rules_test.dart` and `screen_test.dart` run anywhere against the pretend NUC and pretend screens; `native_test.dart` runs on Windows against the built helper, and `firmware_test.dart` against a real firmware's code in a simulator |
| `installer/` | The Inno Setup script for the installer, the page it shows first and its mark |
| `tool/` | `build.ps1` checks, tests and builds; `installer.ps1` builds the setup and, with `-Install`, updates the installed copy; `bootstrap_flutter.ps1` fetches the pinned Flutter; `draw_icon.dart` draws the icon |
