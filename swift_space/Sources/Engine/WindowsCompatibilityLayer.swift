import Foundation
import os.log

final class WindowsCompatibilityLayer {
    private let logger = Logger(subsystem: "WinMacrunner", category: "WinCompat")
    private let peLoader = PELoader()
    private let wineAPI = WineAPIBridge.shared
    private let registry: RegistryStub
    private let dxBridge: DirectXMetalBridge
    private var parseResult: PEParseResult?

    init(windowsVersion: String = "Windows 10", directXEnabled: Bool = true) {
        self.registry = RegistryStub()
        self.registry.windowsVersion = windowsVersion
        self.dxBridge = DirectXMetalBridge()
        wineAPI.reportedVersion = windowsVersion
    }

    func load(url: URL, engine: InterpreterEngine) throws -> UInt64 {
        logger.info("Loading Windows binary: \(url.lastPathComponent)")
        let result = try peLoader.parse(url: url)
        parseResult = result

        let data = try Data(contentsOf: url)
        let imageBase = result.optionalHeader.imageBase

        // Map headers
        let headerSize = Int(result.optionalHeader.sizeOfHeaders)
        if headerSize <= data.count {
            let headerData = data.subdata(in: 0..<headerSize)
            _ = engine.memory.allocate(at: imageBase, size: headerSize)
            engine.memory.writeBlock(imageBase, headerData)
        }

        // Map sections
        for section in result.sections {
            let va = imageBase + UInt64(section.virtualAddress)
            let rawOffset = Int(section.pointerToRawData)
            let rawSize = Int(section.sizeOfRawData)
            let virtSize = Int(section.virtualSize)
            _ = engine.memory.allocate(at: va, size: max(rawSize, virtSize))
            if rawSize > 0 && rawOffset + rawSize <= data.count {
                let secData = data.subdata(in: rawOffset..<(rawOffset + rawSize))
                engine.memory.writeBlock(va, secData)
            }
            logger.info("Mapped section \(section.name) at 0x\(String(va, radix: 16)), size=\(rawSize)")
        }

        // Set up stack
        let stackBase: UInt64 = 0x0030_0000
        let stackSize = 1024 * 1024
        _ = engine.memory.allocate(at: stackBase, size: stackSize)
        engine.regs.rsp = stackBase + UInt64(stackSize) - 8
        engine.regs.rbp = engine.regs.rsp

        // Set up PEB/TEB stubs at known addresses
        let pebAddr: UInt64 = 0x7FFD_E000
        _ = engine.memory.allocate(at: pebAddr, size: 4096)
        engine.regs.setGPR(6, pebAddr) // GS segment typically points to TEB

        logger.info("Windows binary ready, entry=0x\(String(result.entryPoint, radix: 16))")
        return result.entryPoint
    }

    func start(engine: InterpreterEngine, entryPoint: UInt64) {
        engine.emit(.log("Starting Windows binary at 0x\(String(entryPoint, radix: 16))"))
        engine.emit(.log("Wine API bridges: \(wineAPI.totalAPIs) APIs across \(wineAPI.apiTable.count) DLLs"))
        engine.emit(.log("Registry: populated with \(registry.windowsVersion) defaults"))
        engine.emit(.log("Wineserver thread: running (single-process model)"))
        engine.run(entryPoint: entryPoint, stackPointer: engine.regs.rsp)
    }

    var importedDLLs: [PEImportEntry] { parseResult?.imports ?? [] }
}
