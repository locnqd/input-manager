# Set up your gestures

This page takes you from the first start to gestures that do what you want, and helps when nothing happens. You need macOS 27 or later and a trackpad.

**Quit MacGesture and every other app for trackpad gestures first.** Otherwise each gesture acts twice. MacGesture opens again at the next login: remove it in System Settings, under General, Login Items.

## The first start

1. Put Input Manager into the folder `/Applications`, and open it. An icon of three strokes appears in the menu bar. There is none in the Dock.
2. Click the icon, then "Open Privacy & Security…".
3. Go to **System & App Protection Override** and turn Input Manager on. The page "Accessibility" is the wrong one: it does not list the app.
4. Click the icon again. After a few seconds, "Running" stands below "Trackpad gestures".

Without this permission, macOS does not let any app press keys for you, and no gesture works. It is a wide permission: an app that has it can read the screen and press keys in every app. Input Manager keeps no selected text and no addresses, and you can take the permission back on the same page at any time.

Did you use MacGesture on this Mac? Then its settings are taken over at the first start, and the panel says which. [What is taken over](../reference/settings-from-macgesture.md)

## What the gestures do at first

| Gesture | Action |
|---|---|
| Tap with 3 fingers | Search for the selected text, or open the link under the pointer |
| Tap with 4 fingers | New tab |
| Double tap with 4 fingers | Close tab |
| Triple tap with 4 fingers | Reopen the closed tab |
| Swipe up with 3 fingers | Mission Control |
| Swipe down with 3 fingers | App Exposé |
| Swipe up with 4 fingers | New tab |
| Swipe down with 4 fingers | Close tab |

They work in every app, and the action goes to the app in front. "Close tab" is ⌘W, which closes a window in many apps. A swipe counts only if all fingers go the same way together, so pinching does nothing. **A quick double tap with 4 fingers can count as a swipe if your fingers slide,** because the trackpad cannot tell it from a light flick. Give "Swipe down with 4 fingers" another action if that closes tabs by mistake.

macOS has its own swipes with 3 and 4 fingers. If both act, switch those of macOS off in System Settings, under Trackpad.

## Change a gesture

1. Click the icon, then "Settings…".
2. On the page "Trackpad", choose an action beside the gesture. It counts from the next touch.

For a key of your own, choose "Keyboard Shortcut", click "Record Shortcut…" and press the keys. Escape leaves it as it was.

If a double or triple tap has an action, a single tap has to wait to see whether another follows. Set both to "Do Nothing" for a single tap that acts at once.

## The other settings

| Page | Setting | What it does |
|---|---|---|
| Trackpad | Longest tap | Fingers that rest longer are no tap. Raise it if taps are missed |
| Trackpad | Movement | How far fingers may slide during a tap, as part of the trackpad |
| Trackpad | Time for the next tap | The second tap of a double tap must end within this time after the first. Lower it if a single tap feels slow |
| Trackpad | Hold back scrolling during swipes | Keeps the page still while you swipe with 3 or 4 fingers |
| Mouse | Reverse the mouse wheel | The wheel scrolls the classic way, and the trackpad keeps "Natural scrolling" |
| Keyboard | Changed keys | [A key does what another does](change-keys.md), for each keyboard by itself |
| App | Open at login | Works only while the app is in `/Applications`, not in a folder `Applications` of your own |
| App | Open links in the background | The window you are in stays in front when a gesture opens a link |

## When nothing happens

Click the icon first: the panel says what is wrong. A pale icon means that no gesture can work now.

| The panel says | Do this |
|---|---|
| Input Manager may not press keys yet | Steps 2 and 3 above. Is it on already? Turn it off and on again: macOS takes a new build for another app |
| No trackpad found | Connect the trackpad. The app looks every 5 seconds |
| Stopped after repeated faults, or another problem | Click "Try Again" |
| Search needs to read the clipboard | Click "Allow Reading the Clipboard…". The search copies the selected text for a moment, and then puts back what was there |
| The settings file has entries that Input Manager cannot use | Click "Show in Finder" and put the entries named there in order, or choose anew in the window |
| Your settings are not saved | Make room on the disk, or repair what it names, then click "Save Again" |
| Running, and still nothing happens | On the page "App", choose an action and click "Run in 2 Seconds", then go to another app. If that works, the touch was not taken for the gesture: raise "Longest tap" or "Movement". If it does not, click "Restart" beside "Touch detection" |

Where everything is kept: [the settings file](../reference/settings-file.md).
