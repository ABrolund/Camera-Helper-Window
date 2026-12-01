import AppKit
import AVFoundation
import CoreImage

/// Verwaltet die Kamera-Session und das schwebende Vorschaufenster.
final class PreviewWindowController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera-helper.session")
    private let videoQueue = DispatchQueue(label: "camera-helper.video")
    private let imageContext = CIContext()
    private let imageLayer = CALayer()
    private let videoOutput = AVCaptureVideoDataOutput()

    private let previewWidth: CGFloat
    private let topMargin: CGFloat
    private let cornerRadius: CGFloat
    private let window: NSWindow

    init(previewWidth: CGFloat, topMargin: CGFloat, cornerRadius: CGFloat) {
        self.previewWidth = previewWidth
        self.topMargin = topMargin
        self.cornerRadius = cornerRadius

        let previewHeight = previewWidth * 9.0 / 16.0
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

    /// Öffnet die angegebene Kamera und zeigt das Vorschaufenster.
    func startPreview(
        for camera: CameraDevice,
        completion: @escaping (Bool) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard let captureDevice = self.captureDevice(matching: camera) else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: captureDevice)

                self.session.beginConfiguration()
                self.session.inputs.forEach { self.session.removeInput($0) }
                self.session.outputs.forEach { self.session.removeOutput($0) }

                if self.session.canSetSessionPreset(.medium) {
                    self.session.sessionPreset = .medium
                }

                guard self.session.canAddInput(input),
                      self.session.canAddOutput(self.videoOutput) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async { completion(false) }
                    return
                }

                self.session.addInput(input)
                self.session.addOutput(self.videoOutput)
                self.session.commitConfiguration()
                self.session.startRunning()

                DispatchQueue.main.async {
                    self.positionWindowOnWidestScreen()
                    self.window.orderFrontRegardless()
                    completion(true)
                }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    /// Stoppt nur die eigene Aufnahme. Das letzte Bild bleibt im Layer sichtbar,
    /// damit die periodische Prüfung nicht als Flackern auffällt.
    func pausePreview(completion: @escaping () -> Void) {
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
            DispatchQueue.main.async(execute: completion)
        }
    }

    /// Setzt die Vorschau nach einer erfolgreichen Aktivitätsprüfung fort.
    func resumePreview() {
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    /// Blendet das Fenster aus. Die Session ist beim Aufruf normalerweise bereits
    /// durch die Prüfung gestoppt.
    func hidePreview() {
        window.orderOut(nil)
        imageLayer.contents = nil
    }

    // MARK: - Fenster

    private func configureWindow() {
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true

        let contentView = NSView(frame: NSRect(
            origin: .zero,
            size: window.frame.size
        ))
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = cornerRadius
        contentView.layer?.masksToBounds = true
        contentView.layer?.backgroundColor = NSColor.black.cgColor

        imageLayer.frame = contentView.bounds
        imageLayer.contentsGravity = .resizeAspectFill
        contentView.layer?.addSublayer(imageLayer)
        window.contentView = contentView
    }

    private func positionWindowOnWidestScreen() {
        // Auf Setups mit mehreren Displays wird das Fenster auf dem breitesten
        // Bildschirm platziert – bei Andreas also auf dem 49-Zoll-UltraWide.
        let screen = NSScreen.screens.max { $0.frame.width < $1.frame.width }
            ?? NSScreen.main

        guard let visibleFrame = screen?.visibleFrame else { return }

        let previewHeight = previewWidth * 9.0 / 16.0
        let frame = NSRect(
            x: visibleFrame.midX - previewWidth / 2.0,
            y: visibleFrame.maxY - previewHeight - topMargin,
            width: previewWidth,
            height: previewHeight
        )

        window.setFrame(frame, display: true)
        imageLayer.frame = NSRect(origin: .zero, size: frame.size)
    }

    // MARK: - Kameraauswahl

    private func configureVideoOutput() {
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
    }

    private func captureDevice(matching camera: CameraDevice) -> AVCaptureDevice? {
        // Die CoreMediaIO-UID ist die stabilste Zuordnung zwischen Aktivitätsstatus
        // und AVFoundation-Gerät.
        if let exactMatch = AVCaptureDevice(uniqueID: camera.uniqueID) {
            return exactMatch
        }

        // Fallback für Geräte, die keine passende UID veröffentlichen.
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

        return discoverySession.devices.first { $0.localizedName == camera.name }
            ?? discoverySession.devices.first { $0.localizedName.contains(camera.name) }
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        // Die Vorschau wird wie ein Spiegel dargestellt.
        let image = CIImage(cvPixelBuffer: pixelBuffer).oriented(.upMirrored)
        guard let cgImage = imageContext.createCGImage(image, from: image.extent) else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.imageLayer.contents = cgImage
            CATransaction.commit()
        }
    }
}
