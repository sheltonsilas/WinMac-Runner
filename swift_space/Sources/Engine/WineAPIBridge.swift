import Foundation
import os.log

typealias WinAPIHandler = ([UInt64]) -> UInt64

final class WineAPIBridge {
    static let shared = WineAPIBridge()
    private let logger = Logger(subsystem: "WinMacrunner", category: "WineAPI")
    private(set) var apiTable: [String: [String: WinAPIHandler]] = [:] // dll -> func -> handler
    private(set) var unmappedCalls: [String] = []
    private(set) var lastError: UInt32 = 0
    private var heapBase: UInt64 = 0x10000000
    private var heapOffset: UInt64 = 0
    var reportedVersion = "Windows 10"

    init() { registerAll() }

    private func registerAll() {
        // KERNEL32.DLL
        var k32: [String: WinAPIHandler] = [:]
        k32["GetModuleHandleA"] = { _ in 0x00400000 } // return ImageBase
        k32["GetModuleHandleW"] = { _ in 0x00400000 }
        k32["LoadLibraryA"] = { args in
            self.logger.info("WINE: LoadLibraryA")
            return 0x70000000 // fake module handle
        }
        k32["LoadLibraryW"] = { _ in 0x70000000 }
        k32["GetProcAddress"] = { args in
            self.logger.info("WINE: GetProcAddress")
            return 0 // function not found
        }
        k32["FreeLibrary"] = { _ in 1 }
        k32["VirtualAlloc"] = { [weak self] args in
            guard let self else { return 0 }
            let size = args.count > 1 ? args[1] : 4096
            let addr = self.heapBase + self.heapOffset
            self.heapOffset += (size + 0xFFF) & ~0xFFF
            return addr
        }
        k32["VirtualFree"] = { _ in 1 }
        k32["VirtualProtect"] = { _ in 1 }
        k32["CreateFileA"] = { _ in 0xFFFFFFFF } // INVALID_HANDLE_VALUE (stub)
        k32["CreateFileW"] = { _ in 0xFFFFFFFF }
        k32["ReadFile"] = { _ in 0 }
        k32["WriteFile"] = { _ in 0 }
        k32["CloseHandle"] = { _ in 1 }
        k32["GetLastError"] = { [weak self] _ in UInt64(self?.lastError ?? 0) }
        k32["SetLastError"] = { [weak self] args in self?.lastError = UInt32(args.first ?? 0); return 0 }
        k32["ExitProcess"] = { args in
            self.logger.info("WINE: ExitProcess(\(args.first ?? 0))")
            return 0
        }
        k32["GetCommandLineA"] = { _ in 0 }
        k32["GetCommandLineW"] = { _ in 0 }
        k32["GetEnvironmentVariableA"] = { _ in 0 }
        k32["GetEnvironmentVariableW"] = { _ in 0 }
        k32["GetCurrentProcessId"] = { _ in 1234 }
        k32["GetCurrentThreadId"] = { _ in 5678 }
        k32["CreateThread"] = { _ in
            self.logger.info("WINE: CreateThread (stub - single thread model)")
            return 1 // thread handle
        }
        k32["Sleep"] = { args in
            let ms = args.first ?? 0
            if ms > 0 { Thread.sleep(forTimeInterval: Double(ms) / 1000.0) }
            return 0
        }
        k32["GetTickCount"] = { _ in
            UInt64(ProcessInfo.processInfo.systemUptime * 1000)
        }
        k32["GetTickCount64"] = { _ in
            UInt64(ProcessInfo.processInfo.systemUptime * 1000)
        }
        k32["QueryPerformanceCounter"] = { _ in 1 }
        k32["QueryPerformanceFrequency"] = { _ in 1 }
        k32["GetSystemInfo"] = { _ in 0 }
        k32["GetVersionExA"] = { _ in 1 }
        k32["GetVersionExW"] = { _ in 1 }
        k32["HeapCreate"] = { _ in 0x20000000 }
        k32["HeapAlloc"] = { [weak self] args in
            guard let self else { return 0 }
            let size = args.count > 2 ? args[2] : 256
            let addr = self.heapBase + self.heapOffset
            self.heapOffset += (size + 15) & ~15
            return addr
        }
        k32["HeapFree"] = { _ in 1 }
        k32["HeapDestroy"] = { _ in 1 }
        k32["GetStdHandle"] = { args in
            let which = args.first ?? 0
            return 0xFFFFFFF4 &+ which // STD handles
        }
        k32["SetConsoleCtrlHandler"] = { _ in 1 }
        k32["GetModuleFileNameA"] = { _ in 0 }
        k32["GetModuleFileNameW"] = { _ in 0 }
        k32["GetSystemDirectoryA"] = { _ in 0 }
        k32["GetWindowsDirectoryA"] = { _ in 0 }
        k32["GetTempPathA"] = { _ in 0 }
        k32["InitializeCriticalSection"] = { _ in 0 }
        k32["DeleteCriticalSection"] = { _ in 0 }
        k32["EnterCriticalSection"] = { _ in 0 }
        k32["LeaveCriticalSection"] = { _ in 0 }
        k32["TlsAlloc"] = { _ in 0 }
        k32["TlsSetValue"] = { _ in 1 }
        k32["TlsGetValue"] = { _ in 0 }
        k32["TlsFree"] = { _ in 1 }
        k32["IsDebuggerPresent"] = { _ in 0 }
        k32["OutputDebugStringA"] = { _ in 0 }
        k32["MultiByteToWideChar"] = { _ in 0 }
        k32["WideCharToMultiByte"] = { _ in 0 }
        apiTable["kernel32.dll"] = k32
        apiTable["KERNEL32.dll"] = k32

        // USER32.DLL
        var u32: [String: WinAPIHandler] = [:]
        u32["MessageBoxA"] = { args in
            self.logger.info("WINE: MessageBoxA")
            return 1 // IDOK
        }
        u32["MessageBoxW"] = { _ in 1 }
        u32["CreateWindowExA"] = { _ in
            self.logger.info("WINE: CreateWindowExA")
            return 1 // window handle
        }
        u32["CreateWindowExW"] = { _ in 1 }
        u32["ShowWindow"] = { _ in 1 }
        u32["UpdateWindow"] = { _ in 1 }
        u32["GetMessageA"] = { _ in 0 } // WM_QUIT
        u32["GetMessageW"] = { _ in 0 }
        u32["PeekMessageA"] = { _ in 0 }
        u32["PeekMessageW"] = { _ in 0 }
        u32["TranslateMessage"] = { _ in 0 }
        u32["DispatchMessageA"] = { _ in 0 }
        u32["DispatchMessageW"] = { _ in 0 }
        u32["DefWindowProcA"] = { _ in 0 }
        u32["DefWindowProcW"] = { _ in 0 }
        u32["PostQuitMessage"] = { _ in 0 }
        u32["RegisterClassExA"] = { _ in 1 }
        u32["RegisterClassExW"] = { _ in 1 }
        u32["GetSystemMetrics"] = { args in
            let index = args.first ?? 0
            switch index {
            case 0: return 1024  // SM_CXSCREEN
            case 1: return 768   // SM_CYSCREEN
            case 80: return 1    // SM_CMONITORS
            default: return 0
            }
        }
        u32["GetDC"] = { _ in 1 }
        u32["ReleaseDC"] = { _ in 1 }
        u32["BeginPaint"] = { _ in 1 }
        u32["EndPaint"] = { _ in 1 }
        u32["GetClientRect"] = { _ in 1 }
        u32["InvalidateRect"] = { _ in 1 }
        u32["SetWindowTextA"] = { _ in 1 }
        u32["GetWindowTextA"] = { _ in 0 }
        u32["DestroyWindow"] = { _ in 1 }
        u32["SetTimer"] = { _ in 1 }
        u32["KillTimer"] = { _ in 1 }
        u32["GetCursorPos"] = { _ in 1 }
        u32["SetCursorPos"] = { _ in 1 }
        u32["LoadCursorA"] = { _ in 1 }
        u32["LoadIconA"] = { _ in 1 }
        u32["SendMessageA"] = { _ in 0 }
        u32["PostMessageA"] = { _ in 1 }
        apiTable["user32.dll"] = u32
        apiTable["USER32.dll"] = u32

        // GDI32.DLL
        var gdi: [String: WinAPIHandler] = [:]
        gdi["CreateDCA"] = { _ in 1 }
        gdi["CreateCompatibleDC"] = { _ in 1 }
        gdi["DeleteDC"] = { _ in 1 }
        gdi["GetDeviceCaps"] = { args in
            let index = args.count > 1 ? args[1] : 0
            switch index {
            case 8: return 1024   // HORZRES
            case 10: return 768   // VERTRES
            case 12: return 32    // BITSPIXEL
            case 88: return 96    // LOGPIXELSX
            case 90: return 96    // LOGPIXELSY
            default: return 0
            }
        }
        gdi["CreateSolidBrush"] = { _ in 1 }
        gdi["CreatePen"] = { _ in 1 }
        gdi["SelectObject"] = { _ in 1 }
        gdi["DeleteObject"] = { _ in 1 }
        gdi["Rectangle"] = { _ in 1 }
        gdi["Ellipse"] = { _ in 1 }
        gdi["TextOutA"] = { _ in 1 }
        gdi["TextOutW"] = { _ in 1 }
        gdi["SetBkMode"] = { _ in 1 }
        gdi["SetTextColor"] = { _ in 0 }
        gdi["GetTextExtentPoint32A"] = { _ in 1 }
        gdi["CreateFontIndirectA"] = { _ in 1 }
        gdi["BitBlt"] = { _ in 1 }
        gdi["StretchBlt"] = { _ in 1 }
        gdi["CreateCompatibleBitmap"] = { _ in 1 }
        gdi["GetStockObject"] = { _ in 1 }
        gdi["MoveToEx"] = { _ in 1 }
        gdi["LineTo"] = { _ in 1 }
        gdi["SetPixel"] = { _ in 0 }
        gdi["GetPixel"] = { _ in 0 }
        apiTable["gdi32.dll"] = gdi
        apiTable["GDI32.dll"] = gdi

        // NTDLL.DLL
        var ntdll: [String: WinAPIHandler] = [:]
        ntdll["NtClose"] = { _ in 0 } // STATUS_SUCCESS
        ntdll["NtCreateFile"] = { _ in 0 }
        ntdll["NtReadFile"] = { _ in 0 }
        ntdll["NtWriteFile"] = { _ in 0 }
        ntdll["NtQueryInformationProcess"] = { _ in 0 }
        ntdll["NtQuerySystemInformation"] = { _ in 0 }
        ntdll["RtlInitUnicodeString"] = { _ in 0 }
        ntdll["RtlInitAnsiString"] = { _ in 0 }
        ntdll["RtlNtStatusToDosError"] = { _ in 0 }
        ntdll["NtAllocateVirtualMemory"] = { _ in 0 }
        ntdll["NtFreeVirtualMemory"] = { _ in 0 }
        ntdll["NtProtectVirtualMemory"] = { _ in 0 }
        ntdll["RtlGetVersion"] = { _ in 0 }
        ntdll["NtTerminateProcess"] = { _ in 0 }
        ntdll["NtSetInformationThread"] = { _ in 0 }
        ntdll["RtlEnterCriticalSection"] = { _ in 0 }
        ntdll["RtlLeaveCriticalSection"] = { _ in 0 }
        ntdll["RtlInitializeCriticalSection"] = { _ in 0 }
        ntdll["RtlDeleteCriticalSection"] = { _ in 0 }
        apiTable["ntdll.dll"] = ntdll

        // ADVAPI32.DLL
        var advapi: [String: WinAPIHandler] = [:]
        advapi["RegOpenKeyExA"] = { _ in 0 } // ERROR_SUCCESS
        advapi["RegCloseKey"] = { _ in 0 }
        advapi["RegQueryValueExA"] = { _ in 2 } // ERROR_FILE_NOT_FOUND
        advapi["RegSetValueExA"] = { _ in 0 }
        advapi["RegCreateKeyExA"] = { _ in 0 }
        advapi["RegDeleteKeyA"] = { _ in 0 }
        advapi["RegEnumKeyExA"] = { _ in 259 } // ERROR_NO_MORE_ITEMS
        apiTable["advapi32.dll"] = advapi
        apiTable["ADVAPI32.dll"] = advapi

        // MSVCRT.DLL
        var msvcrt: [String: WinAPIHandler] = [:]
        msvcrt["malloc"] = { [weak self] args in
            guard let self else { return 0 }
            let size = args.first ?? 256
            let addr = self.heapBase + self.heapOffset
            self.heapOffset += (size + 15) & ~15
            return addr
        }
        msvcrt["free"] = { _ in 0 }
        msvcrt["calloc"] = { [weak self] args in
            guard let self else { return 0 }
            let total = (args.first ?? 1) * (args.count > 1 ? args[1] : 1)
            let addr = self.heapBase + self.heapOffset
            self.heapOffset += (total + 15) & ~15
            return addr
        }
        msvcrt["realloc"] = { [weak self] args in
            guard let self else { return 0 }
            let size = args.count > 1 ? args[1] : 256
            let addr = self.heapBase + self.heapOffset
            self.heapOffset += (size + 15) & ~15
            return addr
        }
        msvcrt["printf"] = { _ in 0 }
        msvcrt["puts"] = { _ in 0 }
        msvcrt["exit"] = { _ in 0 }
        msvcrt["_exit"] = { _ in 0 }
        msvcrt["memcpy"] = { _ in 0 }
        msvcrt["memset"] = { _ in 0 }
        msvcrt["strlen"] = { _ in 0 }
        msvcrt["strcpy"] = { _ in 0 }
        apiTable["msvcrt.dll"] = msvcrt
        apiTable["MSVCRT.dll"] = msvcrt

        logger.info("Registered Wine API bridges for \(self.apiTable.count) DLLs")
    }

    func resolve(dll: String, function: String) -> WinAPIHandler? {
        let normalizedDLL = dll.lowercased()
        for (key, funcs) in apiTable {
            if key.lowercased() == normalizedDLL {
                if let handler = funcs[function] {
                    return handler
                }
            }
        }
        logUnmapped("\(dll)!\(function)")
        return nil
    }

    func canResolve(dll: String, function: String) -> Bool {
        resolve(dll: dll, function: function) != nil
    }

    func canResolveDLL(_ dll: String) -> Bool {
        let normalized = dll.lowercased()
        return apiTable.keys.contains { $0.lowercased() == normalized }
    }

    private func logUnmapped(_ call: String) {
        if !unmappedCalls.contains(call) {
            unmappedCalls.append(call)
            logger.warning("Unmapped Win32 API: \(call)")
        }
    }

    var totalAPIs: Int {
        apiTable.values.reduce(0) { $0 + $1.count }
    }
}
