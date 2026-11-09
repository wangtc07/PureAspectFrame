import Foundation

/// 作品儲存策略
public enum StoragePolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    case fullImage = "保留輸出圖片"
    case settingsOnly = "僅保留設定"

    public var id: String { rawValue }

    public static let defaultStoragePolicyKey = "default_storage_policy"

    /// 讀取使用者在設定頁選擇的預設儲存策略（未設定時預設為「僅保留設定」）
    public static func currentDefault(userDefaults: UserDefaults = .standard) -> StoragePolicy {
        guard let raw = userDefaults.string(forKey: defaultStoragePolicyKey),
              let policy = StoragePolicy(rawValue: raw) else {
            return .settingsOnly
        }
        return policy
    }
}
