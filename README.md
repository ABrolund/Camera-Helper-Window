# Camera Helper Window

Ein kleiner macOS-Hintergrundhelfer, der automatisch ein schwebendes, gespiegeltes Kamerafenster einblendet, sobald **irgendeine Kamera** von einer Anwendung verwendet wird.

## Verhalten

- Eine beliebige Kamera wird aktiv → die Vorschau erscheint.
- Die Vorschau steht immer im Vordergrund.
- Das Fenster sitzt oben mittig auf dem breitesten angeschlossenen Bildschirm.
- Das Bild ist gespiegelt, im 16:9-Format und hat abgerundete Ecken.
- Das Fenster kann mit der Maus verschoben werden.
- Wird die Kamera nicht mehr verwendet, verschwindet das Fenster nach ungefähr fünf bis sechs Sekunden.
- Sind mehrere Kameras gleichzeitig aktiv, gewinnt die zuerst von macOS gemeldete Kamera.
- Wird die erste Kamera ausgeschaltet, während eine andere aktiv ist, wechselt die Vorschau automatisch.
- Es werden keine Administratorrechte benötigt.

Getestete Kameraklassen des ursprünglichen Prototyps:

- externe USB-Kamera
- integrierte MacBook-Kamera
- iPhone Continuity Camera
- Desk View Camera

> **Hinweis:** Der ursprüngliche Swift-Prototyp wurde auf dem Ziel-Mac erfolgreich mit einer USB-Kamera und Microsoft Teams getestet. Diese verallgemeinerte, als App gebaute Version konnte in der Linux-Erstellungsumgebung nicht auf echter macOS-Hardware kompiliert oder ausgeführt werden. Der erste Build und Test müssen deshalb auf dem Mac erfolgen.

## Voraussetzungen

- macOS 14 oder neuer
- Swift 5.10 oder neuer; getestet wurde die Umgebung zuvor mit Swift 6.4
- Kamerazugriff für **Camera Helper Window**
- Keine zusätzlichen Pakete und keine Administratorrechte

Swift-Version prüfen:

```bash
swift --version
```

## Installation

Repository klonen und in das Verzeichnis wechseln:

```bash
git clone https://github.com/ABrolund/Camera-Helper-Window.git
cd Camera-Helper-Window
```

Installer ausführbar machen und starten:

```bash
chmod +x scripts/*.sh
./scripts/install.sh
```

Der Installer erledigt Folgendes:

1. Er baut eine Release-Version mit Swift Package Manager.
2. Er erstellt `Camera Helper Window.app` mit einer lokalen Ad-hoc-Signatur.
3. Er kopiert die App nach `~/Applications/`.
4. Er installiert einen LaunchAgent unter `~/Library/LaunchAgents/`.
5. Er startet den Hintergrundhelfer sofort und künftig bei jeder Anmeldung.

Beim ersten Start fragt macOS nach Kamerazugriff. Bitte **erlauben**. Falls keine Abfrage erscheint:

1. **Systemeinstellungen** öffnen.
2. **Datenschutz & Sicherheit → Kamera** öffnen.
3. **Camera Helper Window** aktivieren.

Danach den Helfer neu starten:

```bash
launchctl kickstart -k "gui/$(id -u)/com.andreasbrolund.CameraHelperWindow"
```

## Manueller Build ohne Installation

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open "dist/Camera Helper Window.app"
```

Der Build liegt anschließend hier:

```text
dist/Camera Helper Window.app
```

## Deinstallation

```bash
./scripts/uninstall.sh
```

Die Logdateien bleiben absichtlich erhalten und können bei Bedarf manuell gelöscht werden:

```bash
rm -f ~/Library/Logs/CameraHelperWindow.log
rm -f ~/Library/Logs/CameraHelperWindow.error.log
```

## Konfiguration

Die zentralen Einstellungen stehen in:

```text
Sources/CameraHelperWindow/ApplicationController.swift
```

Wichtige Werte:

| Einstellung | Standard | Bedeutung |
|---|---:|---|
| `previewWidth` | `320` | Breite des Vorschaufensters in Punkten |
| `topMargin` | `0` | Abstand zum oberen Rand des sichtbaren Bildschirmbereichs |
| `cornerRadius` | `10` | Rundung der Fensterecken |
| `checkInterval` | `5.0` | Sekunden zwischen den Aktivitätsprüfungen |
| `probePause` | `0.8` | Dauer der kurzen internen Aufnahmepause |
| `monitorInterval` | `1.0` | Prüfintervall, solange kein Fenster sichtbar ist |

Nach einer Änderung erneut installieren:

```bash
./scripts/install.sh
```

## Warum die Vorschau regelmäßig kurz pausiert

Die Vorschau verwendet die Kamera selbst. Dadurch meldet macOS die Kamera weiterhin als aktiv, selbst wenn Teams, FaceTime, Zoom oder eine andere Anwendung sie bereits ausgeschaltet hat.

Deshalb stoppt der Helfer seine eigene Aufnahme alle fünf Sekunden für 0,8 Sekunden und prüft dann über CoreMediaIO, ob noch eine andere Anwendung die Kamera verwendet. Das letzte Bild bleibt währenddessen sichtbar, sodass das Fenster nicht flackern sollte.

## Logs und Fehlersuche

Standard-Log:

```bash
tail -f ~/Library/Logs/CameraHelperWindow.log
```

Fehler-Log:

```bash
tail -f ~/Library/Logs/CameraHelperWindow.error.log
```

LaunchAgent-Status:

```bash
launchctl print "gui/$(id -u)/com.andreasbrolund.CameraHelperWindow"
```

### Fenster erscheint nicht

- Prüfen, ob die App Kamerazugriff hat.
- Prüfen, ob die Kamera in der verwendeten Anwendung wirklich aktiv ist.
- Die beiden Logdateien kontrollieren.
- Den Helfer mit dem oben gezeigten `launchctl kickstart`-Befehl neu starten.

### Fenster verschwindet nicht

Falls CoreMediaIO auf einem bestimmten Mac langsamer aktualisiert wird, `probePause` beispielsweise von `0.8` auf `1.2` erhöhen und `./scripts/install.sh` erneut ausführen.

### Build schlägt fehl

Die vollständige Terminal-Ausgabe sichern. Besonders wichtig sind:

```bash
swift --version
sw_vers
```

## Projektstruktur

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

## Datenschutz

- Es werden keine Bilder gespeichert.
- Es werden keine Kamerabilder oder Nutzungsdaten übertragen.
- Die Bildverarbeitung findet ausschließlich lokal im Arbeitsspeicher statt.
- Die Logs enthalten nur Zeitpunkte, Kameranamen und Zustandswechsel.

## Lizenz

MIT License – siehe [LICENSE](LICENSE).
