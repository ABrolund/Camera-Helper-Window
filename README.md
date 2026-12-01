# Camera Helper Window

A small macOS background helper that automatically shows a floating, mirrored camera window as soon as **any camera** is used by an application.

## Behavior

- Any camera becomes active → the preview appears.
- The preview always stays on top.
- The window sits at the top center of the widest connected screen.
- The image is mirrored, 16:9, with rounded corners.
- The window can be moved with the mouse.
- When the camera is no longer in use, the window disappears after about five to six seconds.
- If several cameras are active at the same time, the camera reported first by macOS wins.
- If the first camera is turned off while another one is active, the preview switches automatically.
- No administrator rights are required.

Camera types tested with the original prototype:

- external USB camera
- built-in MacBook camera
- iPhone Continuity Camera
- Desk View Camera

**Note:** The original Swift prototype was successfully tested on the target Mac with a USB camera and Microsoft Teams. This generalized version, built as an app, could not be compiled or run on real macOS hardware in the Linux build environment. The first build and test must therefore be done on the Mac.

## Requirements

- macOS 14 or later
- Swift 5.10 or later; the environment was previously tested with Swift 6.4
- Camera access for **Camera Helper Window**
- No additional packages and no administrator rights

Check the Swift version:

```bash
swift --version
```

## Installation

Clone the repository and change into the directory:

```bash
git clone https://github.com/ABrolund/Camera-Helper-Window.git
cd Camera-Helper-Window
```

Make the installer executable and run it:

```bash
chmod +x scripts/*.sh
./scripts/install.sh
```

The installer does the following:

- It builds a release version with Swift Package Manager.
- It creates `Camera Helper Window.app` with a local ad-hoc signature.
- It copies the app to `~/Applications/`.
- It installs a LaunchAgent in `~/Library/LaunchAgents/`.
- It starts the background helper immediately and at every future login.

On first launch, macOS asks for camera access. Please **allow** it. If no prompt appears:

1. Open **System Settings**.
2. Open **Privacy & Security → Camera**.
3. Enable **Camera Helper Window**.

Then restart the helper:

```bash
launchctl kickstart -k "gui/$(id -u)/com.andreasbrolund.CameraHelperWindow"
```

## Manual build without installation

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open "dist/Camera Helper Window.app"
```

The build is then located here:

```text
dist/Camera Helper Window.app
```

## Uninstall

```bash
./scripts/uninstall.sh
```

The log files are intentionally kept and can be deleted manually if needed:

```bash
rm -f ~/Library/Logs/CameraHelperWindow.log
rm -f ~/Library/Logs/CameraHelperWindow.error.log
```

## Configuration

The central settings are located in:

```text
Sources/CameraHelperWindow/ApplicationController.swift
```

Key values:

| Setting | Default | Meaning |
|---|---|---|
| `previewWidth` | `320` | Width of the preview window in points |
| `topMargin` | `0` | Distance from the top of the visible screen area |
| `cornerRadius` | `10` | Rounding of the window corners |
| `checkInterval` | `5.0` | Seconds between activity checks |
| `probePause` | `0.8` | Duration of the short internal capture pause |
| `monitorInterval` | `1.0` | Check interval while no window is visible |

After a change, reinstall:

```bash
./scripts/install.sh
```

## Why the preview pauses briefly at regular intervals

The preview uses the camera itself. As a result, macOS keeps reporting the camera as active, even if Teams, FaceTime, Zoom, or another application has already turned it off.

Therefore, every five seconds the helper stops its own capture for 0.8 seconds and then uses CoreMediaIO to check whether another application is still using the camera. The last frame stays visible during this time, so the window should not flicker.

## Logs and troubleshooting

Standard log:

```bash
tail -f ~/Library/Logs/CameraHelperWindow.log
```

Error log:

```bash
tail -f ~/Library/Logs/CameraHelperWindow.error.log
```

LaunchAgent status:

```bash
launchctl print "gui/$(id -u)/com.andreasbrolund.CameraHelperWindow"
```

### Window does not appear

- Check whether the app has camera access.
- Check whether the camera is really active in the application being used.
- Check both log files.
- Restart the helper with the `launchctl kickstart` command shown above.

### Window does not disappear

If CoreMediaIO updates more slowly on a particular Mac, increase `probePause`, for example from `0.8` to `1.2`, and run `./scripts/install.sh` again.

### Build fails

Save the complete terminal output. The following are especially important:

```bash
swift --version
sw_vers
```

## Project structure

```text
.
├── Package.swift
├── README.md
├── LICENSE
├── Resources
│   └── Info.plist
├── scripts
│   ├── build-app.sh
│   ├── install.sh
│   └── uninstall.sh
└── Sources
    └── CameraHelperWindow
        ├── ApplicationController.swift
        ├── CameraDeviceMonitor.swift
        ├── PreviewWindowController.swift
        └── main.swift
```

## Privacy

- No images are stored.
- No camera images or usage data are transmitted.
- Image processing happens exclusively locally in memory.
- The logs only contain timestamps, camera names, and state changes.

## License

MIT License – see [LICENSE](LICENSE).
