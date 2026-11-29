import Foundation
import os.log

struct ResolvedLibrary {
    var name: String
    var path: String
    var isShimmed: Bool
}

final class DyldStub {
    private let logger = Logger(subsystem: "WinMacrunner", category: "Dyld")
    private let cocoaShim: CocoaAPIShim
    private(set) var loadedLibraries: [ResolvedLibrary] = []
    private(set) var unresolvedLibraries: [String] = []

    // System frameworks that we can shim
    private let shimmedFrameworks: Set<String> = [
        "AppKit", "Foundation", "CoreFoundation", "CoreGraphics",
        "CoreServices", "CoreData", "CoreImage", "CoreText",
        "CoreAnimation", "QuartzCore", "ImageIO", "Security",
        "SystemConfiguration", "IOKit", "DiskArbitration",
        "ApplicationServices", "Carbon", "Cocoa", "libobjc",
        "libSystem", "libSystem.B", "libc++", "libc++abi",
        "libdyld", "libsystem_kernel", "libsystem_c",
        "libsystem_malloc", "libsystem_pthread",
        "libsystem_platform", "libsystem_info",
        "libbsm", "libz", "libxml2", "libsqlite3",
        "Accelerate", "AudioToolbox", "AudioUnit",
        "AVFoundation", "CFNetwork", "ColorSync",
        "CoreAudio", "CoreBluetooth", "CoreLocation",
        "CoreMedia", "CoreMIDI", "CoreML", "CoreMotion",
        "CoreTelephony", "CoreVideo", "CoreWLAN",
        "CryptoTokenKit", "GameController", "GameKit",
        "GLKit", "MapKit", "MediaPlayer", "Metal",
        "MetalKit", "MetalPerformanceShaders",
        "ModelIO", "MultipeerConnectivity", "NaturalLanguage",
        "Network", "OpenGL", "PDFKit", "Photos",
        "SceneKit", "SpriteKit", "StoreKit",
        "SwiftUI", "UIKit", "UniformTypeIdentifiers",
        "UserNotifications", "Vision", "WebKit"
    ]

    init(cocoaShim: CocoaAPIShim) {
        self.cocoaShim = cocoaShim
    }

    // MARK: - Path Resolution
    func resolvePath(_ path: String, executablePath: String, loaderPath: String, rpaths: [String]) -> String {
        var resolved = path

        // @executable_path
        if resolved.hasPrefix("@executable_path/") {
            let relative = String(resolved.dropFirst("@executable_path/".count))
            let execDir = (executablePath as NSString).deletingLastPathComponent
            resolved = (execDir as NSString).appendingPathComponent(relative)
        }

        // @loader_path
        if resolved.hasPrefix("@loader_path/") {
            let relative = String(resolved.dropFirst("@loader_path/".count))
            let loaderDir = (loaderPath as NSString).deletingLastPathComponent
            resolved = (loaderDir as NSString).appendingPathComponent(relative)
        }

        // @rpath
        if resolved.hasPrefix("@rpath/") {
            let relative = String(resolved.dropFirst("@rpath/".count))
            for rpath in rpaths {
                var rpathResolved = rpath
                if rpathResolved.hasPrefix("@executable_path/") {
                    let rel = String(rpathResolved.dropFirst("@executable_path/".count))
                    let execDir = (executablePath as NSString).deletingLastPathComponent
                    rpathResolved = (execDir as NSString).appendingPathComponent(rel)
                }
                let candidate = (rpathResolved as NSString).appendingPathComponent(relative)
                if FileManager.default.fileExists(atPath: candidate) {
                    return candidate
                }
            }
            // Not found on disk — check shimmed frameworks
            let frameworkName = extractFrameworkName(from: relative)
            if shimmedFrameworks.contains(frameworkName) {
                return "@shimmed/\(frameworkName)"
            }
        }

        // /usr/lib/ and /System/Library/Frameworks/ paths -> check if shimmed
        if resolved.hasPrefix("/usr/lib/") || resolved.hasPrefix("/System/Library/") {
            let name = extractFrameworkName(from: resolved)
            if shimmedFrameworks.contains(name) {
                return "@shimmed/\(name)"
            }
        }

        return resolved
    }

    // MARK: - Full Dependency Resolution
    func resolveAll(dylibs: [MachODylib], executablePath: String, rpaths: [String]) -> (resolved: [ResolvedLibrary], unresolved: [String]) {
        loadedLibraries = []
        unresolvedLibraries = []

        for dylib in dylibs {
            let path = resolvePath(dylib.name, executablePath: executablePath, loaderPath: executablePath, rpaths: rpaths)
            let frameworkName = extractFrameworkName(from: dylib.name)

            if path.hasPrefix("@shimmed/") || shimmedFrameworks.contains(frameworkName) {
                loadedLibraries.append(ResolvedLibrary(name: frameworkName, path: path, isShimmed: true))
                logger.info("Resolved (shimmed): \(dylib.name) -> \(frameworkName)")
            } else if FileManager.default.fileExists(atPath: path) {
                loadedLibraries.append(ResolvedLibrary(name: frameworkName, path: path, isShimmed: false))
                logger.info("Resolved (bundled): \(dylib.name) -> \(path)")
            } else {
                unresolvedLibraries.append(dylib.name)
                logger.warning("Unresolved: \(dylib.name)")
            }
        }

        return (loadedLibraries, unresolvedLibraries)
    }

    // MARK: - Helpers
    private func extractFrameworkName(from path: String) -> String {
        let components = path.split(separator: "/")
        // "Foo.framework/Versions/A/Foo" -> "Foo"
        if let fwIdx = components.firstIndex(where: { $0.hasSuffix(".framework") }) {
            return String(components[fwIdx]).replacingOccurrences(of: ".framework", with: "")
        }
        // "/usr/lib/libFoo.dylib" -> "libFoo"
        if let last = components.last {
            return String(last).replacingOccurrences(of: ".dylib", with: "")
                .replacingOccurrences(of: ".tbd", with: "")
        }
        return path
    }
}
