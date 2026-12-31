# Run unattended

Try the whole app with real keys, without touching the trackpad. Made-up touches go through the Trackpad module, the Host, the core and the action queue, and the keys arrive in one empty TextEdit window.

**It presses real keys. Run it yourself, and leave the Mac alone for the minute it takes.**

1. Sign with an identity of your own, one that stays the same for every build. This lists them:

   ```shell
   security find-identity -p codesigning
   ```

2. Build the app with it, copy it to `~/Applications/Input Manager.app`, and turn it on under Privacy & Security > "System & App Protection Override":

   ```shell
   SIGNING_IDENTITY="NAME OR HASH" scripts/package-app.sh
   ```

3. Quit Input Manager, TextEdit, **MacGesture and every other app for trackpad gestures**. Two of them would answer the same gesture. The script only knows MacGesture and checks for that one.
4. Start the run:

   ```shell
   SIGNING_IDENTITY="NAME OR HASH" scripts/try-live.sh
   ```

You see `RESULT: passed` twice: once for the guard, once for the keys. In between, each step says when its keys went out, counted from the moment the last finger was up. If a step fails, the run stops there and says why.

## What keeps it safe
- Right before each key, it checks that the screen is not locked, that no password field is open, that TextEdit is in front, and that its window is the test window. If one of these is wrong, it presses nothing and stops.
- This guard is tried first, with TextEdit closed: no key may get through.
- It never clicks, opens a link or shows Mission Control, and it does not open the real trackpad.
- It ends by itself after two minutes at the latest. **Ctrl-C does not end it:** that only stops the script, and the tool may press keys for up to 110 seconds more. To end it at once, click another window. It then presses nothing more.
- The clipboard is only used if everything on it can be given back. It says so if not, and leaves out copy and paste.

## What it changes
While it runs, a developer tool stands in for `~/Applications/Input Manager.app`, because the permission belongs to that place and name. Afterwards the new build of the app is there. What was there before is kept in `dist/before/`. All copies are made and compared before anything is replaced. If one is not complete, such as on a full disk, or if you stop the script before that, the installed app stays as it is. After that, the script puts the new build in place even if you stop it. If it was killed, the next run puts things right first.

Only one run can go on at a time.

If you stop the script by hand, TextEdit or its test file may stay open.

## If the clipboard matters to you
Everything on it is held in memory during the run and given back at the end. If the tool is killed in the middle, it is lost.
