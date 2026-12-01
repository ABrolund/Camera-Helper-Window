// ApplicationController.swift
// Camera Helper Window
//
// Central coordinator of the helper.
//
// Overview of the detection cycle:
// 1. While hidden, poll CoreMediaIO every `monitorInterval` seconds.
// 2. As soon as any camera is in use, open the same camera and show the preview.
// 3. While showing, every `checkInterval` seconds run a "probe":
//    - pause the helper's own capture for `probePause` seconds,
//    - check whether another application still uses a camera,
//    - resume, switch camera, or hide the window accordingly.
//
// The probe is necessary because the preview itself keeps the camera busy,
// so without pausing, the camera would never be reported as "off".

import AppKit
import AVFoundation

/// Central settings. For size or timing changes, only these values need
/// to be adjusted.
private enum Configuration {
    /// Width of the preview window in points. The height follows from 16:9.
    static let previewWidth: CGFloat = 320

    /// Gap between the top of the visible screen area and the window.
    static let topMargin: CGFloat = 0

    /// Radius of the rounded window corners in points.
    static let cornerRadius: CGFloat = 10

    /// Interval between two checks whether another app is still using the camera.
    static let checkInterval: TimeInterval = 5.0

    /// Duration for which the helper's own session is stopped. During this time
    /// CoreMediaIO can reliably detect whether only the helper was using the camera.
    static let probePause: TimeInterval = 0.8

    /// Polling interval of the main timer (also used while the window is hidden).
    static let monitorInterval: TimeInterval = 1.0
}

/// Controls the application lifecycle and the detection logic.
final class ApplicationController: NSObject, NSApplicationDelegate {

    /// Internal state machine of the helper.
    ///
    /// - `hidden`: No preview, waiting for any camera to become active.
    /// - `starting`: Camera session is being opened asynchronously.
    /// - `showing`: Preview is visible and streaming.
    /// - `probing`: Own capture paused to check for other camera users.
    private enum State {
        case hidden
        case starting(CameraDevice)
        case showing(CameraDevice)
        case probing(CameraDevice)
    }

    /// Reads camera activity from CoreMediaIO.
    private let cameraMonitor = CameraDeviceMonitor()

    /// Window and capture session. Created lazily so that no camera or window
    /// resources are allocated before camera permission is granted.
    private lazy var previewController = PreviewWindowController(
        previewWidth: Configuration.previewWidth,
        topMargin: Configuration.topMargin,
        cornerRadius: Configuration.cornerRadius
    )

    /// Current state of the state machine (always accessed on the main thread).
    private var state: State = .hidden

    /// Repeating timer that drives `tick()`.
    private var timer: Timer?

    /// Time of the last probe; used to enforce `checkInterval`.
    private var lastProbe = Date.distantPast

    /// Called by AppKit once the app has finished launching.
    func applicationDidFinishLaunching(_ notification: Notification) {
        requestCameraAccessAndStart()
    }

    /// Called by AppKit before the app quits; stops the polling timer.
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    // MARK: - Permission and monitoring

    /// Ensures camera permission is available, then starts monitoring.
    ///
    /// Without permission the helper cannot show a preview, so it quits
    /// and writes a hint to the log instead of running uselessly.
    private func requestCameraAccessAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            // Permission already granted earlier: start right away.
            beginMonitoring()

        case .notDetermined:
            // First launch: macOS shows the permission prompt.
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                // The callback arrives on an arbitrary queue; switch to main.
                DispatchQueue.main.async {
                    if granted {
                        self?.beginMonitoring()
                    } else {
                        AppLog.write("No camera access. Application will quit.")
                        NSApplication.shared.terminate(nil)
                    }
                }
            }

        case .denied, .restricted:
            // User denied access, or it is blocked by a device policy (MDM).
            AppLog.write(
                "Camera access missing. Please allow it under Privacy & Security > Camera."
            )
            NSApplication.shared.terminate(nil)

        @unknown default:
            // Future macOS versions may add new states; fail safely.
            AppLog.write("Unknown camera permission status.")
            NSApplication.shared.terminate(nil)
        }
    }

    /// Starts the repeating timer that drives the state machine.
    private func beginMonitoring() {
        // Guard against starting a second timer.
        guard timer == nil else { return }

        // The timer runs on the main run loop, so `tick()` runs on main.
        timer = Timer.scheduledTimer(
            withTimeInterval: Configuration.monitorInterval,
            repeats: true
        ) { [weak self] _ in
            self?.tick()
        }

        AppLog.write("Running. Waiting for an active camera.")

        // Run one tick immediately so an already active camera is detected
        // without waiting for the first timer interval.
        tick()
    }

    /// One step of the state machine, called once per `monitorInterval`.
    private func tick() {
        switch state {
        case .hidden:
            // If several cameras are active at the same time, the first one
            // reported by CoreMediaIO wins.
            if let firstActiveCamera = cameraMonitor.activeCameras().first {
                startPreview(for: firstActiveCamera)
            }

        case .showing(let camera):
            // Only probe after `checkInterval` has elapsed since the last probe.
            guard Date().timeIntervalSince(lastProbe) >= Configuration.checkInterval else {
                return
            }
            probe(camera)

        case .starting, .probing:
            // Asynchronous states are not started again in parallel.
            break
        }
    }

    // MARK: - Preview logic

    /// Opens the given camera and shows the preview window.
    ///
    /// - Parameter camera: The camera that another application just activated.
    private func startPreview(for camera: CameraDevice) {
        // Block further ticks from starting a second session meanwhile.
        state = .starting(camera)

        previewController.startPreview(for: camera) { [weak self] success in
            guard let self else { return }

            if success {
                // Preview is live; start the probe countdown from now.
                self.state = .showing(camera)
                self.lastProbe = Date()
                AppLog.write("Camera ON: \(camera.name) - window shown.")
            } else {
                // Opening failed (e.g. device busy or unplugged); retry on next tick.
                self.state = .hidden
                AppLog.write("Camera could not be opened: \(camera.name)")
            }
        }
    }

    /// Pauses the helper's own capture to find out whether others still use a camera.
    ///
    /// - Parameter camera: The camera currently shown in the preview.
    private func probe(_ camera: CameraDevice) {
        state = .probing(camera)
        lastProbe = Date()

        // Stop own capture first; the last frame stays visible in the window.
        previewController.pausePreview { [weak self] in
            guard let self else { return }

            // Give CoreMediaIO time to update the "running somewhere" flag.
            DispatchQueue.main.asyncAfter(deadline: .now() + Configuration.probePause) {
                self.finishProbe(previousCamera: camera)
            }
        }
    }

    /// Evaluates the probe result and decides how to continue.
    ///
    /// Three outcomes are possible: keep the preview, switch to another
    /// camera, or hide the window.
    ///
    /// - Parameter previousCamera: The camera shown before the probe.
    private func finishProbe(previousCamera: CameraDevice) {
        // Our own session is paused, so this list contains only cameras
        // used by OTHER applications.
        let activeCameras = cameraMonitor.activeCameras()

        // The previous camera is still being used by another application.
        if activeCameras.contains(where: { self.sameCamera($0, previousCamera) }) {
            previewController.resumePreview()
            state = .showing(previousCamera)
            return
        }

        // The previous camera is off, but another camera has become active meanwhile.
        if let nextCamera = activeCameras.first {
            AppLog.write(
                "Switching from \(previousCamera.name) to \(nextCamera.name)."
            )
            startPreview(for: nextCamera)
            return
        }

        // No other application is using a camera anymore.
        previewController.hidePreview()
        state = .hidden
        AppLog.write("Camera OFF - window hidden.")
    }

    /// Compares two cameras by runtime ID or by persistent UID.
    ///
    /// The UID comparison covers the case where CoreMediaIO assigns a new
    /// object ID, e.g. after a device was reconnected.
    private func sameCamera(_ left: CameraDevice, _ right: CameraDevice) -> Bool {
        left.objectID == right.objectID || left.uniqueID == right.uniqueID
    }
}

/// Simple console output suitable for LaunchAgent logs.
///
/// The LaunchAgent redirects stdout to ~/Library/Logs/CameraHelperWindow.log.
enum AppLog {
    /// Shared timestamp formatter (creating formatters is relatively expensive).
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    /// Writes one timestamped line to stdout.
    ///
    /// - Parameter message: Text to log.
    static func write(_ message: String) {
        print("\(formatter.string(from: Date()))  \(message)")
        // Flush immediately; otherwise output is buffered when redirected to a file.
        fflush(stdout)
    }
}
