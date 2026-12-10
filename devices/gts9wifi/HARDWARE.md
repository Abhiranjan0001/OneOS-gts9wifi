# Samsung Galaxy Tab S9 Wi-Fi (`SM-X710` / `gts9wifi` / `SM8550`) — Hardware Inventory & Port Notes

Hardware profile derived from the `gts9wifi` (`kalama` / `SM8550`) kernel device tree and LineageOS/Samsung vendor configuration (`samsung-sm8550-tab`).

## Core Platform
- **Model / Codename:** `SM-X710` / `gts9wifi`
- **SoC:** Qualcomm Snapdragon 8 Gen 2 for Galaxy (`SM8550-AC` / `kalama`)
- **Kernel Basis:** Android GKI 5.15 (`android13-5.15` / Samsung `SM8550` kernel)
- **RAM:** 8 GB or 12 GB LPDDR5X
- **Storage:** 128 GB or 256 GB UFS + microSDXC
- **Connectivity:** Wi-Fi only (`ro.radio.noril=yes`, `ro.carrier=wifi-only`; **no cellular modem, no NFC**)

## GPU & Hardware Video (VPU)
- **GPU:** Qualcomm **Adreno 740** via `/dev/kgsl-3d0`
- **Linux GPU Stack:** Native **Mesa Turnip (`freedreno` + `kgsl` KMD) + Zink** (`GPU_BACKEND=turnip`, `TU_DEBUG=noubwc`), zero Bionic/libhybris in the graphics path
- **Hardware VPU:** Qualcomm `msm_vidc` on `/dev/video32` (decoder) and `/dev/video33` (encoder) with `libv4l2_msm_vidc.so` + patched VPU FFmpeg (`H.264`, `HEVC`, `VP9`, `AV1`)

## Display & Input
- **Panel:** 11.0-inch Dynamic AMOLED 2X, `2560×1600` native landscape on DRM `DSI-1`, up to `120 Hz`
- **Default Orientation:** `DISPLAY_ROTATION=0` (`normal` / `2560×1600` landscape on DRM `DSI-1`, matching the top camera & POGO keyboard pins)
- **DRM/KMS (`/dev/dri/card0`):** `msm_drm` (`qcom,sde-kms`) with `DSI-1`, USB-C `DP-1` DisplayPort Alt Mode (DeX), and `Virtual-1`/`Virtual-2` filtered via `drm_filter_virtual.so`
- **Backlight:** `/sys/class/backlight/panel0-backlight` (nominal 1..456 platform steps on stock panel calibration)
- **Touchscreen:** `sec_touchscreen` (`/dev/input/event9`, STMicroelectronics `fts1ba90a_gts9.bin`, `/sys/class/sec/tsp/enabled` woken via `2,1` when HWC stops; reports portrait `0..1599 × 0..2559` coordinates calibrated onto landscape `DSI-1` via `INPUT_TOUCH_CALIBRATION`)
- **S Pen (Wacom EMR):** `sec_e-pen` (`wacom,w90xx` Wacom digitizer, `HAS_PEN=1`), granted directly to the guest user (`seat0` udev rules + `WL_OUTPUT=DSI-1` in `kcminputrc`)
- **POGO Keyboard Cover:** `Vendor_04e8_Product_a035` (Samsung Book Cover Keyboard) supported natively via kernel HID + `libinput`

## Audio, Camera, Biometrics & Sensors
- **Audio:** Quad Cirrus Logic `CS35L45` speakers (`audio.primary.kalama.so`) + Samsung **Dolby Atmos DAX3** (`libswdap` / `x400-audiod` + `x400-pwbridge`)
- **Camera:** Rear 13 MP (`hynix_hi1337`) + Front 12 MP (`hynix_hi1337_front`) via `x400-camd` + `libcamera-oneos`
- **Fingerprint:** Optical under-display (`etspi,el7xx`, `ro.vendor.fingerprint.type=udfps_optical`, portrait sensor center `(800, 2374)` on `1600×2560`)
- **Flashlight:** Rear LED (`qcom,pm8350c-flash-led`, `/sys/class/leds/led:torch_0/brightness`)
- **Wi-Fi & Bluetooth:** Qualcomm FastConnect 7800 (`WCN7850` / `qca6490`). Wi-Fi runs natively via `NetworkManager` + `wpa_supplicant` on `wlan0`. Note: stock Android 13/14 firmware on `SM-X710` uses HIDL `android.hardware.bluetooth@1.1-service-qti`, whereas Android 15+ (One UI 7/8+) migrates to AIDL `android.hardware.bluetooth.IBluetoothHci/default` required by `oneos_bthci`.
- **GNSS / Proximity / NFC:** Hardware GNSS via `android.hardware.gnss.IGnss/default` + Wi-Fi WPS fallback; no proximity sensor (tablet SKU); no NFC hardware.

## CPU & Thermal
- `policy0`: Efficiency cores (Cortex-A510)
- `policy3`/`policy4`: Performance cores (Cortex-A715/A710)
- `policy7`: Prime core (Cortex-X3 @ up to `3.36 GHz`; `CPU_BIG_POLICY=policy7`, `THERMAL_STEP_FREQ=2649600`)

## Build & Deploy
```sh
# 1. Validate profile
sh linux/common/check-device.sh devices/gts9wifi/device.env

# 2. Build rootfs + guest/host binaries + Turnip + VPU FFmpeg + libcamera
sh linux/distros/plasma-mobile/build-all.sh --gzip

# 3. Pack zero-PC stage tarball for app-linux
sh linux/common/pack-stage.sh --device gts9wifi --distro plasma-mobile --output out/oneos-gts9wifi-stage.tar.gz

# 4. Or deploy directly over ADB + root
sh linux/common/deploy.sh --device gts9wifi --distro plasma-mobile
```
