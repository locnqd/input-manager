# Change what a key does

Let a key do what another key does, on one keyboard and not on the others. The example makes a PC keyboard feel like one from Apple.

## Swap Windows and Alt

On a PC keyboard, macOS takes Windows for Command and Alt for Option. They lie the other way round than on a Mac.

1. Click the icon in the menu bar, then "Settings…", and go to the page "Keyboard".
2. Switch "Changed keys" on.
3. Find the PC keyboard and click "Change a Key…" below its name.
4. Click the left field and press the left Windows key. "Left Command ⌘" appears.
5. Click the right field and press the left Alt key. "Left Option ⌥" appears, and the change counts.
6. Do the same the other way: Alt becomes Command.

Left and right are keys of their own. Repeat the steps for the right side if you use it.

To change a line, click one of its fields. To remove it, click the minus sign.

## What to know

- **It counts while Input Manager runs.** When you quit it, switch it off or hand the Mac to another user, each key does again what it did. After sleep, or when you plug the keyboard in again, the changes are back within a few seconds.
- **A keyboard is known by its maker and model.** Two of the same model share their changes. Some keyboards do not say what they are, and the app leaves those alone.
- **Nothing happens when you press a key?** Then macOS does not hand it over, and it cannot be changed. That is so for fn and for some keys with a picture, such as the one for brightness. Click the field again to cancel.
- **Caps Lock** has to be off at the end, so the field may ask you to press it twice.
- **A note warns you** when no key of the keyboard gives Command, Escape, Return, Delete or Space any more. It does not stop you.
- **Another program changes keys too?** Its changes stay. If both change the same key, yours counts while Input Manager runs.

## Letters, digits and the number pad need a permission

macOS lets an app change these keys only if you allow it **Input Monitoring**: letters, digits, signs such as the comma, and most of the number pad. Modifier keys, Escape, Return, Space, Tab, Caps Lock, the function keys and the arrows do not need it.

That permission is wide: an app that has it can read every key that you press, in all apps. **Input Manager reads none, with or without it.** It tells macOS once which key becomes which, and macOS does the rest.

- **The app asks only when you want it to.** The page explains the permission once you choose such a key. macOS asks after you click "Let macOS Ask…". If you refuse, the app does not ask again.
- **Without it,** your change is saved and waits. All other changes count.
- **To allow it later,** click "Open Input Monitoring…" on the page, or go to System Settings, Privacy & Security, Input Monitoring, and switch Input Manager on. Apple describes it [here](https://support.apple.com/guide/mac-help/control-access-to-input-monitoring-on-mac-mchl4cedafb6/mac).
- **To take it back,** switch it off in the same place. The letters do again what they did, and the other changes go on.

If nothing changes within a few seconds, quit Input Manager and open it again. macOS may not tell an app that runs.

## When a key is stuck

If you can still use the mouse, switch "Changed keys" off in the panel. That gives all keys back.

Did the app end without giving them back, such as after a crash? One of these helps:

- Open Input Manager again. It knows what it had changed, and takes it back.
- Unplug the keyboard and plug it in again. macOS forgets its changes then.
- Restart the Mac. That helps with the built-in keyboard too.
- Run this in Terminal. It clears all changed keys of all keyboards, also those of other programs:

  ```shell
  hidutil property --set '{"UserKeyMapping":[]}'
  ```

## When the page or the panel says something

| It says | Do this |
|---|---|
| "1 key needs Input Monitoring" | See [above](#letters-digits-and-the-number-pad-need-a-permission), or remove that change |
| "macOS refused the changes" | Unplug the keyboard and plug it in again, then click "Try Again" in the panel |
| "another program is in the way" | Another program changed a key for which Input Manager has no permission, or in a way that it does not understand. Yours wait, so that the other changes do not get lost. Allow Input Monitoring, or switch the other program's changes off |
| "the changes cannot be noted down" | The app notes what it changes, to take it back after a crash. Make room on the disk or allow writing in the folder of the [settings file](../reference/settings-file.md) |
