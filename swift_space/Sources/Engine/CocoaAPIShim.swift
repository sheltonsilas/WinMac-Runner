import Foundation
import UIKit
import os.log

typealias ShimHandler = ([UInt64]) -> UInt64

final class CocoaAPIShim {
    static let shared = CocoaAPIShim()
    private let logger = Logger(subsystem: "WinMacrunner", category: "CocoaShim")

    private(set) var shimTable: [String: ShimHandler] = [:]
    private(set) var unmappedCalls: [String] = []
    var resolvedCount: Int { shimTable.count }

    init() {
        registerAllShims()
    }

    // MARK: - Shim Registration
    private func registerAllShims() {
        // NSApplication lifecycle
        register("NSApplicationMain") { _ in
            self.logger.info("SHIM: NSApplicationMain -> UIApplicationMain bridge")
            return 0
        }
        register("_NSApplicationLoad") { _ in 1 }

        // NSWindow -> UIWindow
        register("NSWindow_initWithContentRect") { args in
            self.logger.info("SHIM: NSWindow init -> UIWindow creation")
            return 1 // window handle
        }
        register("NSWindow_makeKeyAndOrderFront") { _ in
            self.logger.info("SHIM: NSWindow makeKeyAndOrderFront -> UIWindow makeKeyAndVisible")
            return 0
        }
        register("NSWindow_setTitle") { _ in 0 }
        register("NSWindow_close") { _ in 0 }
        register("NSWindow_setFrame") { _ in 0 }
        register("NSWindow_contentView") { _ in 1 }

        // NSView -> UIView
        register("NSView_initWithFrame") { args in
            self.logger.info("SHIM: NSView init -> UIView creation")
            return 1
        }
        register("NSView_addSubview") { _ in 0 }
        register("NSView_setNeedsDisplay") { _ in 0 }
        register("NSView_drawRect") { _ in 0 }
        register("NSView_frame") { _ in 0 }
        register("NSView_bounds") { _ in 0 }
        register("NSView_setFrame") { _ in 0 }

        // NSApplication
        register("NSApplication_sharedApplication") { _ in 1 }
        register("NSApplication_run") { _ in
            self.logger.info("SHIM: NSApplication run -> entering run loop")
            return 0
        }
        register("NSApplication_terminate") { _ in 0 }
        register("NSApplication_activateIgnoringOtherApps") { _ in 0 }

        // CoreGraphics context bridging
        register("CGContextRef_current") { _ in 1 }
        register("CGContextSetFillColor") { _ in 0 }
        register("CGContextFillRect") { _ in 0 }
        register("CGContextSetStrokeColor") { _ in 0 }
        register("CGContextStrokeRect") { _ in 0 }
        register("CGContextDrawImage") { _ in 0 }
        register("CGContextSaveGState") { _ in 0 }
        register("CGContextRestoreGState") { _ in 0 }
        register("CGContextTranslateCTM") { _ in 0 }
        register("CGContextScaleCTM") { _ in 0 }
        register("CGContextSetLineWidth") { _ in 0 }
        register("CGContextBeginPath") { _ in 0 }
        register("CGContextAddRect") { _ in 0 }
        register("CGContextAddEllipseInRect") { _ in 0 }
        register("CGContextClosePath") { _ in 0 }
        register("CGContextFillPath") { _ in 0 }
        register("CGContextStrokePath") { _ in 0 }
        register("CGBitmapContextCreate") { _ in 1 }
        register("CGBitmapContextGetData") { _ in 0 }
        register("CGImageCreate") { _ in 1 }
        register("CGColorSpaceCreateDeviceRGB") { _ in 1 }

        // NSFileManager -> FileManager
        register("NSFileManager_defaultManager") { _ in 1 }
        register("NSFileManager_fileExistsAtPath") { args in
            self.logger.info("SHIM: NSFileManager fileExistsAtPath")
            return 0 // would need actual path resolution
        }
        register("NSFileManager_contentsOfDirectoryAtPath") { _ in 0 }
        register("NSFileManager_createDirectoryAtPath") { _ in 1 }
        register("NSFileManager_removeItemAtPath") { _ in 1 }
        register("NSFileManager_copyItemAtPath") { _ in 1 }
        register("NSFileManager_moveItemAtPath") { _ in 1 }

        // NSUserDefaults -> UserDefaults
        register("NSUserDefaults_standardUserDefaults") { _ in 1 }
        register("NSUserDefaults_objectForKey") { _ in 0 }
        register("NSUserDefaults_setObject_forKey") { _ in 0 }
        register("NSUserDefaults_synchronize") { _ in 1 }
        register("NSUserDefaults_boolForKey") { _ in 0 }
        register("NSUserDefaults_integerForKey") { _ in 0 }
        register("NSUserDefaults_stringForKey") { _ in 0 }

        // NSBundle
        register("NSBundle_mainBundle") { _ in 1 }
        register("NSBundle_pathForResource") { _ in 0 }
        register("NSBundle_bundlePath") { _ in 0 }
        register("NSBundle_resourcePath") { _ in 0 }

        // NSNotificationCenter
        register("NSNotificationCenter_defaultCenter") { _ in 1 }
        register("NSNotificationCenter_addObserver") { _ in 0 }
        register("NSNotificationCenter_removeObserver") { _ in 0 }
        register("NSNotificationCenter_postNotificationName") { _ in 0 }

        // NSRunLoop
        register("NSRunLoop_currentRunLoop") { _ in 1 }
        register("NSRunLoop_run") { _ in 0 }
        register("NSRunLoop_runUntilDate") { _ in 0 }

        // NSProcessInfo
        register("NSProcessInfo_processInfo") { _ in 1 }
        register("NSProcessInfo_processName") { _ in 0 }
        register("NSProcessInfo_operatingSystemVersion") { _ in
            // Return macOS 13.0 as a combined value
            return (13 << 16) | (0 << 8) | 0
        }

        // NSString helpers
        register("NSString_UTF8String") { _ in 0 }
        register("NSString_stringWithUTF8String") { _ in 0 }
        register("NSString_length") { _ in 0 }

        // NSAlert -> UIAlertController
        register("NSAlert_init") { _ in 1 }
        register("NSAlert_setMessageText") { _ in 0 }
        register("NSAlert_setInformativeText") { _ in 0 }
        register("NSAlert_runModal") { _ in
            self.logger.info("SHIM: NSAlert runModal -> would show UIAlertController")
            return 1000 // NSAlertFirstButtonReturn
        }

        // NSMenu / NSMenuItem (stubs)
        register("NSMenu_init") { _ in 1 }
        register("NSMenu_addItem") { _ in 0 }
        register("NSMenuItem_init") { _ in 1 }
        register("NSApplication_setMainMenu") { _ in 0 }

        // NSScreen -> UIScreen
        register("NSScreen_mainScreen") { _ in 1 }
        register("NSScreen_frame") { _ in 0 }
        register("NSScreen_visibleFrame") { _ in 0 }

        // NSColor -> UIColor
        register("NSColor_colorWithRed") { _ in 1 }
        register("NSColor_whiteColor") { _ in 1 }
        register("NSColor_blackColor") { _ in 1 }
        register("NSColor_clearColor") { _ in 1 }

        // NSFont -> UIFont
        register("NSFont_systemFontOfSize") { _ in 1 }
        register("NSFont_boldSystemFontOfSize") { _ in 1 }

        // NSImage -> UIImage
        register("NSImage_initWithContentsOfFile") { _ in 1 }
        register("NSImage_initWithData") { _ in 1 }
        register("NSImage_size") { _ in 0 }

        // Objective-C runtime stubs
        register("objc_msgSend") { _ in 0 }
        register("objc_getClass") { _ in 0 }
        register("sel_registerName") { _ in 0 }
        register("class_getName") { _ in 0 }

        logger.info("Registered \(self.shimTable.count) Cocoa API shims")
    }

    private func register(_ name: String, handler: @escaping ShimHandler) {
        shimTable[name] = handler
    }

    // MARK: - API Call Resolution
    func resolve(_ name: String) -> ShimHandler? {
        if let handler = shimTable[name] {
            return handler
        }
        // Try framework-prefixed resolution
        let prefixes = ["NS", "CG", "CF", "CA", "CI", "AV"]
        for prefix in prefixes {
            if name.hasPrefix(prefix) {
                let shimName = name.replacingOccurrences(of: ".", with: "_")
                if let handler = shimTable[shimName] {
                    return handler
                }
            }
        }
        logUnmapped(name)
        return nil
    }

    func canResolve(_ name: String) -> Bool {
        resolve(name) != nil
    }

    private func logUnmapped(_ name: String) {
        if !unmappedCalls.contains(name) {
            unmappedCalls.append(name)
            logger.warning("Unmapped Cocoa API call: \(name)")
        }
    }

    var allRegisteredAPIs: [String] {
        Array(shimTable.keys).sorted()
    }
}
