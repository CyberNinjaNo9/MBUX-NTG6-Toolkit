# RECIPE — Native 1920×720 Android Auto fullscreen (NTG6 / HU6 FUP4)

Field-verified, persisted on-disk, and **cold power-cycle verified** on a **2020 GLC (`X253`, HU6 High `549`, 10.25" `1920×720`, `apilevel/ntg6/081`, `DisplayType` enum `1`)** alongside CarPlay fullscreen, keeping OEM MBUX and 360° camera intact.

---

## 0. Why stream-config patching alone breaks right-side touch (root cause)

Disassembly of `RemoteUI` (`BuildID 54eb50bdcd49c540acad2bd6c82ed3408bfbd548`, stock md5 `efd5f66e5bafeb7ea4584ec49bf74769`), `libconn_aap.so` (`md5 19229dd0b6ad08a47967ac32f162af85`), `libconn_aap_video_ntg6.so` (`md5 e1d0ffeaac7368cf0d5fc4f5ff29e120`), and `libconn_carplay_video_cinemo_EGL.so` (`md5 cd81efc44b03b565e4070f3771f6ed81`) established:

1. **Neither `RemoteUI` nor `libconn_aap.so` scales or clips touch coordinates:**
   - `RemoteUI` (`CLoopbackService::processTouchScreenRawInputAction` `0x4974f4` → `android::CDeviceHandler::handleTouchScreenEvent` `0x44c474`) applies `(0, 0)` offset (`0x47a490`) and forwards raw `(posX, posY)` straight to `CAapManager::reportTouch`.
   - `libconn_aap.so` (`CAapManager::reportTouch` `0x16a7b4` → `InputSource::reportTouch` `0xbf104` → `InputSource::populateTouchEvent` `0xbe708`) copies raw `(x, y)` unmodified into the protobuf `TouchEvent` and advertises `tsWidth`/`tsHeight` unmodified in `InputSource::addDiscoveryInfo` (`0xbe57c`).
2. **Cinemo EGLStream surface size controls the MBUX touch hit-test rect:**
   - CarPlay (`libconn_carplay_video_cinemo_EGL.so` `0x3b80`) calls Cinemo `fetchUrl(..., 1920, 720)`.
   - Android Auto (`libconn_aap_video_ntg6.so`, `CGalVideoPlayerImpl::configVideoArea` `0x6ef4..0x7090`) calls `fetchUrl(..., width - horizontalMargin, height - verticalMargin)`.
   - Under `[ScreenInfo720]` (`1280×720`, even with anamorphic `pixelAspectRatio=1.5` and `tsWidth=1920`), Cinemo's EGLStream buffer stays `1280×720`, causing MBUX HMI to drop `TOUCH_DOWN` (`action=0`) outside `0..1280` (DLT confirmed zero `action=0` events >`1124` on right-1/3 taps while grabbed drags reached `1684`–`1798`).
3. **Native `1920×720` via `[ScreenInfo1080]` is already built into `libconn_aap.so` + `libconn_aap_video_ntg6.so`:**
   - `CAapManagerCore::parseAppConfig` (`0x15e954..0x15ee5c`) natively loops over `[ScreenInfo]`, `[ScreenInfo720]`, and **`[ScreenInfo1080]`**.
   - `CGalVideoSink::addSupportedConfigurations` (`0x1773d0..0x177710`) pushes `1920×1080` (`VideoCodecResolutionType=3`, validated by `VideoCodecResolutionType_IsValid` `0xea4d8`) to the front of the list with `horizontalMargin=0`, `verticalMargin=360`, `pixelAspectRatio=1.0`.
   - `CGalVideoPlayerImpl::configVideoArea` (`0x6f7c..0x7090`) crops `1920×1080` vertically (`top=180..bottom=900` → `720px`) and calls **`fetchUrl(..., 1920, 720)`** — matching CarPlay's exact `1920×720` EGLStream surface with sharp 1:1 square pixels (no anamorphic stretch).
   - `CGalVideoSinkCallbacks::sourceVideoConfigCallback` (`0x176df8..0x176e0c`) notifies `RemoteUI` with `(1920, 1080)`, which hits `0x455e78` (`mov w0, #2`, unregistered in `CVideoResolutionManager`). Patching `0x455e78` (`mov w0, #2` → `mov w0, #1`) routes `1920×1080` cleanly to `CVideoResolution720P`.

---

## 1. `RemoteUI` patch sites (`efd5f66e` build)

### `PROFILE=glc` — `DisplayType` enum 1 (2020 GLC 10.25", `1280×720` → `1920×720`, **field-verified**)

| Hex offset | Decimal | Original (`asm`) | Patched (`asm`) | Base64 | Purpose |
| --- | --- | --- | --- | --- | --- |
| `0x47a3a8` | `4694952` | `03 a0 80 52` (`mov w3, #1280`) | `03 f0 80 52` (`mov w3, #1920`) | `A/CAUg==` | `VideoResolution720P::generateStreamConfigurationImpl` enum-1 width (height at `0x47a3ac` already `720`) |
| `0x455e78` | `4546168` | `40 00 80 52` (`mov w0, #2`) | `20 00 80 52` (`mov w0, #1`) | `IACAUg==` | `CVideoResolutionManager` (`0x455e40`): map `1920×1080` (enum `2`) → `CVideoResolution720P` (enum `1`) |
| `0x474518` | `4670744` | `01 a0 80 52` (`mov w1, #1280`) | `01 f0 80 52` (`mov w1, #1920`) | `AfCAUg==` | `CConfigModifier::setDisplayConfiguration` enum-1 `DisplayInfo.displayWidth` |
| `0x474528` | `4670760` | `01 a0 80 52` (`mov w1, #1280`) | `01 f0 80 52` (`mov w1, #1920`) | `AfCAUg==` | `CConfigModifier::setDisplayConfiguration` enum-1 `TouchScreenInfo.tsWidth` |

*(Leave `0x474574` `[ScreenInfo720]` width at `1280` as a clean 720p fallback.)*

Verified checksums (enum 1):
- Stock `RemoteUI`: `efd5f66e5bafeb7ea4584ec49bf74769`
- CarPlay enum-1 only: `95ef4a4d58ec520259fc29b82fc08f46`
- CarPlay enum-1 + AA enum-1: `ab494ae7439dd601b4bccc04bc29bb89`

### `PROFILE=gle` — `DisplayType` enum 2 (GLE 12.3", `1280×704` → `1920×720`, **disassembly-verified; test via `test` bind-mount first**)

| Hex offset | Decimal | Original (`asm`) | Patched (`asm`) | Base64 | Purpose |
| --- | --- | --- | --- | --- | --- |
| `0x47a3e0` | `4695008` | `02 a0 80 52` (`mov w2, #1280`) | `02 f0 80 52` (`mov w2, #1920`) | `AvCAUg==` | `VideoResolution720P::generateStreamConfigurationImpl` enum-2 width |
| `0x47a3e4` | `4695012` | `01 58 80 52` (`mov w1, #704`) | `01 5a 80 52` (`mov w1, #720`) | `AVqAUg==` | `VideoResolution720P::generateStreamConfigurationImpl` enum-2 height |
| `0x455e78` | `4546168` | `40 00 80 52` (`mov w0, #2`) | `20 00 80 52` (`mov w0, #1`) | `IACAUg==` | `CVideoResolutionManager` (`0x455e40`): map `1920×1080` (enum `2`) → `CVideoResolution720P` (enum `1`) |
| `0x474590` | `4670864` | `02 58 80 52` (`mov w2, #704`) | `02 5a 80 52` (`mov w2, #720`) | `AlqAUg==` | `CConfigModifier::setDisplayConfiguration` enum-2 `DisplayInfo.displayHeight` |
| `0x474594` | `4670868` | `01 a0 80 52` (`mov w1, #1280`) | `01 f0 80 52` (`mov w1, #1920`) | `AfCAUg==` | `CConfigModifier::setDisplayConfiguration` enum-2 `DisplayInfo.displayWidth` |
| `0x4745a0` | `4670880` | `02 58 80 52` (`mov w2, #704`) | `02 5a 80 52` (`mov w2, #720`) | `AlqAUg==` | `CConfigModifier::setDisplayConfiguration` enum-2 `TouchScreenInfo.tsHeight` |
| `0x4745a4` | `4670884` | `01 a0 80 52` (`mov w1, #1280`) | `01 f0 80 52` (`mov w1, #1920`) | `AfCAUg==` | `CConfigModifier::setDisplayConfiguration` enum-2 `TouchScreenInfo.tsWidth` |

---

## 2. INI configuration (`/var/opt/remoteui/configuration/AndroidAuto/aap39.ini` & `aap36.ini`)

Set `tsWidth=1920`, `tsHeight=720` under `[TouchScreenInfo]`, `displayWidth=1920`, `displayHeight=720` under `[DisplayInfo]`, and append:

```ini
[ScreenInfo1080]
screenWidth=1920
screenHeight=720
stopClipping=false
fpsMax=60
density=240
actualDensity=200
decoderAdditionalDepth=0
pixelAspectRatio=1.0
horizontalMargin=0
verticalMargin=360
```

`CConfigModifier` updates INI files via `boost::property_tree` read-modify-write and preserves `[ScreenInfo1080]` across reconnects and full cold power cycles. On the Android phone, ensure **Android Auto → Developer settings → Video resolution** allows negotiation / up to 1080p (default on modern AA).

---

## 3. Running it

Works on either **stock** `RemoteUI` or **CarPlay-fullscreen-patched** `RemoteUI` (preserving CarPlay fullscreen and keeping `RemoteUI.orig` strictly stock):

```sh
PROFILE=glc bash mods/android-auto-fullscreen/aa-fullscreen.sh status   # read-only check
PROFILE=glc bash mods/android-auto-fullscreen/aa-fullscreen.sh ini      # backup + update aap39.ini / aap36.ini
PROFILE=glc bash mods/android-auto-fullscreen/aa-fullscreen.sh test     # non-persistent bind-mount test
# -> unplug Pi, plug in Android phone, verify 1920x720 video + right-1/3 touch + MBUX/camera round-trip
PROFILE=glc bash mods/android-auto-fullscreen/aa-fullscreen.sh persist  # permanent on-disk atomic swap
# -> cold power-cycle car/HU and verify both AA and CarPlay survive reboot
```

*(For GLE 12.3", substitute `PROFILE=gle` and always verify via `test` before `persist`.)*

---

## 4. Porting to a different `RemoteUI` build

1. Locate `"VideoResolution720P::generateStreamConfigurationImpl"` xref → update the DisplayType switch width/height `MOVZ` immediates to `1920` / `720`.
2. Locate `"Generate StreamConfiguration/TouchScreenOffset for VideoResolution(%i,%i)"` xref → follow the call to the resolution-bucket helper (`cmp w0,#800` / `cmp w2,#1280` / `cmp w2,#1920`, `cmp w1,#1080` → `mov w0,#2`) and change `mov w0,#2` (`40008052`) to `mov w0,#1` (`20008052`).
3. Locate `"setDisplayConfiguration"` + `"android::CConfigModifier"` xrefs → update `DisplayInfo` and `TouchScreenInfo` width/height `MOVZ` immediates in your DisplayType branch to `1920` / `720` (leaving `[ScreenInfo720]` at `1280`).
