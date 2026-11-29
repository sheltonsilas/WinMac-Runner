import Foundation
import SwiftData
import os.log

@Observable
final class AppInstanceManager {
    static let shared = AppInstanceManager()
    private let logger = Logger(subsystem: "WinMacrunner", category: "InstanceMgr")

    var runningEngines: [UUID: InterpreterEngine] = [:]
    var presentedInstanceID: UUID?
    private var engineThreads: [UUID: Thread] = [:]

    private init() {}

    func launch(app: InstalledApp, settings: UserSettings, context: ModelContext) -> AppInstance? {
        let jitManager = JITManager.shared
        if jitManager.status == .unavailable {
            logger.error("Cannot launch: JIT unavailable and no interpreter")
            return nil
        }

        let mode = jitManager.status == .active ? "JIT" : "Interpreter"
        let memLimit = Int64(settings.perInstanceMemoryMB) * 1024 * 1024

        let instance = AppInstance(app: app, executionMode: mode, memoryLimitBytes: memLimit)
        context.insert(instance)
        app.lastLaunched = Date()
        try? context.save()

        // Create interpreter engine
        let engine = InterpreterEngine(memoryBudgetMB: settings.perInstanceMemoryMB)
        engine.traceLogging = settings.traceLogging
        runningEngines[instance.id] = engine

        // Start execution on background thread
        let thread = Thread {
            self.executeApp(instance: instance, app: app, engine: engine, context: context)
        }
        thread.name = "WinMacrunner-\(app.name)"
        thread.qualityOfService = .userInitiated
        engineThreads[instance.id] = thread
        thread.start()

        logger.info("Launched \(app.name) (\(mode)) instance=\(instance.id)")
        return instance
    }

    private func executeApp(instance: AppInstance, app: InstalledApp, engine: InterpreterEngine, context: ModelContext) {
        do {
            let url = app.executableURL
            let entryPoint: UInt64

            switch app.platform {
            case .macOS:
                let macLayer = MacOSCompatibilityLayer()
                entryPoint = try macLayer.load(url: url, engine: engine)
                instance.status = .running
                try? context.save()
                macLayer.start(engine: engine, entryPoint: entryPoint)
            case .windows:
                let winLayer = WindowsCompatibilityLayer()
                entryPoint = try winLayer.load(url: url, engine: engine)
                instance.status = .running
                try? context.save()
                winLayer.start(engine: engine, entryPoint: entryPoint)
            }

            instance.status = .stopped
            instance.endedAt = Date()
            instance.instructionsExecuted = engine.instructionsExecuted
        } catch {
            instance.status = .crashed
            instance.lastFault = error.localizedDescription
            instance.endedAt = Date()
            logger.error("Instance crashed: \(error.localizedDescription)")
        }
        try? context.save()
        runningEngines.removeValue(forKey: instance.id)
        engineThreads.removeValue(forKey: instance.id)
    }

    func stop(instanceID: UUID, context: ModelContext) {
        if let engine = runningEngines[instanceID] {
            engine.halt()
        }
        let descriptor = FetchDescriptor<AppInstance>(predicate: #Predicate { $0.id == instanceID })
        if let instance = try? context.fetch(descriptor).first {
            instance.status = .stopped
            instance.endedAt = Date()
            try? context.save()
        }
        runningEngines.removeValue(forKey: instanceID)
        engineThreads.removeValue(forKey: instanceID)
        logger.info("Stopped instance \(instanceID)")
    }

    func pause(instanceID: UUID, context: ModelContext) {
        // In a real implementation, we'd suspend the thread
        let descriptor = FetchDescriptor<AppInstance>(predicate: #Predicate { $0.id == instanceID })
        if let instance = try? context.fetch(descriptor).first {
            instance.status = .paused
            try? context.save()
        }
    }

    func resume(instanceID: UUID, context: ModelContext) {
        let descriptor = FetchDescriptor<AppInstance>(predicate: #Predicate { $0.id == instanceID })
        if let instance = try? context.fetch(descriptor).first {
            instance.status = .running
            try? context.save()
        }
    }

    var liveInstanceCount: Int {
        runningEngines.count
    }

    func cleanupStaleInstances(context: ModelContext) {
        let descriptor = FetchDescriptor<AppInstance>()
        guard let all = try? context.fetch(descriptor) else { return }
        for inst in all {
            if inst.status == .loading || inst.status == .running || inst.status == .paused {
                if runningEngines[inst.id] == nil {
                    inst.status = .stopped
                    inst.endedAt = inst.endedAt ?? Date()
                }
            }
            if (inst.status == .stopped || inst.status == .crashed),
               let ended = inst.endedAt,
               Date().timeIntervalSince(ended) > 86400 {
                context.delete(inst)
            }
        }
        try? context.save()
    }
}
