# Make the pictures

Draw the panel and the settings window anew, after a change to how they look.

1. Let the tests draw them into a folder of your choice:

   ```shell
   PICTURES_FOLDER="$PWD/dist/pictures" scripts/test-mac.sh --filter PictureTests
   ```

   Each state of the panel and each page of the settings is there now, light and dark. The app draws them itself, in windows beside the screen and with made-up settings and keyboards. Nothing of your own is in them.
2. Look at all of them. A state that lost its notice shows here first.
3. Turn these into WebP with any tool that keeps the clear background, and put them into `docs/images/`:

| From the folder | In `docs/images/` | Size |
|---|---|---|
| `panel-running-light.png` and `-dark.png` | `panel-light.webp` and `-dark.webp` | As it is |
| `window-trackpad-light.png` and `-dark.png` | `window-light.webp` and `-dark.webp` | 1308 pixels wide |

The README shows the panel and the window at half that size, so they stay sharp on every screen.

The gestures in `docs/images/gestures/` and the icon in `docs/images/icon.svg` are SVG files written by hand. The app has its own icons in `mac/Resources/`, as full squares, since macOS rounds the corners itself.
