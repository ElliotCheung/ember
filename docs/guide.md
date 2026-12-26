# What Ember does, and what it leaves out

- **Lights.** Each light the firmware lists (power button, skull, front
  lights): what it shows, brightness, style, speed and colour, for each
  state of the computer. Changes go to the firmware at once and are read
  back. *Keep after restart* asks the firmware to save them. After *Turn all
  off*, *Turn back on* has each light show again what it did, for as long as
  Ember stays open. On the NUC 11 Enthusiast a light keeps one colour
  whatever it shows, with another for standby, and *Always on* has no
  brightness: *Power state* in the Solid style is a steady light too, and has
  one. A drawing of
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
  99 percent. See [Fan level](fan-level.md) before using it.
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
  It only reads. See [USB screen](usb-screen.md).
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
