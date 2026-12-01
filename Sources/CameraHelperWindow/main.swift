import AppKit

// Die Anwendung hat absichtlich kein Dock-Symbol und kein normales Hauptfenster.
// Sie läuft als kleiner Hintergrundhelfer und zeigt nur bei Bedarf die Vorschau.
let application = NSApplication.shared
let controller = ApplicationController()

application.setActivationPolicy(.accessory)
application.delegate = controller
application.run()
