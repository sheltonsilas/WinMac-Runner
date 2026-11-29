import Foundation
import SwiftData

@Model
final class AppInstance {
    var id: UUID
    var app: InstalledApp?
    var statusRaw: String
    var executionMode: String
    var memoryUsageBytes: Int64
    var memoryLimitBytes: Int64
    var windowSceneID: String?
    var instructionsExecuted: Int64
    var lastFault: String?
    var startedAt: Date
    var endedAt: Date?

    var status: InstanceStatus {
        get { InstanceStatus(rawValue: statusRaw) ?? .stopped }
        set { statusRaw = newValue.rawValue }
    }
    var uptimeFormatted: String {
        let interval = (endedAt ?? Date()).timeIntervalSince(startedAt)
        let m = Int(interval) / 60
        let s = Int(interval) % 60
        let h = m / 60
        if h > 0 { return "\(h)h \(m % 60)m" }
        return "\(m)m \(s)s"
    }
    var memoryFormatted: String {
        ByteCountFormatter.string(fromByteCount: memoryUsageBytes, countStyle: .memory)
    }
    var memoryLimitFormatted: String {
        ByteCountFormatter.string(fromByteCount: memoryLimitBytes, countStyle: .memory)
    }
    var memoryFraction: Double {
        guard memoryLimitBytes > 0 else { return 0 }
        return Double(memoryUsageBytes) / Double(memoryLimitBytes)
    }
    var instructionsFormatted: String {
        let f = Double(instructionsExecuted)
        if f >= 1_000_000_000 { return String(format: "%.1f B", f / 1_000_000_000) }
        if f >= 1_000_000 { return String(format: "%.1f M", f / 1_000_000) }
        if f >= 1_000 { return String(format: "%.1f K", f / 1_000) }
        return "\(instructionsExecuted)"
    }

    init(app: InstalledApp, executionMode: String, memoryLimitBytes: Int64) {
        self.id = UUID()
        self.app = app
        self.statusRaw = InstanceStatus.loading.rawValue
        self.executionMode = executionMode
        self.memoryUsageBytes = 0
        self.memoryLimitBytes = memoryLimitBytes
        self.windowSceneID = nil
        self.instructionsExecuted = 0
        self.lastFault = nil
        self.startedAt = Date()
        self.endedAt = nil
    }
}
