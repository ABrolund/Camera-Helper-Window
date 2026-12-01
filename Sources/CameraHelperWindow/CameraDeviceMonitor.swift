// CameraDeviceMonitor.swift
// Camera Helper Window
//
// Low-level camera discovery and activity detection based on CoreMediaIO.
//
// Why CoreMediaIO?
// - It exposes the property `kCMIODevicePropertyDeviceIsRunningSomewhere`,
//   which tells whether ANY process on the system is currently using a camera.
// - Reading it requires neither administrator rights nor access to the
//   unified system log, which are both unavailable on managed company Macs.

import CoreMediaIO
import Foundation

/// Represents a camera reported by CoreMediaIO.
///
/// - `objectID`: Runtime ID assigned by CoreMediaIO (not stable across reboots).
/// - `name`: Human-readable device name, e.g. "MacBook Pro Camera".
/// - `uniqueID`: Persistent device UID, used to find the matching AVCaptureDevice.
struct CameraDevice: Hashable {
    let objectID: CMIOObjectID
    let name: String
    let uniqueID: String
}

/// Reads the activity state of all cameras directly from CoreMediaIO.
/// No administrator rights and no system log evaluation are required.
///
/// The class is stateless: every call queries CoreMediaIO again, so newly
/// connected cameras (e.g. a USB webcam or an iPhone) are picked up automatically.
final class CameraDeviceMonitor {

    /// Returns all cameras currently known to CoreMediaIO.
    ///
    /// - Returns: One `CameraDevice` per video device, in CoreMediaIO order.
    func cameras() -> [CameraDevice] {
        // Map every raw object ID to a descriptive CameraDevice value.
        deviceIDs().map { objectID in
            // Read the display name; fall back to a generic label if missing.
            let cameraName = stringProperty(
                objectID: objectID,
                selector: Int(kCMIOObjectPropertyName)
            ) ?? "Unknown camera"

            // The UID normally matches AVCaptureDevice.uniqueID.
            // If a camera does not provide a UID, the fallback still allows
            // it to be identified by its name.
            let cameraUID = stringProperty(
                objectID: objectID,
                selector: Int(kCMIODevicePropertyDeviceUID)
            ) ?? "cmio-\(objectID)"

            // Bundle all information into one value type.
            return CameraDevice(
                objectID: objectID,
                name: cameraName,
                uniqueID: cameraUID
            )
        }
    }

    /// Returns all cameras that are currently used by at least one process.
    /// The CoreMediaIO order is preserved, so if several cameras are active
    /// at the same time, the first detected camera wins.
    ///
    /// Note: The helper's own preview session also counts as "running".
    /// The ApplicationController handles this by pausing its own session
    /// before calling this method during a probe.
    func activeCameras() -> [CameraDevice] {
        cameras().filter { isRunning(objectID: $0.objectID) }
    }

    // MARK: - CoreMediaIO access

    /// Builds a property address for a global, main-element property.
    ///
    /// All properties used by this helper live in the global scope and on
    /// the main element, so only the selector differs between calls.
    private func propertyAddress(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    /// Queries the CoreMediaIO system object for the IDs of all video devices.
    ///
    /// This is a classic two-step C API pattern:
    /// 1. Ask for the size of the data.
    /// 2. Allocate a buffer of that size and read the data into it.
    ///
    /// - Returns: The device IDs, or an empty array if the query fails.
    private func deviceIDs() -> [CMIOObjectID] {
        // Address of the "list of devices" property on the system object.
        var address = propertyAddress(Int(kCMIOHardwarePropertyDevices))
        var dataSize: UInt32 = 0

        // Step 1: determine how many bytes the device list occupies.
        let sizeStatus = CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        )

        // A non-zero status or an empty list means: no cameras available.
        guard sizeStatus == 0, dataSize > 0 else {
            return []
        }

        // Convert the byte count into a number of object IDs and allocate.
        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var objectIDs = [CMIOObjectID](repeating: 0, count: count)
        var usedSize: UInt32 = 0

        // Step 2: read the actual device IDs into the prepared array.
        let dataStatus = CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &address,
            0,
            nil,
            dataSize,
            &usedSize,
            &objectIDs
        )

        // Treat any read error as "no devices" to keep callers simple.
        guard dataStatus == 0 else {
            return []
        }

        return objectIDs
    }

    /// Checks whether a camera is currently used by any process.
    ///
    /// - Parameter objectID: CoreMediaIO ID of the camera.
    /// - Returns: `true` if at least one process is streaming from the camera.
    private func isRunning(objectID: CMIOObjectID) -> Bool {
        // This property is a UInt32 flag: 0 = idle, non-zero = in use.
        var address = propertyAddress(Int(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var value: UInt32 = 0
        var usedSize: UInt32 = 0

        // Read the flag for the given device.
        let status = CMIOObjectGetPropertyData(
            objectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &usedSize,
            &value
        )

        // Only report "running" if the read succeeded AND the flag is set.
        return status == 0 && value != 0
    }

    /// Reads a string-valued property (e.g. name or UID) of a CoreMediaIO object.
    ///
    /// - Parameters:
    ///   - objectID: CoreMediaIO ID of the device.
    ///   - selector: Property selector, e.g. `kCMIOObjectPropertyName`.
    /// - Returns: The string value, or `nil` if the property is unavailable.
    private func stringProperty(
        objectID: CMIOObjectID,
        selector: Int
    ) -> String? {
        var address = propertyAddress(selector)
        var value: Unmanaged<CFString>?
        var usedSize: UInt32 = 0

        // CoreMediaIO writes a CFString reference into `value`.
        let status = CMIOObjectGetPropertyData(
            objectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Unmanaged<CFString>?>.size),
            &usedSize,
            &value
        )

        // Missing property or read error: let the caller apply a fallback.
        guard status == 0, let value else {
            return nil
        }

        // CoreMediaIO hands over a CF object that the caller must manage.
        return value.takeRetainedValue() as String
    }
}
