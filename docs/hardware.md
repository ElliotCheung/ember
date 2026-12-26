# How Ember reaches the hardware, and what was checked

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

## What was checked on a NUC

Everything is built and tested against a pretend NUC that follows, for the
lights, the firmware of a NUC 11 Enthusiast, for the rest the behaviour of
Intel's own service and, for the fan table, Intel's NUC Performance Driver
itself. The Windows build is
compiled and started on a plain Windows machine by the workflow in
`.github/workflows/windows.yml`, which has no NUC firmware.

| Part | Based on | Checked on a NUC |
|---|---|---|
| Lights | Intel's published "WMI Interface for Intel NUC" specification, and since 0.3.6 the NUC 11 Enthusiast's own firmware code | Reported working (0.1.0), and switching what a light shows too (0.3.2) |
| A light that is always on | The same | It failed with 0.3.5. With 0.3.6 the skull took all four styles there |
| Picture of the case | Intel's own drawings of the NUC 11 Enthusiast: the front panel figure in its Technical Product Specification and the lid in its logo plate guide | No. That the three small front lights count 1, 2, 3 from the left is Ember's reading; Intel's drawing shows them but does not number them |
| Fan mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Fan level | How Intel's NUC Performance Driver stores a fan table | **No** |
| Letting go of a held level, and offering the last fan mode and power preset again | Ember's own rules, on the parts above and below | **No** |
| Processor power mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Monitor | Windows counters and the NVIDIA driver | Reported working (0.1.0) |
| Desktop widget | The same readings as the monitor | No. Its window was only compiled and started on a plain Windows machine |
| USB screen, 3.5-inch | The wire format as the open-source project turing-smart-screen-python describes it | **No, and not on a real screen either** |
| USB screen, 5.2-inch | The same project's description, and Windows' own WinUSB | **No, and not on a real screen either** |
| Hardware report | Reads all of the above | Not seen |
| Installer | Inno Setup | No. Installed, started and uninstalled on a plain Windows machine at every build |

## What a light answers

Asked what it is showing, a light answers with the indicator's number, by
Intel's specification, and the Linux driver for these lights reads it so too.
So does Ember. It recognises from the answers a firmware that uses the
indicator's bit instead, reads the lights again after a change that fails, and
says what the firmware answered. That was reported working on a NUC 11
Enthusiast, without a part-by-part check.

What the NUC 11 Enthusiast does beyond the specification, or against it, was
read from its firmware's own code: the ACPI tables of BIOS
PHTGL579.0080.2025.1118.1734.

- It has five lights: the power button, the skull and front lights 1 to 3.
  Each takes any colour and can show Power state, Drive activity, Network
  activity, Always on, Power limit or Off. There is no Wi-Fi activity, no look
  of its own for sleep, and no choice of network port.
- A light has one colour, whatever it shows, and a second one for standby.
- **Always on has no brightness.** The firmware lists one, and answers every
  attempt to read or set it with the error `E4`. Up to 0.3.5 Ember took that
  for a failed change, and then showed no lights at all while one was always
  on. Now the light stays on the page without a brightness.
- A style, a colour scheme or a way to show drive activity that was never set
  cannot be read either, until it is set once. Ember shows it as not set. When
  it switches a light to something with such a gap, it sets the first option:
  Solid, for a style.
- Blue for front light 3, while it is always on, is stored as front light 1's
  blue. Ember sends it as Power state's blue instead, which arrives.
- It takes any number for a setting, sensible or not. Ember checks the range
  before it sends anything.
- *Keep after restart* sets a flag for the controller behind the firmware, and
  is always answered with yes. Whether the lights then come back after a
  restart has not been checked.

The pretend NUC does all of this too, and `test/firmware_test.dart` compares
the two call by call, with the firmware's code running in a simulator
([building](building.md)). How a light then looks is up to the controller
behind the firmware, and no simulator shows that.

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
