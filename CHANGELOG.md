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
- "Reverse the mouse wheel" in the menu makes a mouse wheel scroll the classic way while "Natural scrolling" stays on for the trackpad.
- A menu bar item switches the app and its parts on and off, and says what is missing.
- An action that something held up is dropped if you went to another app meanwhile, or after a second at the latest.
- If a search does nothing because of the clipboard or because it took too long, the menu says why.
