# Changelog

What changed in each version, for the people who use this project.

In the same change that makes the difference, go to "Unreleased" below. Add a heading from the table, and under it a line that starts with `-`, such as `- Search by date.` Write what the user notices, not how you did it. How to release: [`docs/dev/releasing.md`](docs/dev/releasing.md).

| What happened | Write it under |
|---|---|
| Something new | `### Added` |
| Something works differently | `### Changed` |
| Something will be removed later | `### Deprecated` |
| Something is gone | `### Removed` |
| A bug is gone | `### Fixed` |
| A security hole is closed | `### Security` |

Add only the headings that you need.

## Unreleased

### Added
- Trackpad gestures with three, four and five fingers run actions: click, search, tabs, copy, paste, undo, Mission Control and more.
- A swipe with three or four fingers no longer scrolls the page. Scrolling does not wait while an action is running.
- "Reverse the mouse wheel" makes a mouse wheel scroll the classic way while "Natural scrolling" stays on for the trackpad.
- Changed keys: let a key do what another does, for each keyboard by itself, such as Windows and Alt on a PC keyboard. The keys come back when you quit.
- Letters, digits and the number pad can change too, if you allow Input Monitoring. The app asks only when you choose such a key, and reads no key you press.
- A window for all settings: an action for each gesture, keyboard shortcuts of your own, times, scrolling, links and opening at login.
- A panel at the menu bar icon switches the app and its parts on and off, and says what is missing. It looks and works like the Wi-Fi menu of macOS.
- An icon for the app, and one of three strokes for the menu bar.
- At the first start, your settings from MacGesture are taken over. MacGesture itself is left as it is.
- All settings are in one file that you can read and copy. A damaged one is kept, and the app says so.
- An action that something held up is dropped if you went to another app meanwhile, or after a second at the latest.
- Gestures work again by themselves after sleep, with another trackpad, after another user was at the Mac, and when the permission is given back.
- A trackpad that reports nonsense or falls silent is switched off, and the panel says so. Scrolling stays free.
- You can change the settings file by hand while the app runs. A damaged change is left alone, and the settings that you see in the window count.
- The app names what it cannot use in the settings file, and keeps a copy of the file before it replaces any of it. A read-only or locked file is never replaced.
- The log of macOS tells afterwards what the app did, without anything you selected, searched for or opened.
- If a search does nothing because of the clipboard or because it took too long, the panel says why.
- Pinching or spreading your fingers no longer opens or closes a tab, as it did in MacGesture. A swipe counts only if all fingers go the same way together.
- A single tap that waits for a second one no longer acts long after you lifted your fingers.
- A tap opens the link under the pointer even if an invisible window of another app lies over the screen.
