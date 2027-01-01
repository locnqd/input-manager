# Settings from MacGesture

This page lists what Input Manager takes over from MacGesture, and what it leaves out.

It happens once: at the very first start, when there is no [settings file](settings-file.md) yet. MacGesture's own settings are only read. Nothing is changed or deleted there, so you can go back at any time. To take them over again, quit Input Manager, move `settings.json` away and open the app.

**Quit MacGesture afterwards,** and switch off its opening at login. Otherwise each gesture acts twice.

## What is taken over

| In MacGesture | In Input Manager |
|---|---|
| Enabled | The switch at the top of the panel |
| Actions for one, two and three taps with 3, 4 and 5 fingers, and whether each group is on | The same on the page "Trackpad" |
| Actions for swipes up and down with 3 and 4 fingers, and whether each group is on | The same on the page "Trackpad" |
| Custom shortcuts of all of these | The same, also those not in use at the moment |
| Tap length and multi-tap window | "Longest tap" and "Time for the next tap", in milliseconds |
| Movement | "Movement", in percent. "Disabled" becomes 50 %, the most there is |
| Block scrolling during swipes | "Hold back scrolling during swipes" |
| Open links in background tab | "Open links in the background" on the page "App" |
| Invert mouse scrolling | "Reverse the mouse wheel" on the page "Mouse" |

What you never changed in MacGesture gets the defaults of Input Manager, which are those of MacGesture 4.5.3. The same goes for a value that makes no sense.

## What is left out

| In MacGesture | Why |
|---|---|
| Gestures with 4 fingers only in browsers | They work in every app here |
| Opening at login | macOS keeps this for each app. Input Manager has a switch of its own |
| The one action per number of fingers, from before version 4.5 | MacGesture 4.5 turned these into the actions for taps, which are taken over |
