//
//  AIConfiguration.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/10/28.
//

import Foundation
import FoundationModels

enum AIBackend: String, CaseIterable, Sendable {
    case apple, openAI, openRouter, bailian, deepSeek

    var defaultModel: String {
        switch self {
        case .apple: ""
        case .openAI: "gpt-6-luna"
        case .openRouter: "openai/gpt-6-luna"
        case .bailian: "qwen3.8-flash"
        case .deepSeek: "deepseek-flash"
        }
    }

    /// Product names, shown as they are in every language.
    var displayName: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .openAI: "OpenAI"
        case .openRouter: "OpenRouter"
        case .bailian: "Bailian"
        case .deepSeek: "DeepSeek"
        }
    }

    var isProvider: Bool { self != .apple }

    var providerURL: URL? {
        switch self {
        case .apple: nil
        case .openAI: URL(string: "https://api.openai.com/v1")!
        case .openRouter: URL(string: "https://openrouter.ai/api/v1")!
        case .bailian: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1")!
        case .deepSeek: URL(string: "https://api.deepseek.com/v1")!
        }
    }

    /// Check batches in flight at once: parallel requests save time, not tokens.
    ///
    /// The on-device model runs one response at a time, so Apple stays sequential.
    var maximumConcurrentBatches: Int { isProvider ? 8 : 1 }

    /// Models scored with reasoning off against the Describe a Category benchmark.
    var suggestedModels: [AISuggestedModel] {
        switch self {
        case .apple: []
        case .openAI, .openRouter: [AISuggestedModel(id: defaultModel, name: "GPT-6 Luna")]
        case .bailian:
            [
                AISuggestedModel(id: defaultModel, name: "Qwen 3.8 Flash"),
                AISuggestedModel(id: "deepseek-v4.1-flash", name: "DeepSeek V4.1 Flash")
            ]
        case .deepSeek: [AISuggestedModel(id: defaultModel, name: "DeepSeek Flash")]
        }
    }
}

extension Notification.Name {
    /// Posted on the main thread when the Smart Features backend, a key, or a model changes.
    ///
    /// The object is the posting ``AISettingsModel``. A key or model change puts its backend under
    /// ``AIBackend/changedBackendKey`` in the user info.
    static let aiConfigurationDidChange = Notification.Name("AIConfigurationDidChange")
}

extension AIBackend {
    static let changedBackendKey = "backend"
}

struct AISuggestedModel: Hashable, Sendable {
    let id: String
    let name: String
}

/// Provider reasoning effort.
///
/// Off by default: library tasks are simple classification, and reasoning tokens count
/// against the response cap. The other levels stay available for tasks that need them.
enum AIReasoning: String, CaseIterable, Sendable {
    case off, low, medium, high
}

/// Device-local choices.
///
/// Secrets never belong in these defaults.
struct AIConfiguration {
    let defaults: UserDefaults

    /// The app's defaults, or a fixture launch's own suite, so a fixture never changes real choices.
    @MainActor static var appDefaults: UserDefaults {
        #if DEBUG || LIBRARY_FIXTURES
            if let fixture = LibraryFixture.active { return fixture.defaults }
        #endif
        return .standard
    }

    func model(for backend: AIBackend) -> String {
        guard backend.isProvider else { return backend.defaultModel }
        let value = defaults.string(forKey: "ai.model.\(backend.rawValue)")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.flatMap { $0.isEmpty ? nil : $0 } ?? backend.defaultModel
    }

    func setModel(_ model: String, for backend: AIBackend) {
        guard backend.isProvider else { return }
        defaults.set(model.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "ai.model.\(backend.rawValue)")
    }

    var selectedBackend: AIBackend? {
        get { defaults.string(forKey: "ai.backend").flatMap(AIBackend.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: "ai.backend") }
    }

    func resolvedBackend(availability: AIAvailability) -> AIBackend? {
        if let selectedBackend, availability.isUsable(selectedBackend) { return selectedBackend }
        return AIBackend.allCases.first(where: availability.isUsable)
    }

    /// The backend Smart Features use on this device now, or `nil` when none can work.
    @MainActor static func currentBackend(
        defaults: UserDefaults = appDefaults, keys: AIProviderKeyStorage = AIProviderKeyStorage()
    ) -> AIBackend? {
        AIConfiguration(defaults: defaults).resolvedBackend(availability: AIAvailability(keys: keys))
    }
}

struct AIAvailability {
    enum UnavailableReason: Equatable {
        case apple(SystemLanguageModel.Availability.UnavailableReason)
        /// The device, system, and language meet Apple's requirements, but the mainland
        /// China rollout does not offer the on-device model here. The system reports this
        /// as `deviceNotEligible`, the same answer an unsupported device gives.
        case appleRegionUnavailable
        case requiresOS27
        case missingKey
    }

    let apple: SystemLanguageModel.Availability
    let supportsProviders: Bool
    let keyedProviders: Set<AIBackend>
    /// True only when `deviceNotEligible` is explained by the mainland China rollout.
    let appleRegionBlocked: Bool

    init(keys: AIProviderKeyStorage) {
        let apple = SystemLanguageModel.default.availability
        self.apple = apple
        if #available(iOS 27.0, macOS 27.0, *) { supportsProviders = true } else { supportsProviders = false }
        keyedProviders = Set(AIBackend.allCases.filter { $0.isProvider && keys.key(for: $0) != nil })
        appleRegionBlocked = Self.appleRegionBlocks(apple)
    }

    init(
        apple: SystemLanguageModel.Availability, supportsProviders: Bool, keyedProviders: Set<AIBackend>,
        appleRegionBlocked: Bool = false
    ) {
        self.apple = apple
        self.supportsProviders = supportsProviders
        self.keyedProviders = keyedProviders
        self.appleRegionBlocked = appleRegionBlocked
    }

    func reason(for backend: AIBackend) -> UnavailableReason? {
        if backend == .apple {
            if case .unavailable(let reason) = apple {
                if reason == .deviceNotEligible, appleRegionBlocked { return .appleRegionUnavailable }
                return .apple(reason)
            }
            return nil
        }
        if !supportsProviders { return .requiresOS27 }
        return keyedProviders.contains(backend) ? nil : .missingKey
    }

    func isUsable(_ backend: AIBackend) -> Bool { reason(for: backend) == nil }
}

extension AIAvailability {
    /// Whether a `deviceNotEligible` answer comes from the mainland China rollout rather than
    /// unsupported hardware. The system reports both as `deviceNotEligible` and exposes neither
    /// the sales region nor the Apple Account country, so this uses the closest public signals:
    ///
    /// - Region: the device's region is mainland China. A device set to another region keeps
    ///   the generic "Not available on this device".
    /// - Hardware: Apple silicon on the Mac; at least 8 GB of memory on an iPhone or iPad,
    ///   Apple Intelligence's floor. An older device keeps the generic answer.
    /// - Language: the current locale is one the model supports.
    ///
    /// Only `deviceNotEligible` is ever relabelled. Every other reason, and every device that
    /// fails one of these checks, is returned unchanged.
    ///
    /// Confirmed on 2026-12-19 on a mainland China Mac (CH/A, Apple M4) running macOS 27.3
    /// release (26C62): Apple Intelligence is on and works in System Settings, yet
    /// `SystemLanguageModel.default.availability` still answers `deviceNotEligible`, and the
    /// on-device foundation models are not opened to third-party apps there.
    static func appleRegionBlocks(_ availability: SystemLanguageModel.Availability) -> Bool {
        guard case .unavailable(.deviceNotEligible) = availability else { return false }
        guard Locale.current.region?.identifier == "CN" else { return false }
        guard SystemLanguageModel.default.supportsLocale(Locale.current) else { return false }
        #if os(macOS)
        return isAppleSilicon
        #else
        return ProcessInfo.processInfo.physicalMemory >= 8 * 1024 * 1024 * 1024
        #endif
    }

    #if os(macOS)
    private static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        // Under Rosetta the x86_64 slice runs on Apple silicon, where `hw.optional.arm64`
        // reads 0; the translation flag is what identifies the hardware.
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1
        #endif
    }
    #endif
}
