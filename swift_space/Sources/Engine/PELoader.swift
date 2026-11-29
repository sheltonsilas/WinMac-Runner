import Foundation
import os.log

struct PEDOSHeader {
    var e_magic: UInt16 // MZ = 0x5A4D
    var e_lfanew: UInt32
}

struct PEFileHeader {
    var machine: UInt16
    var numberOfSections: UInt16
    var timeDateStamp: UInt32
    var pointerToSymbolTable: UInt32
    var numberOfSymbols: UInt32
    var sizeOfOptionalHeader: UInt16
    var characteristics: UInt16
}

struct PEOptionalHeader {
    var magic: UInt16 // PE32=0x10B, PE32+=0x20B
    var majorLinkerVersion: UInt8
    var minorLinkerVersion: UInt8
    var sizeOfCode: UInt32
    var sizeOfInitializedData: UInt32
    var sizeOfUninitializedData: UInt32
    var addressOfEntryPoint: UInt32
    var baseOfCode: UInt32
    var imageBase: UInt64
    var sectionAlignment: UInt32
    var fileAlignment: UInt32
    var sizeOfImage: UInt32
    var sizeOfHeaders: UInt32
    var subsystem: UInt16
    var numberOfRvaAndSizes: UInt32
    var dataDirectories: [PEDataDirectory]
}

struct PEDataDirectory {
    var virtualAddress: UInt32
    var size: UInt32
}

struct PESection {
    var name: String
    var virtualSize: UInt32
    var virtualAddress: UInt32
    var sizeOfRawData: UInt32
    var pointerToRawData: UInt32
    var characteristics: UInt32

    var protections: String {
        var p = ""
        if characteristics & 0x20000000 != 0 { p += "X" }
        if characteristics & 0x40000000 != 0 { p += "R" }
        if characteristics & 0x80000000 != 0 { p += "W" }
        return p.isEmpty ? "---" : p
    }
}

struct PEImportEntry {
    var dllName: String
    var functions: [String]
}

struct PEExportEntry {
    var name: String
    var ordinal: UInt16
    var rva: UInt32
}

struct PEParseResult {
    var dosHeader: PEDOSHeader
    var fileHeader: PEFileHeader
    var optionalHeader: PEOptionalHeader
    var sections: [PESection]
    var imports: [PEImportEntry]
    var exports: [PEExportEntry]
    var entryPoint: UInt64
    var architecture: String
    var binaryFormat: BinaryFormat
    var iconData: Data?
}

final class PELoader {
    private let logger = Logger(subsystem: "WinMacrunner", category: "PE")

    // Machine types
    private let IMAGE_FILE_MACHINE_I386: UInt16 = 0x014C
    private let IMAGE_FILE_MACHINE_AMD64: UInt16 = 0x8664
    private let IMAGE_FILE_MACHINE_ARM64: UInt16 = 0xAA64

    func parse(url: URL) throws -> PEParseResult {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    func parse(data: Data) throws -> PEParseResult {
        guard data.count >= 64 else {
            throw PEError.invalidFormat("File too small for PE")
        }

        // DOS Header
        let e_magic: UInt16 = data.readLE(at: 0)
        guard e_magic == 0x5A4D else {
            throw PEError.invalidFormat("Missing MZ signature")
        }
        let e_lfanew: UInt32 = data.readLE(at: 0x3C)
        let dosHeader = PEDOSHeader(e_magic: e_magic, e_lfanew: e_lfanew)

        // PE Signature
        let peOffset = Int(e_lfanew)
        guard peOffset + 4 <= data.count else {
            throw PEError.invalidFormat("Invalid e_lfanew")
        }
        let peSig: UInt32 = data.readLE(at: peOffset)
        guard peSig == 0x00004550 else {
            throw PEError.invalidFormat("Missing PE signature")
        }

        // File Header (COFF)
        let fhOffset = peOffset + 4
        guard fhOffset + 20 <= data.count else {
            throw PEError.invalidFormat("Truncated file header")
        }
        let fileHeader = PEFileHeader(
            machine: data.readLE(at: fhOffset),
            numberOfSections: data.readLE(at: fhOffset + 2),
            timeDateStamp: data.readLE(at: fhOffset + 4),
            pointerToSymbolTable: data.readLE(at: fhOffset + 8),
            numberOfSymbols: data.readLE(at: fhOffset + 12),
            sizeOfOptionalHeader: data.readLE(at: fhOffset + 16),
            characteristics: data.readLE(at: fhOffset + 18)
        )

        let arch: String
        switch fileHeader.machine {
        case IMAGE_FILE_MACHINE_AMD64: arch = "x86_64"
        case IMAGE_FILE_MACHINE_I386: arch = "i386"
        case IMAGE_FILE_MACHINE_ARM64: arch = "ARM64"
        default: arch = "unknown (0x\(String(fileHeader.machine, radix: 16)))"
        }

        // Optional Header
        let ohOffset = fhOffset + 20
        guard ohOffset + 2 <= data.count else {
            throw PEError.invalidFormat("Truncated optional header")
        }
        let optMagic: UInt16 = data.readLE(at: ohOffset)
        let isPE32Plus = optMagic == 0x20B

        let imageBase: UInt64
        let addressOfEntryPoint: UInt32 = data.readLE(at: ohOffset + 16)
        let baseOfCode: UInt32 = data.readLE(at: ohOffset + 20)

        if isPE32Plus {
            imageBase = data.readLE(at: ohOffset + 24)
        } else {
            imageBase = UInt64(data.readLE(at: ohOffset + 28) as UInt32)
        }

        let sectionAlignment: UInt32 = data.readLE(at: ohOffset + (isPE32Plus ? 32 : 32))
        let fileAlignment: UInt32 = data.readLE(at: ohOffset + (isPE32Plus ? 36 : 36))
        let sizeOfImage: UInt32 = data.readLE(at: ohOffset + (isPE32Plus ? 56 : 56))
        let sizeOfHeaders: UInt32 = data.readLE(at: ohOffset + (isPE32Plus ? 60 : 60))
        let subsystem: UInt16 = data.readLE(at: ohOffset + (isPE32Plus ? 68 : 68))
        let numberOfRvaAndSizes: UInt32 = data.readLE(at: ohOffset + (isPE32Plus ? 108 : 92))

        // Data directories
        let ddOffset = ohOffset + (isPE32Plus ? 112 : 96)
        var dataDirectories: [PEDataDirectory] = []
        for i in 0..<min(Int(numberOfRvaAndSizes), 16) {
            let o = ddOffset + i * 8
            guard o + 8 <= data.count else { break }
            dataDirectories.append(PEDataDirectory(
                virtualAddress: data.readLE(at: o),
                size: data.readLE(at: o + 4)
            ))
        }

        let optionalHeader = PEOptionalHeader(
            magic: optMagic,
            majorLinkerVersion: data[safe: ohOffset + 2] ?? 0,
            minorLinkerVersion: data[safe: ohOffset + 3] ?? 0,
            sizeOfCode: data.readLE(at: ohOffset + 4),
            sizeOfInitializedData: data.readLE(at: ohOffset + 8),
            sizeOfUninitializedData: data.readLE(at: ohOffset + 12),
            addressOfEntryPoint: addressOfEntryPoint,
            baseOfCode: baseOfCode,
            imageBase: imageBase,
            sectionAlignment: sectionAlignment,
            fileAlignment: fileAlignment,
            sizeOfImage: sizeOfImage,
            sizeOfHeaders: sizeOfHeaders,
            subsystem: subsystem,
            numberOfRvaAndSizes: numberOfRvaAndSizes,
            dataDirectories: dataDirectories
        )

        // Sections
        let sectionsOffset = ohOffset + Int(fileHeader.sizeOfOptionalHeader)
        var sections: [PESection] = []
        for i in 0..<Int(fileHeader.numberOfSections) {
            let so = sectionsOffset + i * 40
            guard so + 40 <= data.count else { break }
            let name = data.readFixedString(at: so, length: 8)
            sections.append(PESection(
                name: name,
                virtualSize: data.readLE(at: so + 8),
                virtualAddress: data.readLE(at: so + 12),
                sizeOfRawData: data.readLE(at: so + 16),
                pointerToRawData: data.readLE(at: so + 20),
                characteristics: data.readLE(at: so + 36)
            ))
        }

        // Import table
        var imports: [PEImportEntry] = []
        if dataDirectories.count > 1 && dataDirectories[1].virtualAddress != 0 {
            imports = parseImports(data: data, sections: sections, importRVA: dataDirectories[1].virtualAddress, imageBase: imageBase, isPE32Plus: isPE32Plus)
        }

        // Export table
        var exports: [PEExportEntry] = []
        if !dataDirectories.isEmpty && dataDirectories[0].virtualAddress != 0 {
            exports = parseExports(data: data, sections: sections, exportRVA: dataDirectories[0].virtualAddress)
        }

        // Resource section for icons
        var iconData: Data? = nil
        if dataDirectories.count > 2 && dataDirectories[2].virtualAddress != 0 {
            iconData = extractIcon(data: data, sections: sections, rsrcRVA: dataDirectories[2].virtualAddress)
        }

        let entryPoint = imageBase + UInt64(addressOfEntryPoint)

        logger.info("Parsed PE: \(arch), \(sections.count) sections, \(imports.count) DLL imports, entry=0x\(String(entryPoint, radix: 16))")

        return PEParseResult(
            dosHeader: dosHeader,
            fileHeader: fileHeader,
            optionalHeader: optionalHeader,
            sections: sections,
            imports: imports,
            exports: exports,
            entryPoint: entryPoint,
            architecture: arch,
            binaryFormat: isPE32Plus ? .pe32Plus : .pe32,
            iconData: iconData
        )
    }

    // MARK: - Import Table Parsing
    private func parseImports(data: Data, sections: [PESection], importRVA: UInt32, imageBase: UInt64, isPE32Plus: Bool) -> [PEImportEntry] {
        guard let importFileOffset = rvaToFileOffset(rva: importRVA, sections: sections) else { return [] }
        var imports: [PEImportEntry] = []
        var descriptorOffset = importFileOffset
        let descriptorSize = 20

        while descriptorOffset + descriptorSize <= data.count {
            let nameRVA: UInt32 = data.readLE(at: descriptorOffset + 12)
            let iltRVA: UInt32 = data.readLE(at: descriptorOffset) // OriginalFirstThunk
            if nameRVA == 0 && iltRVA == 0 { break }

            let dllName: String
            if let nameOffset = rvaToFileOffset(rva: nameRVA, sections: sections) {
                dllName = data.readCString(at: nameOffset) ?? "unknown.dll"
            } else {
                dllName = "unknown.dll"
            }

            var functions: [String] = []
            if iltRVA != 0, let iltOffset = rvaToFileOffset(rva: iltRVA, sections: sections) {
                var entryOffset = iltOffset
                let entrySize = isPE32Plus ? 8 : 4
                while entryOffset + entrySize <= data.count {
                    let entry: UInt64
                    if isPE32Plus {
                        entry = data.readLE(at: entryOffset)
                    } else {
                        entry = UInt64(data.readLE(at: entryOffset) as UInt32)
                    }
                    if entry == 0 { break }

                    // Check ordinal flag
                    let ordinalFlag: UInt64 = isPE32Plus ? 0x8000000000000000 : 0x80000000
                    if entry & ordinalFlag != 0 {
                        let ordinal = entry & 0xFFFF
                        functions.append("Ordinal #\(ordinal)")
                    } else {
                        let hintRVA = UInt32(entry & 0x7FFFFFFF)
                        if let hintOffset = rvaToFileOffset(rva: hintRVA, sections: sections) {
                            let funcName = data.readCString(at: hintOffset + 2) ?? "?"
                            functions.append(funcName)
                        }
                    }
                    entryOffset += entrySize
                    if functions.count > 500 { break } // Safety cap
                }
            }

            imports.append(PEImportEntry(dllName: dllName, functions: functions))
            descriptorOffset += descriptorSize
            if imports.count > 200 { break } // Safety cap
        }

        return imports
    }

    // MARK: - Export Table Parsing
    private func parseExports(data: Data, sections: [PESection], exportRVA: UInt32) -> [PEExportEntry] {
        guard let exportOffset = rvaToFileOffset(rva: exportRVA, sections: sections) else { return [] }
        guard exportOffset + 40 <= data.count else { return [] }

        let numberOfNames: UInt32 = data.readLE(at: exportOffset + 24)
        let addressOfFunctionsRVA: UInt32 = data.readLE(at: exportOffset + 28)
        let addressOfNamesRVA: UInt32 = data.readLE(at: exportOffset + 32)
        let addressOfNameOrdinalsRVA: UInt32 = data.readLE(at: exportOffset + 36)

        guard let namesOffset = rvaToFileOffset(rva: addressOfNamesRVA, sections: sections),
              let ordinalsOffset = rvaToFileOffset(rva: addressOfNameOrdinalsRVA, sections: sections),
              let functionsOffset = rvaToFileOffset(rva: addressOfFunctionsRVA, sections: sections)
        else { return [] }

        var exports: [PEExportEntry] = []
        for i in 0..<min(Int(numberOfNames), 1000) {
            let nameRVA: UInt32 = data.readLE(at: namesOffset + i * 4)
            let ordinal: UInt16 = data.readLE(at: ordinalsOffset + i * 2)
            let funcRVA: UInt32 = data.readLE(at: functionsOffset + Int(ordinal) * 4)
            let name: String
            if let nameOff = rvaToFileOffset(rva: nameRVA, sections: sections) {
                name = data.readCString(at: nameOff) ?? "?"
            } else {
                name = "?"
            }
            exports.append(PEExportEntry(name: name, ordinal: ordinal, rva: funcRVA))
        }
        return exports
    }

    // MARK: - Icon Extraction
    private func extractIcon(data: Data, sections: [PESection], rsrcRVA: UInt32) -> Data? {
        // Simplified: look for a bitmap/icon group in resources
        guard let _ = rvaToFileOffset(rva: rsrcRVA, sections: sections) else { return nil }
        // Full icon extraction from PE resources is complex; return nil for now
        // The app uses SF Symbol fallback when no icon is found
        return nil
    }

    // MARK: - RVA to File Offset
    private func rvaToFileOffset(rva: UInt32, sections: [PESection]) -> Int? {
        for section in sections {
            if rva >= section.virtualAddress && rva < section.virtualAddress + max(section.virtualSize, section.sizeOfRawData) {
                let delta = rva - section.virtualAddress
                return Int(section.pointerToRawData + delta)
            }
        }
        return nil
    }
}

enum PEError: Error, LocalizedError {
    case invalidFormat(String)
    case unsupportedArchitecture(String)
    var errorDescription: String? {
        switch self {
        case .invalidFormat(let d): return "Invalid PE: \(d)"
        case .unsupportedArchitecture(let d): return "Unsupported architecture: \(d)"
        }
    }
}
