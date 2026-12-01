// PreviewWindowController.swift
// Camera Helper Window
//
// Owns the AVFoundation capture session and the floating preview window.
//
// Design decisions:
// - Frames are rendered into a plain CALayer instead of an
//   AVCaptureVideoPreviewLayer. This allows mirroring via Core Image and,
//   more importantly, keeps the last frame visible while the session is
//   paused for a probe (no black flash, no flicker).
// - All session work runs on a dedicated serial queue, because
//   `startRunning()` / `stopRunning()` are blocking calls.

import AppKit
import AVFoundation
import CoreImage

/// Manages the camera session and the floating preview window.
final class PreviewWindowController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {

    /// Capture session that streams frames from the selected camera.
    private let session = AVCaptureSession()

    /// Serial queue for blocking session operations (start, stop, reconfigure).
    private let sessionQueue = DispatchQueue(label: "camera-helper.session")

    /// Queue on which video frames are delivered by AVFoundation.
    private let videoQueue = DispatchQueue(label: "camera-helper.video")

    /// Core Image context used to convert frames into CGImages. Reused for performance.
    private let imageContext = CIContext()

    /// Layer that displays the most recent frame.
    private let imageLayer = CALayer()

    /// Output delivering raw sample buffers to this delegate.
    private let videoOutput = AVCaptureVideoDataOutput()

    /// Window geometry and appearance, injected by the ApplicationController.
    private let previewWidth: CGFloat
    private let topMargin: CGFloat
    private let cornerRadius: CGFloat

    /// Borderless floating window that hosts the preview.
    private let window: NSWindow

    /// Creates the controller and prepares the (still hidden) window.
    ///
    /// - Parameters:
    ///   - previewWidth: Width in points; height is derived from 16:9.
    ///   - topMargin: Distance from the top of the visible screen area.
    ///   - cornerRadius: Radius of the rounded corners.
    init(previewWidth: CGFloat, topMargin: CGFloat, cornerRadius: CGFloat) {
        self.previewWidth = previewWidth
        self.topMargin = topMargin
        self.cornerRadius = cornerRadius

        // 16:9 aspect ratio matches the format of most webcams.
        let previewHeight = previewWidth * 9.0 / 16.0
        // The final position is set later, once the target screen is known.
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: previewWidth, height: previewHeight),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        super.init()
        configureWindow()
        configureVideoOutput()
    }

    /// Opens the given camera and shows the preview window.
    ///
    /// - Parameters:
    ///   - camera: The camera to show.
    ///   - completion: Called on the main thread with `true` on success.
    func startPreview(
        for camera: CameraDevice,
        completion: @escaping (Bool) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            // Translate the CoreMediaIO camera into an AVFoundation device.
            guard let captureDevice = self.captureDevice(matching: camera) else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: captureDevice)

                // Reconfigure atomically: remove the old camera, add the new one.
                self.session.beginConfiguration()
                self.session.inputs.forEach { self.session.removeInput($0) }
                self.session.outputs.forEach { self.session.removeOutput($0) }

                // A medium preset is plenty for a 320 pt preview and saves CPU.
                if self.session.canSetSessionPreset(.medium) {
                    self.session.sessionPreset = .medium
                }

                // Abort cleanly if the device cannot be attached.
                guard self.session.canAddInput(input),
                      self.session.canAddOutput(self.videoOutput) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async { completion(false) }
                    return
                }

                self.session.addInput(input)
                self.session.addOutput(self.videoOutput)
                self.session.commitConfiguration()
                // Blocking call; fine here because we are on the session queue.
                self.session.startRunning()

                // Window operations must happen on the main thread.
                DispatchQueue.main.async {
                    self.positionWindowOnWidestScreen()
                    self.window.orderFrontRegardless()
                    completion(true)
                }
            } catch {
                // Device busy, disconnected, or access denied.
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    /// Stops only the helper's own capture. The last frame stays visible in the
    /// layer so that the periodic check does not show up as flickering.
    ///
    /// - Parameter completion: Called on the main thread once capture is stopped.
    func pausePreview(completion: @escaping () -> Void) {
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
            DispatchQueue.main.async(execute: completion)
        }
    }

    /// Resumes the preview after a successful activity check.
    func resumePreview() {
        sessionQueue.async { [weak self] in
            // Avoid a redundant start if the session is already running.
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    /// Hides the window. When called, the session has normally already been
    /// stopped by the check.
    func hidePreview() {
        window.orderOut(nil)
        // Clear the frozen frame so an old image never shows on the next start.
        imageLayer.contents = nil
    }

    // MARK: - Window

    /// Configures the window as a borderless, always-on-top overlay.
    private func configureWindow() {
        // `.statusBar` keeps the window above normal app windows, including Teams.
        window.level = .statusBar
        // Visible on all Spaces and next to full-screen apps; not moved by Mission Control.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Allows dragging the borderless window by clicking anywhere on it.
        window.isMovableByWindowBackground = true
        // Transparent background is required for rounded corners.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true

        // Layer-backed container view with rounded corners.
        let contentView = NSView(frame: NSRect(
            origin: .zero,
            size: window.frame.size
        ))
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = cornerRadius
        contentView.layer?.masksToBounds = true
        contentView.layer?.backgroundColor = NSColor.black.cgColor

        // Fill the view and crop instead of letterboxing.
        imageLayer.frame = contentView.bounds
        imageLayer.contentsGravity = .resizeAspectFill
        contentView.layer?.addSublayer(imageLayer)

        window.contentView = contentView
    }

    /// Places the window at the top center of the widest screen.
    private func positionWindowOnWidestScreen() {
        // On multi-display setups the window is placed on the widest screen,
        // e.g. a 49-inch ultrawide monitor.
        let screen = NSScreen.screens.max { $0.frame.width < $1.frame.width }
            ?? NSScreen.main

        // `visibleFrame` excludes the menu bar and Dock.
        guard let visibleFrame = screen?.visibleFrame else { return }

        // macOS uses a bottom-left origin, so "top" means maxY minus height.
        let previewHeight = previewWidth * 9.0 / 16.0
        let frame = NSRect(
            x: visibleFrame.midX - previewWidth / 2.0,
            y: visibleFrame.maxY - previewHeight - topMargin,
            width: previewWidth,
            height: previewHeight
        )

        window.setFrame(frame, display: true)
        // Keep the image layer in sync with the new window size.
        imageLayer.frame = NSRect(origin: .zero, size: frame.size)
    }

    // MARK: - Camera selection

    /// Prepares the video output once; it is re-attached for every camera.
    private func configureVideoOutput() {
        // Drop frames that arrive while the previous one is still being drawn.
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
    }

    /// Finds the AVFoundation device that corresponds to a CoreMediaIO camera.
    ///
    /// - Parameter camera: Camera reported by CameraDeviceMonitor.
    /// - Returns: The matching capture device, or `nil` if none is found.
    private func captureDevice(matching camera: CameraDevice) -> AVCaptureDevice? {
        // The CoreMediaIO UID is the most stable mapping between the activity
        // state and the AVFoundation device.
        if let exactMatch = AVCaptureDevice(uniqueID: camera.uniqueID) {
            return exactMatch
        }

        // Fallback for devices that do not publish a matching UID.
        // Covers built-in, USB, iPhone Continuity and Desk View cameras.
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInWideAngleCamera,
                .external,
                .continuityCamera,
                .deskViewCamera
            ],
            mediaType: .video,
            position: .unspecified
        )

        // Prefer an exact name match, then a partial one.
        return discoverySession.devices.first { $0.localizedName == camera.name }
            ?? discoverySession.devices.first { $0.localizedName.contains(camera.name) }
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    /// Receives every captured frame on `videoQueue` and displays it.
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Extract the raw pixel data of the frame.
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        // The preview is displayed like a mirror.
        let image = CIImage(cvPixelBuffer: pixelBuffer).oriented(.upMirrored)
        // Render to a CGImage that CALayer can display directly.
        guard let cgImage = imageContext.createCGImage(image, from: image.extent) else {
            return
        }

        // Layer updates must happen on the main thread.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Disable implicit animations to avoid cross-fades between frames.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.imageLayer.contents = cgImage
            CATransaction.commit()
        }
    }
}
