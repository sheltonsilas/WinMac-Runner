import Foundation
import os.log

// MARK: - Register File
struct RegisterFile {
    var rax: UInt64 = 0
    var rbx: UInt64 = 0
    var rcx: UInt64 = 0
    var rdx: UInt64 = 0
    var rsi: UInt64 = 0
    var rdi: UInt64 = 0
    var rbp: UInt64 = 0
    var rsp: UInt64 = 0
    var r8: UInt64 = 0
    var r9: UInt64 = 0
    var r10: UInt64 = 0
    var r11: UInt64 = 0
    var r12: UInt64 = 0
    var r13: UInt64 = 0
    var r14: UInt64 = 0
    var r15: UInt64 = 0
    var rip: UInt64 = 0
    var rflags: UInt64 = 0
    var cs: UInt16 = 0x33
    var ds: UInt16 = 0
    var es: UInt16 = 0
    var fs: UInt16 = 0
    var gs: UInt16 = 0
    var ss: UInt16 = 0x2b
    var xmm: [SIMD2<UInt64>] = Array(repeating: .zero, count: 16)

    mutating func setGPR(_ index: Int, _ value: UInt64) {
        switch index {
        case 0: rax = value; case 1: rcx = value; case 2: rdx = value; case 3: rbx = value
        case 4: rsp = value; case 5: rbp = value; case 6: rsi = value; case 7: rdi = value
        case 8: r8 = value; case 9: r9 = value; case 10: r10 = value; case 11: r11 = value
        case 12: r12 = value; case 13: r13 = value; case 14: r14 = value; case 15: r15 = value
        default: break
        }
    }
    func getGPR(_ index: Int) -> UInt64 {
        switch index {
        case 0: return rax; case 1: return rcx; case 2: return rdx; case 3: return rbx
        case 4: return rsp; case 5: return rbp; case 6: return rsi; case 7: return rdi
        case 8: return r8; case 9: return r9; case 10: return r10; case 11: return r11
        case 12: return r12; case 13: return r13; case 14: return r14; case 15: return r15
        default: return 0
        }
    }

    // RFLAGS bits
    var carryFlag: Bool { get { rflags & 1 != 0 } set { if newValue { rflags |= 1 } else { rflags &= ~1 } } }
    var zeroFlag: Bool { get { rflags & 0x40 != 0 } set { if newValue { rflags |= 0x40 } else { rflags &= ~0x40 } } }
    var signFlag: Bool { get { rflags & 0x80 != 0 } set { if newValue { rflags |= 0x80 } else { rflags &= ~0x80 } } }
    var overflowFlag: Bool { get { rflags & 0x800 != 0 } set { if newValue { rflags |= 0x800 } else { rflags &= ~0x800 } } }
}

// MARK: - Virtual Memory
final class VirtualMemory {
    private let pageSize: Int = 4096
    private var pages: [UInt64: Data] = [:] // page address -> page data
    private(set) var allocatedBytes: Int = 0
    let budgetBytes: Int

    init(budgetMB: Int) {
        self.budgetBytes = budgetMB * 1024 * 1024
    }

    func read8(_ addr: UInt64) -> UInt8 {
        let pageAddr = addr & ~UInt64(pageSize - 1)
        let offset = Int(addr & UInt64(pageSize - 1))
        guard let page = pages[pageAddr], offset < page.count else { return 0 }
        return page[offset]
    }
    func read16(_ addr: UInt64) -> UInt16 {
        UInt16(read8(addr)) | (UInt16(read8(addr &+ 1)) << 8)
    }
    func read32(_ addr: UInt64) -> UInt32 {
        UInt32(read16(addr)) | (UInt32(read16(addr &+ 2)) << 16)
    }
    func read64(_ addr: UInt64) -> UInt64 {
        UInt64(read32(addr)) | (UInt64(read32(addr &+ 4)) << 32)
    }
    func write8(_ addr: UInt64, _ value: UInt8) {
        let pageAddr = addr & ~UInt64(pageSize - 1)
        let offset = Int(addr & UInt64(pageSize - 1))
        if pages[pageAddr] == nil {
            guard allocatedBytes + pageSize <= budgetBytes else { return }
            pages[pageAddr] = Data(count: pageSize)
            allocatedBytes += pageSize
        }
        pages[pageAddr]![offset] = value
    }
    func write16(_ addr: UInt64, _ value: UInt16) {
        write8(addr, UInt8(value & 0xFF))
        write8(addr &+ 1, UInt8((value >> 8) & 0xFF))
    }
    func write32(_ addr: UInt64, _ value: UInt32) {
        write16(addr, UInt16(value & 0xFFFF))
        write16(addr &+ 2, UInt16((value >> 16) & 0xFFFF))
    }
    func write64(_ addr: UInt64, _ value: UInt64) {
        write32(addr, UInt32(value & 0xFFFFFFFF))
        write32(addr &+ 4, UInt32((value >> 32) & 0xFFFFFFFF))
    }
    func writeBlock(_ addr: UInt64, _ data: Data) {
        for (i, byte) in data.enumerated() {
            write8(addr &+ UInt64(i), byte)
        }
    }
    func allocate(at addr: UInt64, size: Int) -> Bool {
        let pageStart = addr & ~UInt64(pageSize - 1)
        let pageEnd = (addr &+ UInt64(size) &+ UInt64(pageSize - 1)) & ~UInt64(pageSize - 1)
        var current = pageStart
        while current < pageEnd {
            if pages[current] == nil {
                guard allocatedBytes + pageSize <= budgetBytes else { return false }
                pages[current] = Data(count: pageSize)
                allocatedBytes += pageSize
            }
            current &+= UInt64(pageSize)
        }
        return true
    }
}

// MARK: - Execution Event
enum ExecutionEvent {
    case log(String)
    case fault(String)
    case stateChange(InstanceStatus)
    case framebufferUpdate
}

// MARK: - Syscall Handler
protocol SyscallHandler: AnyObject {
    func handleSyscall(number: UInt64, engine: InterpreterEngine)
}

// MARK: - Interpreter Engine
final class InterpreterEngine {
    var regs = RegisterFile()
    let memory: VirtualMemory
    private(set) var halted = false
    var traceLogging = false
    var syscallHandler: SyscallHandler?
    private(set) var instructionsExecuted: Int64 = 0
    private let logger = Logger(subsystem: "WinMacrunner", category: "Interpreter")
    private var eventContinuation: AsyncStream<ExecutionEvent>.Continuation?
    private(set) var eventStream: AsyncStream<ExecutionEvent>!

    init(memoryBudgetMB: Int) {
        self.memory = VirtualMemory(budgetMB: memoryBudgetMB)
        self.eventStream = AsyncStream { [weak self] continuation in
            self?.eventContinuation = continuation
        }
    }

    func emit(_ event: ExecutionEvent) {
        eventContinuation?.yield(event)
    }

    // MARK: - Main Execution Loop
    func run(entryPoint: UInt64, stackPointer: UInt64) {
        regs.rip = entryPoint
        regs.rsp = stackPointer
        halted = false
        emit(.stateChange(.running))
        emit(.log("Execution started at 0x\(String(entryPoint, radix: 16))"))

        while !halted {
            let result = executeOneInstruction()
            instructionsExecuted += 1
            if !result {
                break
            }
            // Yield every 10000 instructions to avoid blocking
            if instructionsExecuted % 10000 == 0 {
                Thread.sleep(forTimeInterval: 0.0001)
            }
        }
        emit(.stateChange(.stopped))
    }

    func halt() { halted = true }

    // MARK: - Instruction Fetch & Decode
    private func executeOneInstruction() -> Bool {
        let ip = regs.rip
        var hasREX = false
        var rexW = false
        var rexR = false
        var rexB = false
        var offset: UInt64 = 0

        // Check for REX prefix (0x40-0x4F)
        let firstByte = memory.read8(ip)
        if firstByte >= 0x40 && firstByte <= 0x4F {
            hasREX = true
            rexW = (firstByte & 0x08) != 0
            rexR = (firstByte & 0x04) != 0
            _ = (firstByte & 0x02) != 0  // rexX
            rexB = (firstByte & 0x01) != 0
            offset = 1
        }
        _ = hasREX

        let opcode = memory.read8(ip &+ offset)
        offset += 1

        switch opcode {
        // NOP
        case 0x90:
            regs.rip = ip &+ offset
            return true

        // MOV r/m64, imm32 (sign-extended) - C7 /0
        case 0xC7:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let imm = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
            let value = rexW ? UInt64(bitPattern: Int64(imm)) : UInt64(UInt32(bitPattern: imm))
            writeRM(rm, value: value, modrm: modrm)
            regs.rip = ip &+ offset
            return true

        // MOV r64, imm64 (B8+rd)
        case 0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF:
            let reg = Int(opcode - 0xB8) + (rexB ? 8 : 0)
            if rexW {
                let imm = memory.read64(ip &+ offset); offset += 8
                regs.setGPR(reg, imm)
            } else {
                let imm = UInt64(memory.read32(ip &+ offset)); offset += 4
                regs.setGPR(reg, imm)
            }
            regs.rip = ip &+ offset
            return true

        // MOV r/m, r (89)
        case 0x89:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            writeRM(rm, value: regs.getGPR(reg), modrm: modrm)
            regs.rip = ip &+ offset
            return true

        // MOV r, r/m (8B)
        case 0x8B:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let value = readRM(rm, modrm: modrm, is64: rexW)
            regs.setGPR(reg, value)
            regs.rip = ip &+ offset
            return true

        // PUSH r64 (50+rd)
        case 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57:
            let reg = Int(opcode - 0x50) + (rexB ? 8 : 0)
            pushStack(regs.getGPR(reg))
            regs.rip = ip &+ offset
            return true

        // POP r64 (58+rd)
        case 0x58, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F:
            let reg = Int(opcode - 0x58) + (rexB ? 8 : 0)
            regs.setGPR(reg, popStack())
            regs.rip = ip &+ offset
            return true

        // ADD r/m, r (01)
        case 0x01:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let a = readRM(rm, modrm: modrm, is64: rexW)
            let b = regs.getGPR(reg)
            let result = a &+ b
            writeRM(rm, value: result, modrm: modrm)
            updateFlags(result: result, a: a, b: b, isAdd: true, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // ADD r, r/m (03)
        case 0x03:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let a = regs.getGPR(reg)
            let b = readRM(rm, modrm: modrm, is64: rexW)
            let result = a &+ b
            regs.setGPR(reg, result)
            updateFlags(result: result, a: a, b: b, isAdd: true, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // SUB r/m, r (29)
        case 0x29:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let a = readRM(rm, modrm: modrm, is64: rexW)
            let b = regs.getGPR(reg)
            let result = a &- b
            writeRM(rm, value: result, modrm: modrm)
            updateFlags(result: result, a: a, b: b, isAdd: false, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // SUB r, r/m (2B)
        case 0x2B:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let a = regs.getGPR(reg)
            let b = readRM(rm, modrm: modrm, is64: rexW)
            let result = a &- b
            regs.setGPR(reg, result)
            updateFlags(result: result, a: a, b: b, isAdd: false, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // AND r/m, r (21)
        case 0x21:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let result = readRM(rm, modrm: modrm, is64: rexW) & regs.getGPR(reg)
            writeRM(rm, value: result, modrm: modrm)
            updateLogicFlags(result: result, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // OR r/m, r (09)
        case 0x09:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let result = readRM(rm, modrm: modrm, is64: rexW) | regs.getGPR(reg)
            writeRM(rm, value: result, modrm: modrm)
            updateLogicFlags(result: result, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // XOR r/m, r (31)
        case 0x31:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let result = readRM(rm, modrm: modrm, is64: rexW) ^ regs.getGPR(reg)
            writeRM(rm, value: result, modrm: modrm)
            updateLogicFlags(result: result, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // CMP r/m, r (39)
        case 0x39:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let a = readRM(rm, modrm: modrm, is64: rexW)
            let b = regs.getGPR(reg)
            let result = a &- b
            updateFlags(result: result, a: a, b: b, isAdd: false, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // CMP r, r/m (3B)
        case 0x3B:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let a = regs.getGPR(reg)
            let b = readRM(rm, modrm: modrm, is64: rexW)
            let result = a &- b
            updateFlags(result: result, a: a, b: b, isAdd: false, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // JMP rel8 (EB)
        case 0xEB:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            return true

        // JMP rel32 (E9)
        case 0xE9:
            let rel = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
            regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            return true

        // JE/JZ rel8 (74)
        case 0x74:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if regs.zeroFlag {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JNE/JNZ rel8 (75)
        case 0x75:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if !regs.zeroFlag {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JG rel8 (7F)
        case 0x7F:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if !regs.zeroFlag && (regs.signFlag == regs.overflowFlag) {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JL rel8 (7C)
        case 0x7C:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if regs.signFlag != regs.overflowFlag {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JGE rel8 (7D)
        case 0x7D:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if regs.signFlag == regs.overflowFlag {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JLE rel8 (7E)
        case 0x7E:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if regs.zeroFlag || (regs.signFlag != regs.overflowFlag) {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JB/JC rel8 (72)
        case 0x72:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if regs.carryFlag {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // JAE/JNC rel8 (73)
        case 0x73:
            let rel = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            if !regs.carryFlag {
                regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel))
            } else {
                regs.rip = ip &+ offset
            }
            return true

        // CALL rel32 (E8)
        case 0xE8:
            let rel = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
            let returnAddr = ip &+ offset
            pushStack(returnAddr)
            regs.rip = returnAddr &+ UInt64(bitPattern: Int64(rel))
            return true

        // RET (C3)
        case 0xC3:
            regs.rip = popStack()
            return true

        // INT imm8 (CD)
        case 0xCD:
            let intNum = memory.read8(ip &+ offset); offset += 1
            if intNum == 0x80 {
                // Linux syscall convention: syscall number in rax
                syscallHandler?.handleSyscall(number: regs.rax, engine: self)
            }
            regs.rip = ip &+ offset
            return true

        // SYSCALL (0F 05)
        case 0x0F:
            let secondByte = memory.read8(ip &+ offset); offset += 1
            if secondByte == 0x05 {
                // SYSCALL: number in rax
                syscallHandler?.handleSyscall(number: regs.rax, engine: self)
                regs.rip = ip &+ offset
                return true
            }
            // Two-byte conditional jumps (0F 8x)
            switch secondByte {
            case 0x84: // JE rel32
                let rel = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
                if regs.zeroFlag { regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel)) } else { regs.rip = ip &+ offset }
                return true
            case 0x85: // JNE rel32
                let rel = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
                if !regs.zeroFlag { regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel)) } else { regs.rip = ip &+ offset }
                return true
            case 0x8F: // JG rel32
                let rel = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
                if !regs.zeroFlag && (regs.signFlag == regs.overflowFlag) { regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel)) } else { regs.rip = ip &+ offset }
                return true
            case 0x8C: // JL rel32
                let rel = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
                if regs.signFlag != regs.overflowFlag { regs.rip = ip &+ offset &+ UInt64(bitPattern: Int64(rel)) } else { regs.rip = ip &+ offset }
                return true
            default:
                emit(.fault("Unimplemented two-byte opcode 0F \(String(format: "%02X", secondByte)) at 0x\(String(ip, radix: 16))"))
                halted = true
                return false
            }

        // ADD/OR/AND/SUB/XOR/CMP r/m, imm32 (81 /r)
        case 0x81:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let ext = (modrm >> 3) & 7
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let imm = rexW ? UInt64(bitPattern: Int64(Int32(bitPattern: memory.read32(ip &+ offset)))) : UInt64(memory.read32(ip &+ offset))
            offset += 4
            let a = readRM(rm, modrm: modrm, is64: rexW)
            switch ext {
            case 0: // ADD
                let r = a &+ imm; writeRM(rm, value: r, modrm: modrm); updateFlags(result: r, a: a, b: imm, isAdd: true, is64: rexW)
            case 1: // OR
                let r = a | imm; writeRM(rm, value: r, modrm: modrm); updateLogicFlags(result: r, is64: rexW)
            case 4: // AND
                let r = a & imm; writeRM(rm, value: r, modrm: modrm); updateLogicFlags(result: r, is64: rexW)
            case 5: // SUB
                let r = a &- imm; writeRM(rm, value: r, modrm: modrm); updateFlags(result: r, a: a, b: imm, isAdd: false, is64: rexW)
            case 6: // XOR
                let r = a ^ imm; writeRM(rm, value: r, modrm: modrm); updateLogicFlags(result: r, is64: rexW)
            case 7: // CMP
                let r = a &- imm; updateFlags(result: r, a: a, b: imm, isAdd: false, is64: rexW)
            default:
                emit(.fault("Unimplemented 81 extension /\(ext) at 0x\(String(ip, radix: 16))"))
                halted = true; return false
            }
            regs.rip = ip &+ offset
            return true

        // ADD/SUB/etc r/m, imm8 (83 /r)
        case 0x83:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let ext = (modrm >> 3) & 7
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let immByte = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            let imm = rexW ? UInt64(bitPattern: Int64(immByte)) : UInt64(UInt32(bitPattern: Int32(immByte)))
            let a = readRM(rm, modrm: modrm, is64: rexW)
            switch ext {
            case 0: let r = a &+ imm; writeRM(rm, value: r, modrm: modrm); updateFlags(result: r, a: a, b: imm, isAdd: true, is64: rexW)
            case 5: let r = a &- imm; writeRM(rm, value: r, modrm: modrm); updateFlags(result: r, a: a, b: imm, isAdd: false, is64: rexW)
            case 7: let r = a &- imm; updateFlags(result: r, a: a, b: imm, isAdd: false, is64: rexW)
            case 4: let r = a & imm; writeRM(rm, value: r, modrm: modrm); updateLogicFlags(result: r, is64: rexW)
            case 1: let r = a | imm; writeRM(rm, value: r, modrm: modrm); updateLogicFlags(result: r, is64: rexW)
            case 6: let r = a ^ imm; writeRM(rm, value: r, modrm: modrm); updateLogicFlags(result: r, is64: rexW)
            default:
                emit(.fault("Unimplemented 83 extension /\(ext) at 0x\(String(ip, radix: 16))"))
                halted = true; return false
            }
            regs.rip = ip &+ offset
            return true

        // MUL r/m (F7 /4), DIV r/m (F7 /6)
        case 0xF7:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let ext = (modrm >> 3) & 7
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let val = readRM(rm, modrm: modrm, is64: rexW)
            switch ext {
            case 4: // MUL (unsigned)
                if rexW {
                    let (hi, lo) = regs.rax.multipliedFullWidth(by: val)
                    regs.rax = lo; regs.rdx = hi
                } else {
                    let full = UInt64(UInt32(truncatingIfNeeded: regs.rax)) &* UInt64(UInt32(truncatingIfNeeded: val))
                    regs.rax = full & 0xFFFFFFFF; regs.rdx = (full >> 32) & 0xFFFFFFFF
                }
                regs.rip = ip &+ offset; return true
            case 6: // DIV (unsigned)
                guard val != 0 else {
                    emit(.fault("Division by zero at 0x\(String(ip, radix: 16))"))
                    halted = true; return false
                }
                if rexW {
                    let dividend = (UInt128High64Low64(high: regs.rdx, low: regs.rax))
                    regs.rax = dividend.low / val
                    regs.rdx = dividend.low % val
                } else {
                    let dividend = (UInt64(regs.rdx & 0xFFFFFFFF) << 32) | (regs.rax & 0xFFFFFFFF)
                    regs.rax = dividend / UInt64(UInt32(truncatingIfNeeded: val))
                    regs.rdx = dividend % UInt64(UInt32(truncatingIfNeeded: val))
                }
                regs.rip = ip &+ offset; return true
            case 0: // TEST r/m, imm
                let imm = rexW ? UInt64(bitPattern: Int64(Int32(bitPattern: memory.read32(ip &+ offset)))) : UInt64(memory.read32(ip &+ offset))
                offset += 4
                updateLogicFlags(result: val & imm, is64: rexW)
                regs.rip = ip &+ offset; return true
            default:
                emit(.fault("Unimplemented F7 extension /\(ext) at 0x\(String(ip, radix: 16))"))
                halted = true; return false
            }

        // LEA r, m (8D)
        case 0x8D:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let addr = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            regs.setGPR(reg, addr)
            regs.rip = ip &+ offset
            return true

        // TEST r/m, r (85)
        case 0x85:
            let modrm = memory.read8(ip &+ offset); offset += 1
            let reg = Int((modrm >> 3) & 7) + (rexR ? 8 : 0)
            let rm = decodeRM(modrm: modrm, rexB: rexB, ip: ip, offset: &offset)
            let result = readRM(rm, modrm: modrm, is64: rexW) & regs.getGPR(reg)
            updateLogicFlags(result: result, is64: rexW)
            regs.rip = ip &+ offset
            return true

        // HLT (F4)
        case 0xF4:
            emit(.log("HLT encountered at 0x\(String(ip, radix: 16))"))
            halted = true
            return false

        // XCHG r, rAX (90+rd) already handled by NOP for 90
        // MOV AL, moffs8 (A0)
        case 0xA0:
            let addr = rexW ? memory.read64(ip &+ offset) : UInt64(memory.read32(ip &+ offset))
            offset += rexW ? 8 : 4
            regs.rax = (regs.rax & ~0xFF) | UInt64(memory.read8(addr))
            regs.rip = ip &+ offset
            return true

        // MOV moffs8, AL (A2)
        case 0xA2:
            let addr = rexW ? memory.read64(ip &+ offset) : UInt64(memory.read32(ip &+ offset))
            offset += rexW ? 8 : 4
            memory.write8(addr, UInt8(regs.rax & 0xFF))
            regs.rip = ip &+ offset
            return true

        default:
            let msg = "Unimplemented opcode \(String(format: "%02X", opcode)) at 0x\(String(ip, radix: 16))"
            emit(.fault(msg))
            if traceLogging { logger.error("\(msg)") }
            halted = true
            return false
        }
    }

    // MARK: - ModRM Decoding
    private enum RMOperand {
        case register(Int)
        case memory(UInt64)
    }

    private func decodeRM(modrm: UInt8, rexB: Bool, ip: UInt64, offset: inout UInt64) -> UInt64 {
        let mod = (modrm >> 6) & 3
        var rm = Int(modrm & 7) + (rexB ? 8 : 0)

        if mod == 3 {
            // Register direct — return a sentinel address encoded with register index
            return 0xFFFF_FFFF_0000_0000 | UInt64(rm)
        }

        var addr: UInt64 = 0

        if (modrm & 7) == 4 { // SIB byte
            let sib = memory.read8(ip &+ offset); offset += 1
            let scale = 1 << ((sib >> 6) & 3)
            let index = Int((sib >> 3) & 7) + (rexB ? 0 : 0) // simplified
            let base = Int(sib & 7) + (rexB ? 8 : 0)

            if mod == 0 && (sib & 7) == 5 {
                addr = UInt64(bitPattern: Int64(Int32(bitPattern: memory.read32(ip &+ offset)))); offset += 4
            } else {
                addr = regs.getGPR(base)
            }

            if index != 4 { // RSP index means no index
                addr = addr &+ regs.getGPR(index) &* UInt64(scale)
            }
        } else if mod == 0 && (modrm & 7) == 5 {
            // RIP-relative
            let disp = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
            addr = ip &+ offset &+ UInt64(bitPattern: Int64(disp))
            return addr
        } else {
            addr = regs.getGPR(rm)
        }

        // Displacement
        if mod == 1 {
            let disp = Int8(bitPattern: memory.read8(ip &+ offset)); offset += 1
            addr = addr &+ UInt64(bitPattern: Int64(disp))
        } else if mod == 2 {
            let disp = Int32(bitPattern: memory.read32(ip &+ offset)); offset += 4
            addr = addr &+ UInt64(bitPattern: Int64(disp))
        }

        return addr
    }

    private func readRM(_ addr: UInt64, modrm: UInt8, is64: Bool) -> UInt64 {
        let mod = (modrm >> 6) & 3
        if mod == 3 || addr >= 0xFFFF_FFFF_0000_0000 {
            return regs.getGPR(Int(addr & 0xF))
        }
        return is64 ? memory.read64(addr) : UInt64(memory.read32(addr))
    }

    private func writeRM(_ addr: UInt64, value: UInt64, modrm: UInt8) {
        let mod = (modrm >> 6) & 3
        if mod == 3 || addr >= 0xFFFF_FFFF_0000_0000 {
            regs.setGPR(Int(addr & 0xF), value)
            return
        }
        memory.write64(addr, value)
    }

    // MARK: - Stack
    private func pushStack(_ value: UInt64) {
        regs.rsp = regs.rsp &- 8
        memory.write64(regs.rsp, value)
    }

    private func popStack() -> UInt64 {
        let val = memory.read64(regs.rsp)
        regs.rsp = regs.rsp &+ 8
        return val
    }

    // MARK: - Flags
    private func updateFlags(result: UInt64, a: UInt64, b: UInt64, isAdd: Bool, is64: Bool) {
        let mask: UInt64 = is64 ? UInt64.max : 0xFFFFFFFF
        let maskedResult = result & mask
        regs.zeroFlag = maskedResult == 0
        regs.signFlag = is64 ? (Int64(bitPattern: maskedResult) < 0) : (Int32(bitPattern: UInt32(maskedResult)) < 0)
        if isAdd {
            regs.carryFlag = maskedResult < (a & mask)
            let signA = (a & mask) >> (is64 ? 63 : 31)
            let signB = (b & mask) >> (is64 ? 63 : 31)
            let signR = maskedResult >> (is64 ? 63 : 31)
            regs.overflowFlag = (signA == signB) && (signA != signR)
        } else {
            regs.carryFlag = (a & mask) < (b & mask)
            let signA = (a & mask) >> (is64 ? 63 : 31)
            let signB = (b & mask) >> (is64 ? 63 : 31)
            let signR = maskedResult >> (is64 ? 63 : 31)
            regs.overflowFlag = (signA != signB) && (signR == signB)
        }
    }

    private func updateLogicFlags(result: UInt64, is64: Bool) {
        let mask: UInt64 = is64 ? UInt64.max : 0xFFFFFFFF
        let maskedResult = result & mask
        regs.zeroFlag = maskedResult == 0
        regs.signFlag = is64 ? (Int64(bitPattern: maskedResult) < 0) : (Int32(bitPattern: UInt32(maskedResult)) < 0)
        regs.carryFlag = false
        regs.overflowFlag = false
    }
}

// Helper for 128-bit division approximation
private struct UInt128High64Low64 {
    let high: UInt64
    let low: UInt64
}
