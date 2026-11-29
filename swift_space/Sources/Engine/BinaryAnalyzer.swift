import Foundation
import os.log

struct AnalysisReport {
    var format: BinaryFormat
    var architecture: String
    var entryPoint: UInt64
    var segments: [SegmentInfo]
    var dependencies: [DependencyInfo]
    var compatibilityRating: CompatibilityRating
    var symbolCount: Int
    var fileSize: Int64
}

final class BinaryAnalyzer {
    private let logger = Logger(subsystem: "WinMacrunner", category: "Analyzer")
    private let machOLoader = MachOLoader()
    private let peLoader = PELoader()
    private let binaryLoader = BinaryLoader()
    private let cocoaShim = CocoaAPIShim.shared
    private let wineAPI = WineAPIBridge.shared

    func analyze(url: URL) async throws -> AnalysisReport {
        let format = try binaryLoader.detectFormat(at: url)
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs[.size] as? Int64) ?? 0

        switch format {
        case .machO64, .machOFat:
            return try analyzeMachO(url: url, format: format, fileSize: fileSize)
        case .pe32, .pe32Plus:
            return try analyzePE(url: url, format: format, fileSize: fileSize)
        case .unknown:
            throw AnalysisError.unknownFormat
        }
    }

    private func analyzeMachO(url: URL, format: BinaryFormat, fileSize: Int64) throws -> AnalysisReport {
        let result = try machOLoader.parse(url: url)

        let segments = result.segments.map { seg in
            SegmentInfo(
                name: seg.segname,
                virtualAddress: seg.vmaddr,
                virtualSize: seg.vmsize,
                fileOffset: seg.fileoff,
                fileSize: seg.filesize,
                protections: protString(init: seg.initprot)
            )
        }

        let dyldStub = DyldStub(cocoaShim: cocoaShim)
        let resolution = dyldStub.resolveAll(
            dylibs: result.dylibs,
            executablePath: url.path,
            rpaths: result.rpaths
        )

        let deps = result.dylibs.map { dylib -> DependencyInfo in
            let name = extractLibName(from: dylib.name)
            let resolved = resolution.resolved.contains { $0.name == name || dylib.name.contains($0.name) }
            return DependencyInfo(name: dylib.name, resolved: resolved, importedFunctions: [])
        }

        let rating = computeRating(
            architecture: result.architecture,
            platform: .macOS,
            totalDeps: deps.count,
            resolvedDeps: deps.filter(\.resolved).count,
            hasEntryPoint: result.entryPoint != 0
        )

        return AnalysisReport(
            format: format,
            architecture: result.architecture,
            entryPoint: result.entryPoint,
            segments: segments,
            dependencies: deps,
            compatibilityRating: rating,
            symbolCount: result.symbols.count,
            fileSize: fileSize
        )
    }

    private func analyzePE(url: URL, format: BinaryFormat, fileSize: Int64) throws -> AnalysisReport {
        let result = try peLoader.parse(url: url)

        let segments = result.sections.map { section in
            SegmentInfo(
                name: section.name,
                virtualAddress: UInt64(section.virtualAddress),
                virtualSize: UInt64(section.virtualSize),
                fileOffset: UInt64(section.pointerToRawData),
                fileSize: UInt64(section.sizeOfRawData),
                protections: section.protections
            )
        }

        let deps = result.imports.map { imp -> DependencyInfo in
            let resolved = wineAPI.canResolveDLL(imp.dllName)
            return DependencyInfo(name: imp.dllName, resolved: resolved, importedFunctions: imp.functions)
        }

        let rating = computeRating(
            architecture: result.architecture,
            platform: .windows,
            totalDeps: deps.count,
            resolvedDeps: deps.filter(\.resolved).count,
            hasEntryPoint: result.entryPoint != 0
        )

        return AnalysisReport(
            format: format,
            architecture: result.architecture,
            entryPoint: result.entryPoint,
            segments: segments,
            dependencies: deps,
            compatibilityRating: rating,
            symbolCount: result.exports.count,
            fileSize: fileSize
        )
    }

    // MARK: - Compatibility Rating
    private func computeRating(architecture: String, platform: AppPlatform, totalDeps: Int, resolvedDeps: Int, hasEntryPoint: Bool) -> CompatibilityRating {
        // Unsupported architectures
        let unsupported = ["ppc", "ppc64", "armv7", "armv6"]
        if unsupported.contains(architecture.lowercased()) { return .broken }
        if !hasEntryPoint { return .broken }

        guard totalDeps > 0 else {
            // No dependencies - simple binary
            if platform == .macOS && architecture == "arm64" { return .gold }
            return .platinum
        }

        let ratio = Double(resolvedDeps) / Double(totalDeps)
        if ratio >= 0.95 {
            // arm64 Mach-O caps at gold (native code path unavailable)
            if platform == .macOS && architecture == "arm64" { return .gold }
            return .platinum
        }
        if ratio >= 0.80 { return .gold }
        if ratio >= 0.60 { return .silver }
        return .bronze
    }

    private func protString(init prot: Int32) -> String {
        var s = ""
        if prot & 1 != 0 { s += "R" }
        if prot & 2 != 0 { s += "W" }
        if prot & 4 != 0 { s += "X" }
        return s.isEmpty ? "---" : s
    }

    private func extractLibName(from path: String) -> String {
        let components = path.split(separator: "/")
        if let fw = components.first(where: { $0.hasSuffix(".framework") }) {
            return String(fw).replacingOccurrences(of: ".framework", with: "")
        }
        return String(components.last ?? Substring(path))
    }
}

enum AnalysisError: Error, LocalizedError {
    case unknownFormat
    case parseFailed(String)
    var errorDescription: String? {
        switch self {
        case .unknownFormat: return "Unrecognized binary format"
        case .parseFailed(let d): return "Parse failed: \(d)"
        }
    }
}
