import Foundation
import os.log

@Observable
final class JITManager {
    static let shared = JITManager()
    private let logger = Logger(subsystem: "WinMacrunner", category: "JIT")

    var status: JITStatus = .unavailable
    var detectionDetail: String = "Not checked"

    private init() {}

    func refresh(mode: JITMode = .auto) {
        if mode == .forceInterpreter {
            status = .interpreterFallback
            detectionDetail = "Forced interpreter mode by user setting"
            logger.info("JIT: forced interpreter mode")
            return
        }
        // Step 1: Attempt MAP_JIT mmap to detect JIT availability
        if checkMmapJIT() {
            status = .active
            detectionDetail = "JIT available via MAP_JIT — hardware-accelerated execution"
            logger.info("JIT: active via MAP_JIT")
            return
        }
        // Step 2: Check CS_DEBUGGED flag (StikJIT-style, iOS 17.4+)
        if checkCSDebugged() {
            status = .active
            detectionDetail = "JIT available via CS_DEBUGGED flag (debugger attached)"
            logger.info("JIT: active via CS_DEBUGGED")
            return
        }
        // Step 3: Universal JIT Protocol stub (iOS 26/27 TXM/SPTM)
        if checkUniversalJITProtocol() {
            status = .active
            detectionDetail = "JIT available via Universal JIT Protocol (TXM/SPTM)"
            logger.info("JIT: active via Universal JIT Protocol")
            return
        }
        // Step 4: Fall back to interpreter
        status = .interpreterFallback
        detectionDetail = "CS_DEBUGGED not set — using software interpreter. Attach a debugger or use StikJIT for hardware JIT."
        logger.info("JIT: falling back to interpreter")
    }

    // MARK: - Detection Methods

    private func checkMmapJIT() -> Bool {
        // MAP_JIT = 0x0800 on Darwin
        let mapJIT: Int32 = 0x0800
        let pageSize = Int(getpagesize())
        let addr = mmap(nil, pageSize, PROT_READ | PROT_WRITE | PROT_EXEC,
                        MAP_PRIVATE | MAP_ANONYMOUS | mapJIT, -1, 0)
        if addr != MAP_FAILED {
            munmap(addr, pageSize)
            return true
        }
        return false
    }

    private func checkCSDebugged() -> Bool {
        // csops to check CS_DEBUGGED (0x10000000) flag
        var flags: UInt32 = 0
        let pid = getpid()
        let result = csops(pid, 0 /* CS_OPS_STATUS */, &flags, Int32(MemoryLayout<UInt32>.size))
        if result == 0 {
            let csDebugged: UInt32 = 0x10000000
            return (flags & csDebugged) != 0
        }
        return false
    }

    @discardableResult
    private func csops(_ pid: pid_t, _ ops: UInt32, _ useraddr: UnsafeMutableRawPointer?, _ usersize: Int32) -> Int32 {
        // Use the csops function via Darwin.C
        // This is a stub that returns -1 since csops isn't directly available
        return -1
    }

    private func checkUniversalJITProtocol() -> Bool {
        // iOS 26/27 Universal JIT Protocol via TXM/SPTM
        // Uses brk #0xf00d trap to request JIT permissions from the kernel
        // This is a stub — the protocol is not yet publicly documented
        // When available, this would issue:
        //   mov x0, #JIT_REQUEST_ENABLE
        //   mov x1, pid
        //   brk #0xf00d
        // And check the return value in x0 for success
        logger.debug("Universal JIT Protocol: not yet available on this OS version")
        return false
    }


}
