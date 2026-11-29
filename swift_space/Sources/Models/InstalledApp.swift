import Foundation
import SwiftUI
import SwiftData

@Model
final class InstalledApp {
    @Attribute(.unique) var id: UUID
    var name: String
    var bundleIdentifier: String?
    var version: String?
    var platformRaw: String
    var architecture: String
    var binaryFormat: String
    var relativePath: String
    @Attribute(.externalStorage) var iconData: Data?
    var compatibilityRatingRaw: String
    var dependencyCount: Int
    var unresolvedDependencyCount: Int
    var entryPoint: String
    var fileSize: Int64
    var compatibilityFlagsRaw: String
    var dateAdded: Date
    var lastLaunched: Date?
    @Relationship(deleteRule: .cascade, inverse: \AppInstance.app) var instances: [AppInstance]

    var platform: AppPlatform {
        get { AppPlatform(rawValue: platformRaw) ?? .macOS }
        set { platformRaw = newValue.rawValue }
    }
    var compatibilityRating: CompatibilityRating {
        get { CompatibilityRating(rawValue: compatibilityRatingRaw) ?? .broken }
        set { compatibilityRatingRaw = newValue.rawValue }
    }
    var compatibilityFlags: [CompatibilityFlag] {
        get {
            guard !compatibilityFlagsRaw.isEmpty else { return [] }
            return compatibilityFlagsRaw.split(separator: ",").compactMap { CompatibilityFlag(rawValue: String($0)) }
        }
        set { compatibilityFlagsRaw = newValue.map(\.rawValue).joined(separator: ",") }
    }
    var fileSizeFormatted: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
    var iconImage: Image {
        if let data = iconData,
           let uiImage = UIImage(data: data) {
            return Image(uiImage: uiImage)
        }
        return Image(systemName: platform.icon)
    }
    var libraryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Library/\(id.uuidString)")
    }
    var executableURL: URL {
        libraryURL.appendingPathComponent(relativePath)
    }

    init(name: String, platform: AppPlatform, architecture: String, binaryFormat: String, relativePath: String, entryPoint: String, fileSize: Int64, dependencyCount: Int, unresolvedDependencyCount: Int, compatibilityRating: CompatibilityRating) {
        self.id = UUID()
        self.name = name
        self.platformRaw = platform.rawValue
        self.architecture = architecture
        self.binaryFormat = binaryFormat
        self.relativePath = relativePath
        self.entryPoint = entryPoint
        self.fileSize = fileSize
        self.dependencyCount = dependencyCount
        self.unresolvedDependencyCount = unresolvedDependencyCount
        self.compatibilityRatingRaw = compatibilityRating.rawValue
        self.compatibilityFlagsRaw = ""
        self.dateAdded = Date()
        self.lastLaunched = nil
        self.iconData = nil
        self.bundleIdentifier = nil
        self.version = nil
        self.instances = []
    }
}
