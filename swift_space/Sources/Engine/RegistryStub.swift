import Foundation
import os.log

enum RegistryValueType {
    case string(String)
    case dword(UInt32)
    case binary(Data)
    case multiString([String])
    case expandString(String)
}

final class RegistryNode {
    var name: String
    var values: [String: RegistryValueType] = [:]
    var children: [String: RegistryNode] = [:]
    var parent: RegistryNode?

    init(name: String, parent: RegistryNode? = nil) {
        self.name = name
        self.parent = parent
    }

    func child(named: String) -> RegistryNode? {
        children[named.lowercased()]
    }

    func createChild(named: String) -> RegistryNode {
        let key = named.lowercased()
        if let existing = children[key] { return existing }
        let node = RegistryNode(name: named, parent: self)
        children[key] = node
        return node
    }
}

final class RegistryStub {
    private let logger = Logger(subsystem: "WinMacrunner", category: "Registry")
    private let root = RegistryNode(name: "")
    private(set) var hklm: RegistryNode
    private(set) var hkcu: RegistryNode
    private(set) var hkcr: RegistryNode
    private(set) var hku: RegistryNode
    private(set) var hkcc: RegistryNode
    private var openHandles: [UInt64: RegistryNode] = [:]
    private var nextHandle: UInt64 = 0x80000010

    // Well-known hive handles
    let HKLM_HANDLE: UInt64 = 0x80000002
    let HKCU_HANDLE: UInt64 = 0x80000001
    let HKCR_HANDLE: UInt64 = 0x80000000
    let HKU_HANDLE: UInt64 = 0x80000003
    let HKCC_HANDLE: UInt64 = 0x80000005

    var windowsVersion = "Windows 10"

    init() {
        hklm = root.createChild(named: "HKEY_LOCAL_MACHINE")
        hkcu = root.createChild(named: "HKEY_CURRENT_USER")
        hkcr = root.createChild(named: "HKEY_CLASSES_ROOT")
        hku = root.createChild(named: "HKEY_USERS")
        hkcc = root.createChild(named: "HKEY_CURRENT_CONFIG")

        openHandles[HKLM_HANDLE] = hklm
        openHandles[HKCU_HANDLE] = hkcu
        openHandles[HKCR_HANDLE] = hkcr
        openHandles[HKU_HANDLE] = hku
        openHandles[HKCC_HANDLE] = hkcc

        populateDefaults()
    }

    // MARK: - Default Registry Population
    private func populateDefaults() {
        // Windows version info
        let cv = navigate(hklm, path: "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", create: true)!
        cv.values["ProductName"] = .string(windowsVersion)
        cv.values["CurrentVersion"] = .string("6.3")
        cv.values["CurrentBuild"] = .string("19045")
        cv.values["CurrentBuildNumber"] = .string("19045")
        cv.values["EditionID"] = .string("Professional")
        cv.values["InstallationType"] = .string("Client")
        cv.values["RegisteredOwner"] = .string("User")
        cv.values["SystemRoot"] = .string("C:\\Windows")
        cv.values["CurrentMajorVersionNumber"] = .dword(10)
        cv.values["CurrentMinorVersionNumber"] = .dword(0)
        cv.values["UBR"] = .dword(2006)

        // System info
        let sysInfo = navigate(hklm, path: "SYSTEM\\CurrentControlSet\\Control\\Session Manager\\Environment", create: true)!
        sysInfo.values["OS"] = .string("Windows_NT")
        sysInfo.values["PROCESSOR_ARCHITECTURE"] = .string("AMD64")
        sysInfo.values["NUMBER_OF_PROCESSORS"] = .string("4")
        sysInfo.values["TEMP"] = .string("C:\\Users\\user\\AppData\\Local\\Temp")
        sysInfo.values["TMP"] = .string("C:\\Users\\user\\AppData\\Local\\Temp")
        sysInfo.values["Path"] = .string("C:\\Windows\\system32;C:\\Windows")
        sysInfo.values["ComSpec"] = .string("C:\\Windows\\system32\\cmd.exe")
        sysInfo.values["windir"] = .string("C:\\Windows")

        // User profile
        let profileList = navigate(hklm, path: "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\ProfileList", create: true)!
        profileList.values["ProfilesDirectory"] = .expandString("%SystemDrive%\\Users")
        profileList.values["Default"] = .expandString("%SystemDrive%\\Users\\Default")

        // Current user
        let env = navigate(hkcu, path: "Environment", create: true)!
        env.values["TEMP"] = .expandString("%USERPROFILE%\\AppData\\Local\\Temp")
        env.values["TMP"] = .expandString("%USERPROFILE%\\AppData\\Local\\Temp")

        let vol = navigate(hkcu, path: "Volatile Environment", create: true)!
        vol.values["USERPROFILE"] = .string("C:\\Users\\user")
        vol.values["HOMEPATH"] = .string("\\Users\\user")
        vol.values["HOMEDRIVE"] = .string("C:")
        vol.values["APPDATA"] = .string("C:\\Users\\user\\AppData\\Roaming")
        vol.values["LOCALAPPDATA"] = .string("C:\\Users\\user\\AppData\\Local")

        // Font substitutes
        let fonts = navigate(hklm, path: "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\FontSubstitutes", create: true)!
        fonts.values["MS Shell Dlg"] = .string("Microsoft Sans Serif")
        fonts.values["MS Shell Dlg 2"] = .string("Tahoma")

        logger.info("Registry populated with defaults")
    }

    // MARK: - Navigation
    private func navigate(_ root: RegistryNode, path: String, create: Bool = false) -> RegistryNode? {
        let parts = path.split(separator: "\\").map(String.init)
        var current = root
        for part in parts {
            if let child = current.child(named: part) {
                current = child
            } else if create {
                current = current.createChild(named: part)
            } else {
                return nil
            }
        }
        return current
    }

    // MARK: - Registry API
    func regOpenKeyEx(hKey: UInt64, subKey: String) -> (error: UInt32, handle: UInt64) {
        guard let root = openHandles[hKey] else { return (2, 0) } // ERROR_FILE_NOT_FOUND
        guard let node = navigate(root, path: subKey) else { return (2, 0) }
        let handle = nextHandle
        nextHandle += 1
        openHandles[handle] = node
        logger.info("RegOpenKeyEx: \(subKey) -> handle 0x\(String(handle, radix: 16))")
        return (0, handle)
    }

    func regCloseKey(hKey: UInt64) -> UInt32 {
        if hKey >= 0x80000010 { openHandles.removeValue(forKey: hKey) }
        return 0
    }

    func regQueryValueEx(hKey: UInt64, valueName: String) -> (error: UInt32, value: RegistryValueType?) {
        guard let node = openHandles[hKey] else { return (2, nil) }
        guard let value = node.values[valueName] else { return (2, nil) }
        return (0, value)
    }

    func regSetValueEx(hKey: UInt64, valueName: String, value: RegistryValueType) -> UInt32 {
        guard let node = openHandles[hKey] else { return 2 }
        node.values[valueName] = value
        return 0
    }

    func regCreateKeyEx(hKey: UInt64, subKey: String) -> (error: UInt32, handle: UInt64) {
        guard let root = openHandles[hKey] else { return (2, 0) }
        guard let node = navigate(root, path: subKey, create: true) else { return (2, 0) }
        let handle = nextHandle
        nextHandle += 1
        openHandles[handle] = node
        return (0, handle)
    }

    func regDeleteKey(hKey: UInt64, subKey: String) -> UInt32 {
        guard let root = openHandles[hKey] else { return 2 }
        let parts = subKey.split(separator: "\\").map(String.init)
        guard parts.count > 0 else { return 2 }
        let parentPath = parts.dropLast().joined(separator: "\\")
        let keyName = parts.last!
        let parent = parentPath.isEmpty ? root : (navigate(root, path: parentPath) ?? root)
        parent.children.removeValue(forKey: keyName.lowercased())
        return 0
    }

    func regEnumKeyEx(hKey: UInt64, index: Int) -> (error: UInt32, name: String?) {
        guard let node = openHandles[hKey] else { return (2, nil) }
        let keys = Array(node.children.values)
        guard index < keys.count else { return (259, nil) } // ERROR_NO_MORE_ITEMS
        return (0, keys[index].name)
    }

    // MARK: - Persistence
    func saveToJSON(url: URL) {
        let dict = serializeNode(root)
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted) {
            try? data.write(to: url)
            logger.info("Registry saved to \(url.lastPathComponent)")
        }
    }

    func loadFromJSON(url: URL) {
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        deserializeNode(root, from: dict)
        logger.info("Registry loaded from \(url.lastPathComponent)")
    }

    private func serializeNode(_ node: RegistryNode) -> [String: Any] {
        var dict: [String: Any] = [:]
        var vals: [String: String] = [:]
        for (k, v) in node.values {
            switch v {
            case .string(let s): vals[k] = s
            case .dword(let d): vals[k] = "dword:\(d)"
            case .expandString(let s): vals[k] = "expand:\(s)"
            default: break
            }
        }
        if !vals.isEmpty { dict["_values"] = vals }
        for (k, child) in node.children {
            dict[k] = serializeNode(child)
        }
        return dict
    }

    private func deserializeNode(_ node: RegistryNode, from dict: [String: Any]) {
        if let vals = dict["_values"] as? [String: String] {
            for (k, v) in vals {
                if v.hasPrefix("dword:") {
                    node.values[k] = .dword(UInt32(v.dropFirst(6)) ?? 0)
                } else if v.hasPrefix("expand:") {
                    node.values[k] = .expandString(String(v.dropFirst(7)))
                } else {
                    node.values[k] = .string(v)
                }
            }
        }
        for (k, v) in dict where k != "_values" {
            if let childDict = v as? [String: Any] {
                let child = node.createChild(named: k)
                deserializeNode(child, from: childDict)
            }
        }
    }
}
