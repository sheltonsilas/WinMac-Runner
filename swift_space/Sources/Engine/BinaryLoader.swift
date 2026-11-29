import Foundation
import os.log

enum BinaryFormat {
    case machO64
    case machOFat
    case pe32
    case pe32Plus
    case unknown

    var label: String {
        switch self {
        case .machO64: return "Mach-O 64"
        case .machOFat: return "Mach-O Fat"
        case .pe32: return "PE32"
        case .pe32Plus: return "PE32+"
        case .unknown: return "Unknown"
        }
    }
}

struct BinaryInfo {
    var format: BinaryFormat
    var architecture: String
    var entryPoint: UInt64
    var segments: [SegmentInfo]
    var dependencies: [DependencyInfo]
    var symbolCount: Int
}

struct SegmentInfo {
    var name: String
    var virtualAddress: UInt64
    var virtualSize: UInt64
    var fileOffset: UInt64
    var fileSize: UInt64
    var protections: String
}

struct DependencyInfo: Identifiable {
    var id: String { name }
    var name: String
    var resolved: Bool
    var importedFunctions: [String]
}

final class BinaryLoader {
    private let logger = Logger(subsystem: "WinMacrunner", category: "BinaryLoader")

    func detectFormat(at url: URL) throws -> BinaryFormat {
        let handle = try FileHandle(forReadingFrom: url)
        defer { handle.closeFile() }
        guard let magic = handle.readData(ofLength: 4).withUnsafeBytes({ ptr -> UInt32? in
            guard ptr.count >= 4 else { return nil }
            return ptr.load(as: UInt32.self)
        }) else {
            return .unknown
        }

        // Mach-O 64-bit magic: 0xFEEDFACF
        if magic == 0xFEEDFACF || magic == 0xCFFAEDFE {
            return .machO64
        }
        // Fat binary magic: 0xCAFEBABE or 0xBEBAFECA
        if magic == 0xCAFEBABE || magic == 0xBEBAFECA {
            return .machOFat
        }
        // PE: starts with MZ (0x5A4D)
        let mz = UInt16(magic & 0xFFFF)
        if mz == 0x5A4D {
            // Read e_lfanew at offset 0x3C
            handle.seek(toFileOffset: 0x3C)
            let lfanewData = handle.readData(ofLength: 4)
            if lfanewData.count == 4 {
                let lfanew = lfanewData.withUnsafeBytes { $0.load(as: UInt32.self) }
                handle.seek(toFileOffset: UInt64(lfanew))
                let sigData = handle.readData(ofLength: 4)
                if sigData.count == 4 {
                    let peSig = sigData.withUnsafeBytes { $0.load(as: UInt32.self) }
                    if peSig == 0x00004550 { // "PE\0\0"
                        // Check optional header magic
                        handle.seek(toFileOffset: UInt64(lfanew) + 24)
                        let optData = handle.readData(ofLength: 2)
                        if optData.count == 2 {
                            let optMagic = optData.withUnsafeBytes { $0.load(as: UInt16.self) }
                            return optMagic == 0x20B ? .pe32Plus : .pe32
                        }
                    }
                }
            }
            return .pe32
        }
        return .unknown
    }

    func loadIntoMemory(data: Data, baseAddress: UInt64, engine: InterpreterEngine) {
        engine.memory.writeBlock(baseAddress, data)
        logger.info("Loaded \(data.count) bytes at 0x\(String(baseAddress, radix: 16))")
    }
}
