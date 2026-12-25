# USB screen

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
