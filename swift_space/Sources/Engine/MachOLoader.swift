import Foundation
import os.log

struct MachOHeader {
    var magic: UInt32
    var cputype: Int32
    var cpusubtype: Int32
    var filetype: UInt32
    var ncmds: UInt32
    var sizeofcmds: UInt32
    var flags: UInt32
    var reserved: UInt32 // 64-bit only
}

struct MachOLoadCommand {
    var cmd: UInt32
    var cmdsize: UInt32
}

struct MachOSegment64 {
    var segname: String
    var vmaddr: UInt64
    var vmsize: UInt64
    var fileoff: UInt64
    var filesize: UInt64
    var maxprot: Int32
    var initprot: Int32
    var nsects: UInt32
    var flags: UInt32
    var sections: [MachOSection64]
}

struct MachOSection64 {
    var sectname: String
    var segname: String
    var addr: UInt64
    var size: UInt64
    var offset: UInt32
    var align: UInt32
    var reloff: UInt32
    var nreloc: UInt32
    var flags: UInt32
}

struct MachODylib {
    var name: String
    var timestamp: UInt32
    var currentVersion: UInt32
    var compatVersion: UInt32
}

struct MachOSymbol {
    var name: String
    var type: UInt8
    var sect: UInt8
    var desc: Int16
    var value: UInt64
}

struct MachOParseResult {
    var header: MachOHeader
    var segments: [MachOSegment64]
    var dylibs: [MachODylib]
    var entryPoint: UInt64
    var symbols: [MachOSymbol]
    var rpaths: [String]
    var uuid: UUID?
    var architecture: String
    var binaryFormat: BinaryFormat
}

final class MachOLoader {
    private let logger = Logger(subsystem: "WinMacrunner", category: "MachO")

    // Load command constants
    private let LC_SEGMENT_64: UInt32 = 0x19
    private let LC_LOAD_DYLIB: UInt32 = 0x0C
    private let LC_LOAD_WEAK_DYLIB: UInt32 = 0x80000018
    private let LC_MAIN: UInt32 = 0x80000028
    private let LC_SYMTAB: UInt32 = 0x02
    private let LC_DYSYMTAB: UInt32 = 0x0B
    private let LC_ID_DYLIB: UInt32 = 0x0D
    private let LC_RPATH: UInt32 = 0x8000001C
    private let LC_UUID: UInt32 = 0x1B
    private let LC_UNIXTHREAD: UInt32 = 0x05

    // CPU types
    private let CPU_TYPE_X86_64: Int32 = 0x01000007
    private let CPU_TYPE_ARM64: Int32 = 0x0100000C

    func parse(url: URL) throws -> MachOParseResult {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    func parse(data: Data) throws -> MachOParseResult {
        guard data.count >= 32 else {
            throw MachOError.invalidFormat("File too small for Mach-O header")
        }

        var offset = 0

        // Read header
        let magic: UInt32 = data.readLE(at: offset)
        guard magic == 0xFEEDFACF || magic == 0xCFFAEDFE else {
            throw MachOError.invalidFormat("Not a 64-bit Mach-O (magic: 0x\(String(magic, radix: 16)))")
        }

        let needsSwap = magic == 0xCFFAEDFE
        func r32(_ o: Int) -> UInt32 {
            let v: UInt32 = data.readLE(at: o)
            return needsSwap ? v.byteSwapped : v
        }
        func r64(_ o: Int) -> UInt64 {
            let v: UInt64 = data.readLE(at: o)
            return needsSwap ? v.byteSwapped : v
        }
        func ri32(_ o: Int) -> Int32 { Int32(bitPattern: r32(o)) }

        let header = MachOHeader(
            magic: magic,
            cputype: ri32(offset + 4),
            cpusubtype: ri32(offset + 8),
            filetype: r32(offset + 12),
            ncmds: r32(offset + 16),
            sizeofcmds: r32(offset + 20),
            flags: r32(offset + 24),
            reserved: r32(offset + 28)
        )

        let arch: String
        if header.cputype == CPU_TYPE_ARM64 { arch = "arm64" }
        else if header.cputype == CPU_TYPE_X86_64 { arch = "x86_64" }
        else { arch = "unknown (\(header.cputype))" }

        offset = 32 // Size of mach_header_64

        var segments: [MachOSegment64] = []
        var dylibs: [MachODylib] = []
        var entryPoint: UInt64 = 0
        var symbols: [MachOSymbol] = []
        var rpaths: [String] = []
        var uuid: UUID?

        // Parse load commands
        for _ in 0..<header.ncmds {
            guard offset + 8 <= data.count else { break }
            let cmd = r32(offset)
            let cmdsize = r32(offset + 4)
            guard cmdsize >= 8 && offset + Int(cmdsize) <= data.count else { break }

            switch cmd {
            case LC_SEGMENT_64:
                let seg = parseSegment64(data: data, offset: offset, r32: r32, r64: r64, ri32: ri32)
                segments.append(seg)

            case LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_ID_DYLIB:
                let nameOffset = Int(r32(offset + 8))
                let name = data.readCString(at: offset + nameOffset) ?? "unknown"
                let dylib = MachODylib(
                    name: name,
                    timestamp: r32(offset + 12),
                    currentVersion: r32(offset + 16),
                    compatVersion: r32(offset + 20)
                )
                if cmd != LC_ID_DYLIB { dylibs.append(dylib) }

            case LC_MAIN:
                entryPoint = r64(offset + 8) // entryoff
                let textSeg = segments.first { $0.segname == "__TEXT" }
                if let base = textSeg?.vmaddr {
                    entryPoint = base + entryPoint
                }

            case LC_UNIXTHREAD:
                // Entry point in thread state - x86_64: RIP at offset 16*8+8 from thread state
                // Simplified: grab the last 8 bytes of the command as entry
                if header.cputype == CPU_TYPE_X86_64 {
                    entryPoint = r64(offset + 144) // RIP in x86_64 thread state
                } else if header.cputype == CPU_TYPE_ARM64 {
                    entryPoint = r64(offset + 272) // PC in arm64 thread state
                }

            case LC_SYMTAB:
                let symoff = Int(r32(offset + 8))
                let nsyms = Int(r32(offset + 12))
                let stroff = Int(r32(offset + 16))
                symbols = parseSymbols(data: data, symoff: symoff, nsyms: nsyms, stroff: stroff, r32: r32, r64: r64)

            case LC_RPATH:
                let pathOffset = Int(r32(offset + 8))
                if let path = data.readCString(at: offset + pathOffset) {
                    rpaths.append(path)
                }

            case LC_UUID:
                if offset + 24 <= data.count {
                    let uuidBytes = data.subdata(in: (offset + 8)..<(offset + 24))
                    uuid = uuidBytes.withUnsafeBytes { ptr -> UUID in
                        ptr.load(as: UUID.self)
                    }
                }

            default:
                break
            }

            offset += Int(cmdsize)
        }

        logger.info("Parsed Mach-O: \(arch), \(segments.count) segments, \(dylibs.count) dylibs, entry=0x\(String(entryPoint, radix: 16))")

        return MachOParseResult(
            header: header,
            segments: segments,
            dylibs: dylibs,
            entryPoint: entryPoint,
            symbols: symbols,
            rpaths: rpaths,
            uuid: uuid,
            architecture: arch,
            binaryFormat: .machO64
        )
    }

    private func parseSegment64(data: Data, offset: Int, r32: (Int) -> UInt32, r64: (Int) -> UInt64, ri32: (Int) -> Int32) -> MachOSegment64 {
        let segname = data.readFixedString(at: offset + 8, length: 16)
        let vmaddr = r64(offset + 24)
        let vmsize = r64(offset + 32)
        let fileoff = r64(offset + 40)
        let filesize = r64(offset + 48)
        let maxprot = ri32(offset + 56)
        let initprot = ri32(offset + 60)
        let nsects = r32(offset + 64)
        let flags = r32(offset + 68)

        var sections: [MachOSection64] = []
        var sectOffset = offset + 72
        for _ in 0..<nsects {
            guard sectOffset + 80 <= data.count else { break }
            let sect = MachOSection64(
                sectname: data.readFixedString(at: sectOffset, length: 16),
                segname: data.readFixedString(at: sectOffset + 16, length: 16),
                addr: r64(sectOffset + 32),
                size: r64(sectOffset + 40),
                offset: r32(sectOffset + 48),
                align: r32(sectOffset + 52),
                reloff: r32(sectOffset + 56),
                nreloc: r32(sectOffset + 60),
                flags: r32(sectOffset + 64)
            )
            sections.append(sect)
            sectOffset += 80
        }

        return MachOSegment64(
            segname: segname,
            vmaddr: vmaddr,
            vmsize: vmsize,
            fileoff: fileoff,
            filesize: filesize,
            maxprot: maxprot,
            initprot: initprot,
            nsects: nsects,
            flags: flags,
            sections: sections
        )
    }

    private func parseSymbols(data: Data, symoff: Int, nsyms: Int, stroff: Int, r32: (Int) -> UInt32, r64: (Int) -> UInt64) -> [MachOSymbol] {
        var symbols: [MachOSymbol] = []
        let nlistSize = 16 // nlist_64 size
        for i in 0..<min(nsyms, 10000) { // cap at 10k to avoid huge parses
            let so = symoff + i * nlistSize
            guard so + nlistSize <= data.count else { break }
            let strIndex = Int(r32(so))
            let type = data[safe: so + 4] ?? 0
            let sect = data[safe: so + 5] ?? 0
            let desc = Int16(bitPattern: UInt16(r32(so + 6) & 0xFFFF))
            let value = r64(so + 8)
            let name = data.readCString(at: stroff + strIndex) ?? ""
            symbols.append(MachOSymbol(name: name, type: type, sect: sect, desc: desc, value: value))
        }
        return symbols
    }
}

enum MachOError: Error, LocalizedError {
    case invalidFormat(String)
    case unsupportedArchitecture(String)
    var errorDescription: String? {
        switch self {
        case .invalidFormat(let d): return "Invalid Mach-O: \(d)"
        case .unsupportedArchitecture(let d): return "Unsupported architecture: \(d)"
        }
    }
}

// MARK: - Data Extensions
extension Data {
    func readLE<T: FixedWidthInteger>(at offset: Int) -> T {
        let size = MemoryLayout<T>.size
        guard offset + size <= count else { return 0 }
        return subdata(in: offset..<(offset + size)).withUnsafeBytes { $0.load(as: T.self) }
    }

    func readFixedString(at offset: Int, length: Int) -> String {
        guard offset + length <= count else { return "" }
        let sub = subdata(in: offset..<(offset + length))
        if let idx = sub.firstIndex(of: 0) {
            return String(data: sub[sub.startIndex..<idx], encoding: .utf8) ?? ""
        }
        return String(data: sub, encoding: .utf8) ?? ""
    }

    func readCString(at offset: Int) -> String? {
        guard offset >= 0 && offset < count else { return nil }
        var end = offset
        while end < count && self[end] != 0 { end += 1 }
        guard end > offset else { return "" }
        return String(data: subdata(in: offset..<end), encoding: .utf8)
    }

    subscript(safe index: Int) -> UInt8? {
        guard index >= 0 && index < count else { return nil }
        return self[index]
    }
}
