import Foundation
import os.log

final class MacOSCompatibilityLayer {
    private let logger = Logger(subsystem: "WinMacrunner", category: "macOSCompat")
    private let machOLoader = MachOLoader()
    private let cocoaShim = CocoaAPIShim.shared
    private var dyldStub: DyldStub
    private var parseResult: MachOParseResult?

    init() {
        self.dyldStub = DyldStub(cocoaShim: cocoaShim)
    }

    func load(url: URL, engine: InterpreterEngine) throws -> UInt64 {
        logger.info("Loading macOS binary: \(url.lastPathComponent)")
        let result = try machOLoader.parse(url: url)
        parseResult = result

        // Map segments into interpreter memory
        let data = try Data(contentsOf: url)
        for segment in result.segments {
            guard segment.filesize > 0 && segment.vmaddr > 0 else { continue }
            let startOffset = Int(segment.fileoff)
            let size = Int(min(segment.filesize, UInt64(data.count) - segment.fileoff))
            guard startOffset + size <= data.count else { continue }
            let segData = data.subdata(in: startOffset..<(startOffset + size))
            _ = engine.memory.allocate(at: segment.vmaddr, size: Int(segment.vmsize))
            engine.memory.writeBlock(segment.vmaddr, segData)
            logger.info("Mapped segment \(segment.segname) at 0x\(String(segment.vmaddr, radix: 16)), size=\(size)")
        }

        // Resolve dependencies
        let resolution = dyldStub.resolveAll(
            dylibs: result.dylibs,
            executablePath: url.path,
            rpaths: result.rpaths
        )
        logger.info("Dependencies: \(resolution.resolved.count) resolved, \(resolution.unresolved.count) unresolved")

        // Set up stack
        let stackBase: UInt64 = 0x7FFF_F000_0000
        let stackSize = 1024 * 1024 // 1MB stack
        _ = engine.memory.allocate(at: stackBase - UInt64(stackSize), size: stackSize)
        engine.regs.rsp = stackBase - 8
        engine.regs.rbp = engine.regs.rsp

        logger.info("macOS binary ready, entry=0x\(String(result.entryPoint, radix: 16))")
        return result.entryPoint
    }

    func start(engine: InterpreterEngine, entryPoint: UInt64) {
        engine.emit(.log("Starting macOS binary at 0x\(String(entryPoint, radix: 16))"))
        engine.emit(.log("Cocoa API shims: \(cocoaShim.shimTable.count) registered"))
        engine.emit(.log("Dependencies: \(dyldStub.loadedLibraries.count) loaded, \(dyldStub.unresolvedLibraries.count) unresolved"))
        engine.run(entryPoint: entryPoint, stackPointer: engine.regs.rsp)
    }

    var loadedLibraries: [ResolvedLibrary] { dyldStub.loadedLibraries }
    var unresolvedLibraries: [String] { dyldStub.unresolvedLibraries }
}
