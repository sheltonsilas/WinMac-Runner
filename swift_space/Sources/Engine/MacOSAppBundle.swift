import Foundation
import os.log
import UIKit

struct AppBundleInfo {
    var name: String
    var bundleIdentifier: String?
    var version: String?
    var executableName: String?
    var iconFileName: String?
    var minimumSystemVersion: String?
    var architecture: String
    var iconData: Data?
}

final class MacOSAppBundle {
    private let logger = Logger(subsystem: "WinMacrunner", category: "AppBundle")

    func parse(appBundleURL: URL) -> AppBundleInfo? {
        let contentsURL = appBundleURL.appendingPathComponent("Contents")
        let plistURL: URL
        if FileManager.default.fileExists(atPath: contentsURL.appendingPathComponent("Info.plist").path) {
            plistURL = contentsURL.appendingPathComponent("Info.plist")
        } else if FileManager.default.fileExists(atPath: appBundleURL.appendingPathComponent("Info.plist").path) {
            plistURL = appBundleURL.appendingPathComponent("Info.plist")
        } else {
            logger.error("No Info.plist found in bundle")
            return nil
        }

        guard let plistData = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any]
        else {
            logger.error("Failed to parse Info.plist")
            return nil
        }

        let name = (plist["CFBundleName"] as? String)
            ?? (plist["CFBundleDisplayName"] as? String)
            ?? appBundleURL.deletingPathExtension().lastPathComponent
        let bundleId = plist["CFBundleIdentifier"] as? String
        let version = plist["CFBundleShortVersionString"] as? String
        let executableName = plist["CFBundleExecutable"] as? String
        let iconFile = plist["CFBundleIconFile"] as? String
        let minVersion = plist["LSMinimumSystemVersion"] as? String

        // Determine architecture from the executable
        var arch = "unknown"
        if let execName = executableName {
            let macOSExecURL = contentsURL.appendingPathComponent("MacOS/\(execName)")
            let flatExecURL = appBundleURL.appendingPathComponent(execName)
            let execURL = FileManager.default.fileExists(atPath: macOSExecURL.path) ? macOSExecURL : flatExecURL
            if let execData = try? Data(contentsOf: execURL, options: .mappedIfSafe) {
                arch = detectArchitecture(data: execData)
            }
        }

        // Extract icon
        var iconData: Data? = nil
        if let iconFile = iconFile {
            let resourcesURL = contentsURL.appendingPathComponent("Resources")
            var iconURL = resourcesURL.appendingPathComponent(iconFile)
            if !FileManager.default.fileExists(atPath: iconURL.path) {
                iconURL = resourcesURL.appendingPathComponent("\(iconFile).icns")
            }
            if let icnsData = try? Data(contentsOf: iconURL) {
                iconData = extractPNGFromICNS(icnsData)
            }
        }

        logger.info("Parsed bundle: \(name), id=\(bundleId ?? "nil"), arch=\(arch)")

        return AppBundleInfo(
            name: name,
            bundleIdentifier: bundleId,
            version: version,
            executableName: executableName,
            iconFileName: iconFile,
            minimumSystemVersion: minVersion,
            architecture: arch,
            iconData: iconData
        )
    }

    private func detectArchitecture(data: Data) -> String {
        guard data.count >= 4 else { return "unknown" }
        let magic: UInt32 = data.readLE(at: 0)
        switch magic {
        case 0xFEEDFACF, 0xCFFAEDFE: // Mach-O 64
            let cputype: Int32 = Int32(bitPattern: data.readLE(at: 4) as UInt32)
            if cputype == 0x0100000C { return "arm64" }
            if cputype == 0x01000007 { return "x86_64" }
            return "mach-o-64"
        case 0xCAFEBABE, 0xBEBAFECA: // Fat/Universal
            return "universal"
        case 0xFEEDFACE, 0xCEFAEDFE: // Mach-O 32
            return "i386"
        default:
            return "unknown"
        }
    }

    private func extractPNGFromICNS(_ data: Data) -> Data? {
        // ICNS file format: 4-byte magic 'icns', 4-byte total size, then type+size+data entries
        guard data.count >= 8 else { return nil }
        let magic: UInt32 = data.withUnsafeBytes { $0.load(as: UInt32.self) }.bigEndian
        guard magic == 0x69636E73 else { return nil } // 'icns'

        var offset = 8
        var bestPNG: Data? = nil
        var bestSize = 0

        // Icon types that contain PNG data
        let pngTypes: Set<UInt32> = [
            0x69633130, // ic10 - 1024x1024
            0x69633039, // ic09 - 512x512
            0x69633038, // ic08 - 256x256
            0x69633037, // ic07 - 128x128
            0x69633134, // ic14 - 512x512@2x
            0x69633133, // ic13 - 256x256@2x
            0x69633132, // ic12 - 64x64@2x
            0x69633131, // ic11 - 32x32@2x
        ]

        while offset + 8 <= data.count {
            let entryType = data.subdata(in: offset..<(offset + 4)).withUnsafeBytes {
                $0.load(as: UInt32.self)
            }.bigEndian
            let entrySize = Int(data.subdata(in: (offset + 4)..<(offset + 8)).withUnsafeBytes {
                $0.load(as: UInt32.self)
            }.bigEndian)

            guard entrySize > 8 && offset + entrySize <= data.count else { break }

            let entryData = data.subdata(in: (offset + 8)..<(offset + entrySize))

            if pngTypes.contains(entryType) && entryData.count > bestSize {
                // Check if it's actually PNG (starts with \x89PNG)
                if entryData.count >= 4 && entryData[0] == 0x89 && entryData[1] == 0x50 {
                    bestPNG = entryData
                    bestSize = entryData.count
                }
            }
            offset += entrySize
        }

        return bestPNG
    }

    func createSandboxContainer(for appID: UUID) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let container = base.appendingPathComponent("Containers/\(appID.uuidString)")
        let dirs = [
            container.appendingPathComponent("Home"),
            container.appendingPathComponent("Library/Preferences"),
            container.appendingPathComponent("tmp")
        ]
        for dir in dirs {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return container
    }
}
