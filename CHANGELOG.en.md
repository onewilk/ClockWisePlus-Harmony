# Changelog

[简体中文](CHANGELOG.md)

## 1.3.0 — 2026-12-15

Requires clock firmware v4.5 (new "external display" API: the phone pushes a 64×64 frame and the clock shows it for 2 minutes without writing to flash). With older firmware these features are still listed, greyed out with the reason.

### Added

- **Clock Animation**: a new entry on the Faces tab plays GIFs, animated WebP, videos and moving photos (still photos too) on the clock in a loop.
  - Media is decoded into intermediate frames once (videos are sampled at 10 fps, up to 10 seconds per clip with adjustable start and length), then framed (Fill / Fit, drag, pinch) and scaled to 64×64.
  - Color simplification computes one shared set of colors for all frames, so playback doesn't flicker. You can find a loop point automatically (the whole clip is used when it already loops), play back and forth, and pick 0.5×/1×/2× speed.
  - Optional time overlay (position, font, color, backing) drawn by the clock itself and updated every minute.
  - Frames are pushed by time and skipped when needed; about 7–11 fps in testing. The screen stays on while playing, and leaving the page stops playback and restores the clock face.
  - The current frame can be saved as a custom face (the clock can only store still faces).
- **Live preview on clock**: a new switch in the face editor and the pixel painter. Every stroke or time drag shows on the clock right away; nothing is saved or replaced, and leaving the page restores the face.
- **Try on Clock**: in the My Faces and import panels, see a face on the clock before applying it; closing the panel restores the original face.
- **Xiaoyi Skill temporary display** (requires app 1.3.0): `showOnClock` shows a picture (same formats as face backgrounds, or one of My Faces) on the clock for about 2 minutes, with an optional time overlay; `stopShowOnClock` restores the face right away. SKILL.md spells out the limits and suitable scenarios (preview before creating a face, weather and schedule reminders, messages and greetings, reminders, identifying a clock), and tells the agent to say so honestly when continuous updates or animation are requested.

### Fixed

- The "Current face" card was often stale: after switching faces, applying a face on the custom face page or importing a shared face, it still showed the old face, and the thumbnail didn't update when face 28 was replaced by another custom face. The card at the top of the custom face page is fixed too.

## 1.2.0 — 2026-12-11

### New

- **Drawing a background**: the Background card in the face editor has a new "Draw" button ("Edit pixels" when there is already a background), and the custom face page has "Draw new face". Modeled on common pixel art and bead pattern apps, it fits on one screen: the canvas as large as possible, then an option bar that follows the tool, a scrolling color bar and an icon toolbar (pen, eraser, fill, shapes, color picker, more), with undo and redo in the title bar. Draw with one finger and long-press to pick a color; use two fingers to zoom and move, and tap with two fingers to undo. Colors used in the picture have a small dot in the color bar; long-press one to replace it everywhere; the option bar has mirror drawing; the eraser brings back the original picture (black on a blank canvas), and with the eraser selected "Clear"/"Restore" asks first and returns the whole picture to the original, which can be undone; "More" has the grid, simplify colors (merging similar ones down to 8/16/32/64/128) and how-to notes. Photo backgrounds and saved faces can be touched up pixel by pixel.
- **Making faces with the Celia Skill** (needs app 1.2.0):
  - `createCustomFace` takes a background from the agent or an AI model plus our font, color, layout, backing, effect and position options, builds a .cwf, replaces face 28 on the clock straight away, keeps it in My Faces, and returns a preview image and the .cwf file. The background can be pixel text (an 8/16/32/64 square grid, up to 62 colors), an image (base64 or a granted file), a pixel-art image, a solid color, a gradient, or a face from My Faces or on the clock. A face on the clock that isn't in My Faces yet is kept there before it is replaced.
  - `getFaceOptions` lists the background formats and style options, and works out where the time will sit for a given style so the agent can plan the picture.
  - `exportMyFace` exports a face from My Faces as a .cwf file with a preview image.

## 1.1.0 — 2026-12-10

### New

- **Reading the face back from the clock** (firmware v4.42 or later): face 28 (Custom) in the Faces tab of clock settings, the current face card and the top of the custom face page now show the custom face actually saved on the clock instead of a fixed preview image. It is read fresh each time the page opens and never cached on the device, so faces changed from the clock's web page or mini program show up too. With firmware older than v4.42, the preview image is shown as before.
- **Read from clock**: the custom face page has a new "Read from clock" button. It opens the face saved on the clock in the preview sheet, where you can keep it in My Faces, edit it or share it. When that face is already in My Faces, the top card shows its name.
- **The Celia Skill now covers the whole app** except Wi-Fi setup and making faces from photos. It has 26 abilities, up from 7:
  - Clocks: find (cloud search or LAN scan), add, rename, remove from the app, and view every setting;
  - Settings: brightness and brightness mode, night mode and night hours, night brightness level, big clock color, light sensor reading, 12/24-hour time, time zone (city names, "东八区", UTC offsets and POSIX rules), screen orientation, plus time server, color channel order, phase, the clock web page's language and the auto brightness thresholds;
  - Faces: switch, auto change, rotation list, read the custom face saved on the clock, change its font, colors, layout, backing, effect and position (optionally saved as a copy), restore the default (a face not yet in My Faces is kept there first), and rename or delete faces in My Faces;
  - Maintenance: restart and clear Wi-Fi.

  Deleting, restoring the default, restarting and clearing Wi-Fi only happen after the user confirms. The Skill has to be imported on the Xiaoyi open platform before use, and its text is Chinese only.
- **The Skill states which app version it needs**: the Skill's scripts are installed with the app, so the description on the platform can be newer than the app on the phone. SKILL.md now uses `compatibility` to require app 1.1.0 or later and lists the seven abilities that 1.0.x has; every result carries `appVersion` and `skillVersion`, and the new `getAppInfo` lists the abilities of the app on this phone. When an older app can't run a new ability, the agent tells the user to update the app. The original seven abilities keep their parameters and meaning, so they still work with older apps.

### Improved

- Faces that use the legacy font 8 (FreeSans 20 pt) are treated as legacy faces: only the photo is previewed and the time style can't be edited, the same as in the clock's own face maker. Before, the font was silently swapped for the first one.

### Development

- Debug builds can call Skill methods directly without Celia; results go to the hilog tag `ClockSkill`. See technical note 13 in the README. Release builds ignore this.
- The Skill's parameter parsing (time zones, colors, face names, face styles and so on) lives in `entry/skills/clockwise-plus-pixel-clock/scripts/SkillArgs.ets`, with unit tests in `tools/logic_test.sh`.

## 1.0.0 — 2026-12-09

The first release, on [AppGallery](https://appgallery.huawei.com/app/detail?id=wilk.cp.next) for phones, tablets and PCs/2-in-1s: Wi-Fi setup, finding clocks, every setting, switching between the 28 faces and changing them automatically, a native custom face editor, My Faces, sending and receiving `.cwf` files, two-column layouts on tablets and PCs, and an English and Chinese interface. See the [README](README.en.md) for details.
