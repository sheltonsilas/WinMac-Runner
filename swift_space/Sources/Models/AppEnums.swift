import SwiftUI

enum AppPlatform: String, Codable, CaseIterable {
    case macOS
    case windows
    var label: String {
        switch self {
        case .macOS: return "macOS"
        case .windows: return "Windows"
        }
    }
    var icon: String {
        switch self {
        case .macOS: return "macwindow"
        case .windows: return "pc"
        }
    }
}

enum CompatibilityRating: String, Codable, CaseIterable {
    case platinum, gold, silver, bronze, broken
    var label: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .platinum: return Theme.Colors.platinum
        case .gold: return Theme.Colors.gold
        case .silver: return Theme.Colors.silver
        case .bronze: return Theme.Colors.bronze
        case .broken: return Theme.Colors.broken
        }
    }
    var icon: String {
        self == .broken ? "xmark.octagon.fill" : "medal.fill"
    }
}

enum InstanceStatus: String, Codable {
    case loading, running, paused, crashed, stopped
    var color: Color {
        switch self {
        case .loading: return Theme.Colors.textSecondary
        case .running: return Theme.Colors.brand
        case .paused: return Theme.Colors.accent
        case .crashed: return Theme.Colors.error
        case .stopped: return Theme.Colors.textSecondary
        }
    }
}

enum JITStatus: String {
    case active, interpreterFallback, unavailable
    var label: String {
        switch self {
        case .active: return "JIT"
        case .interpreterFallback: return "Interpreter"
        case .unavailable: return "No JIT"
        }
    }
    var color: Color {
        switch self {
        case .active: return Theme.Colors.brand
        case .interpreterFallback: return Theme.Colors.accent
        case .unavailable: return Theme.Colors.error
        }
    }
}

enum JITMode: String, Codable, CaseIterable {
    case auto = "auto"
    case forceInterpreter = "forceInterpreter"
    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .forceInterpreter: return "Force Interpreter"
        }
    }
}

enum CompatibilityFlag: String, Codable, CaseIterable, Identifiable {
    case skipCodeSignatureChecks
    case stubMissingImports
    case forceSingleThread
    case disableAudio
    case lowResolutionFramebuffer
    case verboseAPILogging
    var id: String { rawValue }
    var label: String {
        switch self {
        case .skipCodeSignatureChecks: return "Skip Code Signature Checks"
        case .stubMissingImports: return "Stub Missing Imports"
        case .forceSingleThread: return "Force Single Thread"
        case .disableAudio: return "Disable Audio"
        case .lowResolutionFramebuffer: return "Low Resolution Framebuffer"
        case .verboseAPILogging: return "Verbose API Logging"
        }
    }
}
