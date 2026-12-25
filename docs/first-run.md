# The first run on a NUC

From looking only to changing something, in the order that risks least.

1. Install Ember with its setup, or unzip it anywhere and keep the files together.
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
