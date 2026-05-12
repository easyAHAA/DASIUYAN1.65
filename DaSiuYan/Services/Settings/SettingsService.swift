// SettingsService.swift
// 全局偏好（UserDefaults 持久化）。
// Requirement 13 / 17 / 3.4。

import Foundation
import SwiftUI
import Combine

public struct UserSettings: Codable, Equatable {
    public var soundEnabled: Bool = true
    public var hapticEnabled: Bool = true
    public var incantationLanguage: IncantationLanguage = .cantonese
    public var themeMode: ThemeMode = .system
    public var renderModeOverride: RenderOverride = .auto
    public var backgroundMode: PersistedBackgroundMode = .preset(.paper)
    public var iCloudSyncEnabled: Bool = false
    public var privacyAccepted: Bool = false
    public var culturalDisclaimerShown: Bool = false
    /// 是否启用基于 Core ML Stable Diffusion 的纸片公仔生成。
    /// 关闭后 `ImageProcessor` 会强制使用 `TemplateGenerator`（Requirement 17.1 / 1.6）。
    public var aiGenerationEnabled: Bool = true

    public init() {}

    // 显式 init(from:) — 对每个字段使用 decodeIfPresent，保证旧用户持久化的数据在新增字段后仍能解码。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.soundEnabled           = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        self.hapticEnabled          = try c.decodeIfPresent(Bool.self, forKey: .hapticEnabled) ?? true
        self.incantationLanguage    = try c.decodeIfPresent(IncantationLanguage.self, forKey: .incantationLanguage) ?? .cantonese
        self.themeMode              = try c.decodeIfPresent(ThemeMode.self, forKey: .themeMode) ?? .system
        self.renderModeOverride     = try c.decodeIfPresent(RenderOverride.self, forKey: .renderModeOverride) ?? .auto
        self.backgroundMode         = try c.decodeIfPresent(PersistedBackgroundMode.self, forKey: .backgroundMode) ?? .preset(.paper)
        self.iCloudSyncEnabled      = try c.decodeIfPresent(Bool.self, forKey: .iCloudSyncEnabled) ?? false
        self.privacyAccepted        = try c.decodeIfPresent(Bool.self, forKey: .privacyAccepted) ?? false
        self.culturalDisclaimerShown = try c.decodeIfPresent(Bool.self, forKey: .culturalDisclaimerShown) ?? false
        self.aiGenerationEnabled    = try c.decodeIfPresent(Bool.self, forKey: .aiGenerationEnabled) ?? true
    }
}

public enum RenderOverride: String, Codable, CaseIterable {
    case auto, full, lite
}

public enum PersistedBackgroundMode: Codable, Equatable {
    case preset(PresetPalette)
    case solid(HexColor)
    case customImage(String)
}

public struct HexColor: Codable, Equatable {
    public let r: Double
    public let g: Double
    public let b: Double
    public init(r: Double, g: Double, b: Double) {
        self.r = r; self.g = g; self.b = b
    }
    public var color: Color { Color(red: r, green: g, blue: b) }
    public static let defaultSolid = HexColor(r: 0.95, g: 0.88, b: 0.72)
}

public protocol SettingsServicing: AnyObject {
    var settings: UserSettings { get }
    var publisher: AnyPublisher<UserSettings, Never> { get }
    func update(_ change: (inout UserSettings) -> Void)
}

public final class SettingsService: SettingsServicing, ObservableObject {

    @Published public private(set) var settings: UserSettings

    private let defaults: UserDefaults
    private let key = "user_settings_v1"

    public var publisher: AnyPublisher<UserSettings, Never> {
        $settings.eraseToAnyPublisher()
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(UserSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = UserSettings()
        }
    }

    public func update(_ change: (inout UserSettings) -> Void) {
        var copy = settings
        change(&copy)
        settings = copy
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
        defaults.set(settings.iCloudSyncEnabled, forKey: "icloud_sync_enabled")
    }
}
