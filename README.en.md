# Pixel Clock · HarmonyOS client for ClockWise Plus

[简体中文](README.md)

A native HarmonyOS client (Stage model / ArkTS) for the [ClockWise Plus](https://topyuan.top/clock/) 64×64 pixel clock. Out of the box, you set the clock up by opening its LAN IP in a browser and filling in web forms. This app turns Wi-Fi setup, finding clocks, changing settings, switching faces and making custom faces into native screens that are ready to use.

**Get it**: [AppGallery](https://appgallery.huawei.com/app/detail?id=wilk.cp.next) (phones, tablets and PCs/2-in-1s) · **Changelog**: [CHANGELOG.en.md](CHANGELOG.en.md)

> This is an independent third-party open-source client. It is not affiliated with the author of the ClockWise Plus firmware or with the upstream ClockWise project. The clock firmware and the cloud search service are provided by the ClockWise Plus project.

- App name Pixel Clock (像素时钟 in Chinese), bundle name `wilk.cp.next`
- Runs on HarmonyOS 5.0.0(12) or later, on phones, tablets and PCs/2-in-1s
- UI in English and Simplified Chinese, following the system language

## Screenshots

### Phone

<p>
<img src="docs/screenshots/en/1_home.jpg" alt="Home: set up a new clock, clock faces, My Clocks, Nearby clocks" width="240">
<img src="docs/screenshots/en/2_faces.jpg" alt="Clock settings, Faces tab: current face, custom face, auto change" width="240">
<img src="docs/screenshots/en/3_face_list.jpg" alt="All 28 faces; tap one to switch right away" width="240">
</p>
<p>
<img src="docs/screenshots/en/4_config.jpg" alt="Clock settings, Settings tab: brightness and night hours, applied right away" width="240">
<img src="docs/screenshots/en/5_my_faces.jpg" alt="Custom face: face 28 and My Faces" width="240">
<img src="docs/screenshots/en/6_editor.jpg" alt="Face editor: drag the time, change the photo" width="240">
</p>

### Tablet (two columns in landscape)

<p>
<img src="docs/screenshots/en/tablet_1_home.jpg" alt="Tablet home: shortcuts and My Clocks on the left, Nearby clocks and manual connection on the right" width="440">
<img src="docs/screenshots/en/tablet_2_faces.jpg" alt="Tablet clock settings, Faces tab: current face and auto change on the left, face list on the right" width="440">
</p>
<p>
<img src="docs/screenshots/en/tablet_3_config.jpg" alt="Tablet clock settings, Settings tab in two columns" width="440">
<img src="docs/screenshots/en/tablet_4_my_faces.jpg" alt="Tablet custom face: create, import and restore default on the left, My Faces on the right" width="440">
</p>
<p>
<img src="docs/screenshots/en/tablet_5_editor.jpg" alt="Tablet face editor: preview always visible on the left, style options on the right" width="440">
</p>

These screenshots were taken on emulators connected to a simulated clock on the local machine (`127.0.0.1:8080`).

## Features

- **Wi-Fi setup for new clocks**: guides you to the system WLAN settings to join the clock's `-Clock-` hotspot, continues automatically once you're connected, and finishes the clock's setup page inside the app.
- **Find clocks**: cloud search (matches clocks behind the same public IP), a local network scan, or entering the IP by hand. Clocks you have used stay on the home screen and show whether they are online; if a clock gets a new IP, the app updates it by chip ID.
- **Clock settings**, in three tabs. Every change is written to the clock right away:
  - **Faces**: the current face, one-tap switching between 28 faces, how and how often faces change automatically, and which faces to rotate through.
  - **Settings**: brightness (ambient light / schedule / fixed) and light threshold calibration, night mode and big clock color, 12/24-hour time, time server, time zone (fixed offset or a POSIX daylight saving rule), screen orientation, LED color channel order and phase. Sliders are written when you let go, text fields when you press Enter. After writing, the app reads the values back and shows what the clock actually stored.
  - **Maintenance**: device info, firmware changelog, restart, clear Wi-Fi.
- **Custom face** (face 28, firmware v4.4 or later):
  - Native editor: pick a photo, drag to crop and pinch to zoom; set the time's position, layout, font (8 to choose from), colors, backing and one of 7 effects. The animated preview matches the clock pixel for pixel.
  - My Faces: faces you apply or save are kept on the device, so you can switch back to them, edit, rename, share or delete them any time.
  - `.cwf` face files: open them from Files with "Open with", or share them from a chat app to Pixel Clock; send a face to friends through the system share sheet. The files also work with the face maker on the clock's own web page.
  - Drawing: a one-screen pixel art editor with pen, eraser, fill, shapes and color picker; long-press to pick a color, pinch to zoom, tap with two fingers to undo; replace a color everywhere, simplify colors (merge similar ones) and mirror drawing; photo backgrounds and saved faces can be touched up pixel by pixel too, with the eraser bringing back the original.
  - Reading the face back from the clock (firmware v4.42 or later): face 28 in clock settings and on the custom face page shows the face actually saved on the clock, and "Read from clock" opens it in the preview sheet so you can keep, edit or share it. It is read fresh each time the page opens, never cached on the device.
  - Live preview on clock and Try on Clock (firmware v4.5 or later): in the editor and the painter, every stroke shows on the clock right away; in the My Faces and import panels, see a face on the clock before applying it. Neither writes to flash or replaces the face on the clock, and leaving the page or closing the panel restores it.
- **Clock Animation** (firmware v4.5 or later): play GIFs, animated WebP, videos and moving photos on the clock in a loop, with framing (Fill / Fit, drag, zoom), color simplification shared across all frames, automatic loop points, back-and-forth playback, speed and a time overlay. Frames are pushed by time and skipped when needed (about 7–11 fps in testing). The app has to stay open with the phone and clock on the same Wi-Fi, and leaving the page restores the face; the current frame can be saved as a custom face.
- **Works without a clock**: face previews still show, and switching options are greyed out with the reason. Custom faces (My Faces, creating, importing, sharing) don't need a clock.
- **Tablets and PCs**: when the content area is 840vp or wider (tablets in landscape, PC windows), the home screen, clock settings, custom face, editor and about pages switch to two columns, and back to one when the window gets narrower. On PCs, clickable items highlight when the mouse hovers over them.
- **Clock web page as a fallback**: "Web" on a clock card on the home screen opens the clock's own settings page inside the app, so new firmware features are still reachable before the app supports them.
- **Celia Skill** (`entry/skills/clockwise-plus-pixel-clock`): control the clock by talking or typing to Celia (Xiaoyi). It covers everything in the app except Wi-Fi setup: finding and adding clocks, every setting, switching faces and the rotation list, reading and restyling the custom face, managing My Faces, and restarting. From 1.2.0 it can also turn a background from the agent or an AI model (pixel text, an image, a solid color or a gradient) plus font, color and position options into a face and put it on the clock straight away, and from 1.3.0 it can show a picture on the clock for about 2 minutes (firmware v4.5 or later). Restarting, clearing Wi-Fi and deleting only happen after the user confirms. The Skill has to be imported on the Xiaoyi open platform before use, needs Pixel Clock 1.1.0 or later on the phone, and its text is Chinese only.
- **English and Chinese**: Simplified Chinese when the system language is Chinese, English for any other language. There is no language switch inside the app; if you change the system language while the app is open, the app follows.
- **Clocks online worldwide**: "Help & about" links to a map of running clocks around the world (provided by the firmware author).

The app talks directly to clocks on your local network. It has no accounts and collects no personal information; cloud search calls the lookup service provided by the firmware author. See the [privacy policy draft](docs/privacy-policy.md) (in Chinese).

## Build

Open the project in DevEco Studio, set up your own signing in `File → Project Structure → Signing Configs`, then run it. The `build-profile.json5` in the repository has no signing config; keep your signing materials local and never commit them.

From the command line (uses the hvigor, node, JBR and SDK that come with DevEco Studio):

```bash
./scripts/build.sh                                        # debug HAP
./scripts/build.sh default release                        # release HAP
TASK=assembleApp ./scripts/build.sh default release       # .app for AppGallery (set up release signing locally first)
./tools/logic_test.sh                                     # logic unit tests
./tools/cwf_compat_test.sh                                # compares custom faces with the clock's face maker byte by byte and frame by frame (needs internet)
python3 tools/i18n_check.py                               # checks that English and Chinese strings match and no Chinese is left in the code
python3 tools/make_icon.py                                # regenerates the layered icon and the store icons
```

## Project structure

```
entry/src/main/ets/
├── entryability/
│   ├── EntryAbility.ets       # startup; receives .cwf files opened or shared from other apps
│   ├── SkillDebug.ets         # debug builds only: call the Skill without Celia (see technical note 13)
│   └── DisplayProbe.ets       # debug builds only: measure external display frame rate (__fps)
├── common/
│   ├── I18n.ets               # UI text: tr('key', args...), reads the English and Chinese strings in resources
│   ├── Ui.ets                 # toasts / navigation / in-app web pages, all through UIContext
│   ├── CwfFiles.ets           # .cwf reading and writing, system share
│   ├── CwfPainter.ets         # 64×64 frame drawing, photo decoding and cropping, thumbnails
│   ├── SlotFace.ets           # reads back the face saved in slot 28 and makes its thumbnail
│   ├── AnimationSource.ets    # Clock Animation media: GIF / video / moving photo decoded into intermediate frames
│   └── AnimationProcessor.ets # scales intermediate frames to 64×64 with the chosen framing
├── components/
│   ├── UI.ets                 # dark theme cards, segmented controls, sliders, title bar, tags and so on
│   ├── FaceCover.ets          # face covers, face content notice
│   ├── ColorRow.ets           # color picker (default / presets / custom RGB)
│   └── LiveRow.ets            # the "Live preview on clock" switch
├── model/
│   ├── ClockConfig.ets        # config fields, response header parsing, checks before writing, UTC offset / POSIX, RGB565
│   ├── Faces.ets              # metadata for the 28 faces
│   ├── CustomFace.ets         # .cwf encoding and decoding, photo quantization, time layout and effect rendering (ported from the clock's face maker)
│   ├── PixelArt.ets           # pixel art: pen, line, rectangle, ellipse, fill, undo, conversion to a 256-color background
│   ├── DisplayFrame.ets       # external display: time overlay header, frame packing, shared-palette reduction, loop finding, timeline (unit tested)
│   └── Route.ets              # page parameters
├── service/
│   ├── ClockHttp.ets          # HTTP wrapper that keeps response headers
│   ├── ClockService.ets       # get / set / read / restart / erase, address checks
│   ├── ConfigDiff.ets         # writes only the fields that changed
│   ├── DiscoveryService.ets   # cloud search + subnet scan
│   ├── NetBinding.ets         # setAppNet bind / restore
│   ├── CustomFaceService.ets  # /custom-clockface/slot upload, read back, restore default
│   ├── FaceLibrary.ets        # My Faces: .cwf files saved on the device
│   ├── DisplayService.ets     # /display/frame, /display/heartbeat: external display
│   ├── LiveDisplay.ets        # live preview and Try on Clock: latest frame only, heartbeats, restore on exit
│   ├── AnimationPlayer.ets    # Clock Animation playback: push by time, skip frames, pause, measure fps
│   └── DeviceStore.ets        # saved clocks
└── pages/
    ├── Index.ets              # home: My Clocks / Nearby clocks / manual IP
    ├── ProvisionPage.ets      # Wi-Fi setup wizard
    ├── ConfigPage.ets         # clock settings: Faces / Settings / Maintenance
    ├── CustomFacePage.ets     # custom face: My Faces, import .cwf, restore default
    ├── CustomFaceEditorPage.ets # face editor
    ├── PixelPainterPage.ets   # drawing a background (64×64 pixel art)
    ├── ClockAnimationPage.ets # Clock Animation
    ├── DeviceWebPage.ets      # in-app web page (the clock's own page and all external links)
    └── AboutPage.ets          # help, FAQ, privacy, links
entry/src/main/resources/
├── base/element/              # English strings (the fallback when the system language isn't Chinese)
└── zh_CN/element/             # Simplified Chinese strings
docs/                          # privacy policy draft, screenshots, store icons
tools/                         # icon generation, i18n check, logic tests, face compatibility test
scripts/build.sh               # command-line build
entry/skills/clockwise-plus-pixel-clock/
├── SKILL.md                   # Celia Skill description: abilities, parameters, procedures, safety rules
├── references/clis/           # definition of ohos-arkTSScript
└── scripts/
    ├── ClockSkill.ets         # Skill entry; each public method is one ability
    ├── SkillArgs.ets          # parsing for time zones, colors, face names, face styles, pixel text and so on (unit tested)
    └── FaceBuilder.ets        # building faces: image decoding and sampling, preview images, exported files
```

## Technical notes

1. **Settings live in response headers**: `GET /get` returns `204` with every field in the response headers. Header names are case-insensitive, so `ClockConfig.pick()` matches them case-insensitively.
2. **`/set` barely checks its input**: `autoBright` must be a 9-character value such as `0030,2000`; `autoInterval` only accepts 0 or a multiple of 10 from 10 to 1440; a `+` in the form is read as a space; an empty string counts as not sent. So the app checks values with `ClockConfig.validate()` before writing and reads them back afterwards.
3. **The three time zone fields are sent together**: `timemode` / `sqtext` / `posix`. The firmware actually uses `posix`. The name part of a POSIX string may only contain letters, digits and `+-`, so half-hour zones are written as `<+0530>-5:30`. When you switch from a daylight saving rule back to a fixed offset, `posix` has to be generated again.
4. **The app can't join Wi-Fi by itself**: third-party apps can't get `SET_WIFI_CONFIG` or `MANAGE_WIFI_CONNECTION`, so the app opens the system WLAN settings and polls the SSID to continue automatically.
5. **HTTP doesn't get through after joining the hotspot**: the hotspot has no internet access, so the system may keep cellular as the default route. `connection.setAppNet()` pins the process to Wi-Fi. Always restore it when leaving the setup page, or the whole app loses its network once the hotspot goes away.
6. **The device API has no authentication and uses plain HTTP**, so use it only on trusted local networks.
7. **Custom face protocol**: `POST /custom-clockface/slot` (header `X-Clockface-Editor: 1`; the body is the raw .cwf bytes and must be 4620, 4624, 4626 or 4628 bytes). The response header `X-Clockface-Deferred: 1` means the face will show once night big clock mode ends; on failure the response body is an error code. `DELETE` on the same path restores the default; from firmware v4.42, `GET` on the same path reads back the saved .cwf (200 with the file, 204 when nothing is saved, 404 on older firmware). There is no screenshot API. Font 8 (FreeSans 20 pt) and CWF1–3 are legacy formats: only the photo is previewed and the time style can't be edited, the same as in the clock's face maker. The .cwf format is described in the header comment of `model/CustomFace.ets`; after the clock's face maker script changes, run `tools/cwf_compat_test.sh` first.
8. **"Open with" for files**: in `module.json5`, the `viewData` uris need `type` (a custom UTD) and `"linkFeature": "FileOpen"`; system share (`sendData`) uses `utd`.
9. **ArkUI pitfalls**: parameters that change in a child component need `@Prop`, and `@Builder` parameters passed by value don't refresh with state; the target size in `drawImage(ImageBitmap, …)` is in physical pixels; with `PinchGesture` and `PanGesture` in an exclusive group, pinch never fires (the editor tracks touch points itself instead).
10. **UI text comes from resources**: English in `resources/base` (the fallback) and Simplified Chinese in `zh_CN`. Code uses `tr('key', args...)`, with `%s` as the only placeholder. Module-level constants are evaluated before `initI18n()`, so any that contain text are written as functions. When the system language changes, `EntryAbility.onConfigurationUpdate` reloads the home page. Run `tools/i18n_check.py` after changing any text.
11. **ClockWise Plus firmware only**: the upstream ClockWise firmware has a different API (version header `CW_FW_VERSION`, `/set` takes one URL parameter per request, no face switching), so it isn't supported for now.
12. **Skill and app versions**: the Skill's scripts are installed with the app, so the SKILL.md on the Xiaoyi platform can be newer than the app on a user's phone. Existing methods may only gain parameters at the end, never change meaning; new abilities state the lowest app version in SKILL.md (`compatibility` and the domain notes). The script's `SKILL_VERSION` and the `skillProfiles` version in `module.json5` follow the app version. Every result carries `appVersion`, and when an older app can't run a new method, the agent follows the SOP and asks the user to update.
13. **Debugging the Skill on a device**: the Xiaoyi platform has no local way to trigger a Skill. Debug builds can call a Skill method directly; the parameters are a JSON array of strings matching arg1, arg2…, and the result is logged under the hilog tag `ClockSkill`: `hdc shell "aa start -b wilk.cp.next -a EntryAbility --ps skillFn setBrightness --ps skillArgs '[\"30\",\"\"]'"`, then `hdc shell hilog -x -T ClockSkill`. Release builds ignore it.
14. **External display** (firmware v4.5): the body of `PUT /display/frame` is 64×64 RGB565, little-endian, row by row, 8192 bytes, with an optional `X-Display-Clock: x,y,font,layout,backing,color,backingColor` header (values as in .cwf; omit it for no time overlay). Each frame or `POST /display/heartbeat` renews a 120-second timeout; on expiry the clock restores its face and heartbeats return 409; `DELETE /display/frame` restores it right away. Frames live only in RAM, and night screen-off or big clock take precedence. Measured with a phone and a real clock: about 90–150 ms per frame, 7–11 fps, the time overlay costs almost nothing, and two parallel connections are unreliable; the clock's Wi-Fi power saving keeps ping around 100 ms. The heartbeat is an empty POST: passing an empty string as the body makes the network library report a parameter error, so pass undefined. Debug builds can rerun the measurement with `aa start … --ps skillFn __fps`. HarmonyOS has no continuous-task type that fits pushing frames to a clock, so animations only play while the app is in the foreground and the Skill shows a single frame. For Clock Animation media: frames taken from phone videos and moving photos are HDR (10-bit), and `drawImage` draws nothing with them (the log says "The width and height exceed the limit size"), so call `toSdr()` and then `convertPixelFormat(RGBA_8888)` first. The system calls `MediaAssetDataHandler.onDataPrepared` for moving photos without binding `this`, so don't use `this` in that callback. URIs from the system photo picker carry temporary authorization, so `getAssets` and `requestMovingPhoto` need no gallery permission.

## Credits and notices

- [ClockWise](https://github.com/jnthas/clockwise) (MIT): the upstream open-source clock firmware.
- [ClockWise Plus](https://topyuan.top/clock/): the firmware, cloud search service and device documentation this app works with.
- The face names and the face previews in `entry/src/main/resources/rawfile/faces/` come from the ClockWise Plus documentation site. The faces were made by hobbyists online, and some use characters and logos from games, anime and brands; their copyrights belong to their respective owners. They are provided for learning and fun only.
- In `model/CustomFace.ets`, the .cwf format, font bitmaps, time layout and effects are ported from the face maker script on the clock's own web page, so that the result matches the clock pixel for pixel. That logic belongs to its original author.

If you hold rights to any of the above and object to how it is used here, please open an issue and it will be dealt with promptly.

## License

Apart from the third-party content listed under "Credits and notices" above, the code in this project is released under the [MIT](LICENSE) license.
