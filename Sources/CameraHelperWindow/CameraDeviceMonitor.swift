import CoreMediaIO
import Foundation

/// Repräsentiert eine von CoreMediaIO gemeldete Kamera.
struct CameraDevice: Hashable {
    let objectID: CMIOObjectID
    let name: String
    let uniqueID: String
}

/// Liest den Aktivitätsstatus aller Kameras direkt aus CoreMediaIO.
/// Dafür sind keine Administratorrechte und keine Auswertung von System-Logs nötig.
final class CameraDeviceMonitor {
    /// Liefert alle derzeit von CoreMediaIO bekannten Kameras.
    func cameras() -> [CameraDevice] {
        deviceIDs().map { objectID in
            let cameraName = stringProperty(
                objectID: objectID,
                selector: Int(kCMIOObjectPropertyName)
            ) ?? "Unbekannte Kamera"

            // Die UID stimmt normalerweise mit AVCaptureDevice.uniqueID überein.
            // Falls eine Kamera keine UID liefert, ermöglicht der Fallback weiterhin
            // die Erkennung über ihren Namen.
            let cameraUID = stringProperty(
                objectID: objectID,
                selector: Int(kCMIODevicePropertyDeviceUID)
            ) ?? "cmio-\(objectID)"

            return CameraDevice(
                objectID: objectID,
                name: cameraName,
                uniqueID: cameraUID
            )
        }
    }

    /// Liefert alle Kameras, die gerade von mindestens einem Prozess verwendet werden.
    /// Die Reihenfolge von CoreMediaIO bleibt erhalten. Dadurch gewinnt bei mehreren
    /// gleichzeitig aktiven Kameras die zuerst erkannte Kamera.
    func activeCameras() -> [CameraDevice] {
        cameras().filter { isRunning(objectID: $0.objectID) }
    }

    // MARK: - CoreMediaIO-Zugriff

    private func propertyAddress(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private func deviceIDs() -> [CMIOObjectID] {
        var address = propertyAddress(Int(kCMIOHardwarePropertyDevices))
        var dataSize: UInt32 = 0

        let sizeStatus = CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        )

        guard sizeStatus == 0, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var objectIDs = [CMIOObjectID](repeating: 0, count: count)
        var usedSize: UInt32 = 0

        let dataStatus = CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &address,
            0,
            nil,
            dataSize,
            &usedSize,
            &objectIDs
        )

        guard dataStatus == 0 else {
            return []
        }

        return objectIDs
    }

    private func isRunning(objectID: CMIOObjectID) -> Bool {
        var address = propertyAddress(Int(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var value: UInt32 = 0
        var usedSize: UInt32 = 0

        let status = CMIOObjectGetPropertyData(
            objectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &usedSize,
            &value
        )

        return status == 0 && value != 0
    }

    private func stringProperty(
        objectID: CMIOObjectID,
        selector: Int
    ) -> String? {
        var address = propertyAddress(selector)
        var value: Unmanaged<CFString>?
        var usedSize: UInt32 = 0

        let status = CMIOObjectGetPropertyData(
            objectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Unmanaged<CFString>?>.size),
            &usedSize,
            &value
        )

        guard status == 0, let value else {
            return nil
        }

        // CoreMediaIO übergibt hier ein vom Aufrufer zu verwaltendes CF-Objekt.
        return value.takeRetainedValue() as String
    }
}
