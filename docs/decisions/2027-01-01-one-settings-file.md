# One settings file

**Question:** Where does the app keep what the user has chosen?

**Decision:** In one JSON file, `settings.json`, in the app's folder in Application Support. It has a version number and one section per module.

**Reasons:**
- One file can be read, copied to another Mac, compared and repaired by hand.
- The version number lets a later app understand an older file.
- Turned down: the preferences of macOS (`UserDefaults`). They are less work, but hard to look into, and a mistake in them is hard to see.
- Turned down: one file per module. Copying all settings would mean finding all files.

**What follows:**
- A file that cannot be read is kept under another name, and the app runs with the defaults. It never overwrites what it does not understand.
- The core never sees the file. It gets its numbers and actions from the app, and stays the same for as long as it lives: other settings mean a new core.
- What stands in the file, and what happens to a damaged one: [the settings file](../user/reference/settings-file.md).
