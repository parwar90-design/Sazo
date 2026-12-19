# Sazo

Named for Sazgar. Turns the edges of your MacBook trackpad (or Magic Trackpad) into controls.

<img src="docs/settings.png" alt="Sazo settings window" width="420">

Default setup:

| Where | Gesture | Does |
|---|---|---|
| Right edge | slide up / down | Volume |
| Left edge | slide up / down | Screen brightness |
| Top edge | slide left / right | Keyboard light |
| Bottom edge | swipe left / right | Previous / next track |
| Top-right corner | double-tap | Mute |

Open Sazo to change what each edge does, the sensitivity, the edge width, the ticks, the corner tap, and Open at Login.
Closing the window keeps Sazo working. Click its Dock icon or the menu bar icon to open it again.

## Install

1. Unzip this folder.
2. Open **Terminal**, type `bash ` (with a space), drag `build.sh` into the window and press Return.
3. Turn on **Sazo** in System Settings → Privacy & Security → **Accessibility**.
   Remove the old **Rim** entry from that list too. Then quit Sazo and open it again.

The build script also removes the old Rim app.

## Notes

- After each rebuild, remove Sazo from the Accessibility list and add it again.
- If nothing happens, also turn Sazo on under Privacy & Security → **Input Monitoring**.
- If "Tap to click" is on, the corner double-tap also double-clicks wherever the pointer is.
- Sazo uses private Apple frameworks (MultitouchSupport and DisplayServices). A future macOS update could break it.
