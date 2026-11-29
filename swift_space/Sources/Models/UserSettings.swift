import Foundation
import SwiftData

@Model
final class UserSettings {
    var id: UUID
    var jitModeRaw: String
    var interpreterEnabled: Bool
    var interpreterBlockCacheMB: Int
    var traceLogging: Bool
    var perInstanceMemoryMB: Int
    var maxConcurrentInstances: Int
    var defaultCompatibilityFlagsRaw: String
    var windowsVersionReported: String
    var directXEnabled: Bool

    var jitMode: JITMode {
        get { JITMode(rawValue: jitModeRaw) ?? .auto }
        set { jitModeRaw = newValue.rawValue }
    }
    var defaultCompatibilityFlags: [CompatibilityFlag] {
        get {
            guard !defaultCompatibilityFlagsRaw.isEmpty else { return [] }
            return defaultCompatibilityFlagsRaw.split(separator: ",").compactMap { CompatibilityFlag(rawValue: String($0)) }
        }
        set { defaultCompatibilityFlagsRaw = newValue.map(\.rawValue).joined(separator: ",") }
    }

    init() {
        self.id = UUID()
        self.jitModeRaw = JITMode.auto.rawValue
        self.interpreterEnabled = true
        self.interpreterBlockCacheMB = 64
        self.traceLogging = false
        self.perInstanceMemoryMB = 1024
        self.maxConcurrentInstances = 2
        self.defaultCompatibilityFlagsRaw = ""
        self.windowsVersionReported = "Windows 10"
        self.directXEnabled = true
    }

    static func fetchOrCreate(context: ModelContext) -> UserSettings {
        let descriptor = FetchDescriptor<UserSettings>()
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let settings = UserSettings()
        context.insert(settings)
        try? context.save()
        return settings
    }
}
