import AppKit
import AVFoundation

/// Zentrale Einstellungen. Für Größen- oder Timing-Änderungen müssen nur diese
/// Werte angepasst werden.
private enum Configuration {
    static let previewWidth: CGFloat = 320
    static let topMargin: CGFloat = 0
    static let cornerRadius: CGFloat = 10

    /// Abstand zwischen zwei Prüfungen, ob eine andere App die Kamera noch nutzt.
    static let checkInterval: TimeInterval = 5.0

    /// Dauer, für die die eigene Session gestoppt wird. In dieser Zeit kann
    /// CoreMediaIO zuverlässig erkennen, ob nur der Helfer die Kamera verwendet hat.
    static let probePause: TimeInterval = 0.8

    static let monitorInterval: TimeInterval = 1.0
}

/// Steuert den Lebenszyklus und die Erkennungslogik der Anwendung.
final class ApplicationController: NSObject, NSApplicationDelegate {
    private enum State {
        case hidden
        case starting(CameraDevice)
        case showing(CameraDevice)
        case probing(CameraDevice)
    }

    private let cameraMonitor = CameraDeviceMonitor()
    private lazy var previewController = PreviewWindowController(
        previewWidth: Configuration.previewWidth,
        topMargin: Configuration.topMargin,
        cornerRadius: Configuration.cornerRadius
    )

    private var state: State = .hidden
    private var timer: Timer?
    private var lastProbe = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        requestCameraAccessAndStart()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    // MARK: - Berechtigung und Überwachung

    private func requestCameraAccessAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            beginMonitoring()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.beginMonitoring()
                    } else {
                        AppLog.write("Kein Kamerazugriff. Anwendung wird beendet.")
                        NSApplication.shared.terminate(nil)
                    }
                }
            }

        case .denied, .restricted:
            AppLog.write(
                "Kamerazugriff fehlt. Bitte unter Datenschutz & Sicherheit > Kamera erlauben."
            )
            NSApplication.shared.terminate(nil)

        @unknown default:
            AppLog.write("Unbekannter Status der Kameraberechtigung.")
            NSApplication.shared.terminate(nil)
        }
    }

    private func beginMonitoring() {
        guard timer == nil else { return }

        timer = Timer.scheduledTimer(
            withTimeInterval: Configuration.monitorInterval,
            repeats: true
        ) { [weak self] _ in
            self?.tick()
        }

        AppLog.write("Läuft. Warte auf eine aktive Kamera.")
        tick()
    }

    private func tick() {
        switch state {
        case .hidden:
            // Wenn mehrere Kameras gleichzeitig aktiv sind, gewinnt die erste,
            // die CoreMediaIO meldet.
            if let firstActiveCamera = cameraMonitor.activeCameras().first {
                startPreview(for: firstActiveCamera)
            }

        case .showing(let camera):
            guard Date().timeIntervalSince(lastProbe) >= Configuration.checkInterval else {
                return
            }
            probe(camera)

        case .starting, .probing:
            // Asynchrone Zustände werden nicht parallel erneut gestartet.
            break
        }
    }

    // MARK: - Vorschau-Logik

    private func startPreview(for camera: CameraDevice) {
        state = .starting(camera)

        previewController.startPreview(for: camera) { [weak self] success in
            guard let self else { return }

            if success {
                self.state = .showing(camera)
                self.lastProbe = Date()
                AppLog.write("Kamera AN: \(camera.name) – Fenster eingeblendet.")
            } else {
                self.state = .hidden
                AppLog.write("Kamera konnte nicht geöffnet werden: \(camera.name)")
            }
        }
    }

    private func probe(_ camera: CameraDevice) {
        state = .probing(camera)
        lastProbe = Date()

        previewController.pausePreview { [weak self] in
            guard let self else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + Configuration.probePause) {
                self.finishProbe(previousCamera: camera)
            }
        }
    }

    private func finishProbe(previousCamera: CameraDevice) {
        let activeCameras = cameraMonitor.activeCameras()

        // Die bisherige Kamera wird weiterhin von einer anderen Anwendung genutzt.
        if activeCameras.contains(where: { self.sameCamera($0, previousCamera) }) {
            previewController.resumePreview()
            state = .showing(previousCamera)
            return
        }

        // Die bisherige Kamera ist aus, aber eine andere Kamera wurde inzwischen aktiv.
        if let nextCamera = activeCameras.first {
            AppLog.write(
                "Wechsel von \(previousCamera.name) zu \(nextCamera.name)."
            )
            startPreview(for: nextCamera)
            return
        }

        // Keine andere Anwendung nutzt noch eine Kamera.
        previewController.hidePreview()
        state = .hidden
        AppLog.write("Kamera AUS – Fenster ausgeblendet.")
    }

    private func sameCamera(_ left: CameraDevice, _ right: CameraDevice) -> Bool {
        left.objectID == right.objectID || left.uniqueID == right.uniqueID
    }
}

/// Einfache, für LaunchAgent-Logs geeignete Konsolenausgabe.
enum AppLog {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func write(_ message: String) {
        print("\(formatter.string(from: Date()))  \(message)")
        fflush(stdout)
    }
}
