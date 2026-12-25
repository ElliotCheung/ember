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
| Letting go of a held level, and offering the last fan mode and power preset again (0.3.3) | Ember's own rules, on the parts above and below | **No** |
| Processor power mode | How Intel's NUC Software Studio service does it | Reported working (0.1.0) |
| Monitor | Windows counters and the NVIDIA driver | Reported working (0.1.0) |
| Desktop widget | The same readings as the monitor | No. Its window was only compiled and started on a plain Windows machine |
| USB screen, 3.5-inch | The wire format as the open-source project turing-smart-screen-python describes it | **No, and not on a real screen either** |
| USB screen, 5.2-inch | The same project's description, and Windows' own WinUSB | **No, and not on a real screen either** |
| Hardware report | Reads all of the above | Not seen |
| Installer | Inno Setup | No. Installed, started and uninstalled on a plain Windows machine at every build |

## What a light answers

Asked what it is showing, a light answers with the indicator's number, by
Intel's specification. Up to 0.3.1 Ember read that answer as a bit first,
so a light switched to *Drive activity* or *Network activity* was reported
as unchanged ("still reports Power state")
although the firmware had been told to switch it, and a light already on one
of those was shown, and edited, as another. Since 0.3.2 Ember reads the number,
recognises from the answers a firmware that uses bits instead, reads the
lights again after a change that fails, and says what the firmware answered.
The correction rests on Intel's specification and on how the Linux driver
for these lights reads the same answer. It was then reported working on a
NUC 11 Enthusiast, without a part-by-part check.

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
