# Fan level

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
