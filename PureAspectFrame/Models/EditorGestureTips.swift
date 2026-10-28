import Foundation

/// 編輯器預覽手勢的初次說明，以及開發模式重設開關。
public enum EditorGestureTips {
    public static let tipSeenKey = "editor_preview_gesture_tip_seen"
    public static let developerModeKey = "developer_mode_enabled"

    public static func hasSeenPreviewGestures(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: tipSeenKey)
    }

    public static func markPreviewGesturesSeen(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: tipSeenKey)
    }

    public static func resetPreviewGesturesTip(defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: tipSeenKey)
    }

    public static func isDeveloperModeEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: developerModeKey)
    }

    public static let tipMessage = "預覽可雙指縮放、拖移。長按照片可裁切，雙擊套用；點空白處取消。"
}
