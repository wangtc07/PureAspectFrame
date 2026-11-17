import Foundation
import CoreGraphics

/// 多圖在各社群平台動態牆中的預覽呈現方式
public nonisolated enum SNSMultiImagePresentation: Equatable, Sendable {
    case paged
    case separated(seamGap: CGFloat)
    case horizontalStrips
}

/// 各社群平台發佈規格與動態預覽契約（§16.6 發佈顯示表唯一的真理來源）
public nonisolated struct SNSDisplaySpec: Equatable, Sendable {
    public let platform: SNSPlatform

    public init(platform: SNSPlatform) {
        self.platform = platform
    }

    public static func spec(for platform: SNSPlatform) -> SNSDisplaySpec {
        SNSDisplaySpec(platform: platform)
    }

    /// 單張完整顯示寬高比下緣（高於此比例將在預覽置中裁切上下）
    public var minAspectRatio: Double {
        switch platform {
        case .instagram:
            return 0.8
        case .threads:
            return 3.0 / 4.0 // 0.75
        case .x:
            return 0 // 直條預覽不裁上下
        }
    }

    /// 單張完整顯示寬高比上緣（寬於此比例將在預覽置中裁切左右；Threads 與 X 無上緣夾限）
    public var maxAspectRatio: Double? {
        switch platform {
        case .instagram:
            return 1.91
        case .threads, .x:
            return nil
        }
    }

    /// 預覽圓角半徑 (pt)
    public var previewCornerRadius: CGFloat {
        switch platform {
        case .instagram:
            return 0.0
        case .threads:
            return 12.0
        case .x:
            return 8.0
        }
    }

    /// 預覽縫隙大小 (pt)
    public var previewSeamGap: CGFloat {
        switch platform {
        case .instagram:
            return 0.0
        case .threads:
            return 6.0
        case .x:
            return 4.0
        }
    }

    /// 檔案輸出縫隙（依 §16.6 平台預設檔案縫皆為 0px）
    public var fileSeamGap: CGFloat {
        0.0
    }

    /// X 瀏覽器的 4pt 畫面縫，換算成輸出圖片中必須略過的原圖高度比例。
    public var sourceSeamGapToMediaHeight: CGFloat {
        switch platform {
        case .x:
            return Self.xSourceSeamGapToMediaHeight(for: .browser)
        case .instagram, .threads:
            return 0
        }
    }

    /// X 瀏覽器與原生 iPhone App 使用不同的媒體寬度／縫隙比例。
    /// 4328px 高的實測輸出分別需略過 25px 與 44px，才能讓內容跨縫延續。
    public static func xSourceSeamGapToMediaHeight(for calibration: XSeamCalibration) -> CGFloat {
        switch calibration {
        case .browser:
            return 4.0 / 706.0
        case .iPhoneApp:
            return 44.0 / 4328.0
        }
    }

    public func sourceSeamGap(mediaHeight: CGFloat) -> Int {
        max(0, Int((mediaHeight * sourceSeamGapToMediaHeight).rounded()))
    }

    public static func xSourceSeamGap(mediaHeight: CGFloat, calibration: XSeamCalibration) -> Int {
        max(0, Int((mediaHeight * xSourceSeamGapToMediaHeight(for: calibration)).rounded()))
    }

    /// 單則貼文預覽最大可容納切片數（X 一則最多 20 張；其餘平台不在此處設上限）
    public var maxDisplayableSlices: Int? {
        switch platform {
        case .instagram, .threads:
            return nil
        case .x:
            return 20
        }
    }

    /// 該平台單則貼文預覽是否放得下指定張數之切片
    public func fits(sliceCount: Int) -> Bool {
        if let max = maxDisplayableSlices {
            return sliceCount <= max
        }
        return true
    }

    /// 多圖呈現樣式
    public var multiImagePresentation: SNSMultiImagePresentation {
        switch platform {
        case .instagram:
            return .paged
        case .threads:
            return .separated(seamGap: previewSeamGap)
        case .x:
            return .horizontalStrips
        }
    }

    /// 依據平台規範計算圖片在動態牆可見之置中裁切框 (CGRect)
    public func visibleCropRect(for size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else {
            return .zero
        }

        let currentAspect = Double(size.width) / Double(size.height)
        var visibleWidth = size.width
        var visibleHeight = size.height
        var x: CGFloat = 0.0
        var y: CGFloat = 0.0

        if currentAspect < minAspectRatio {
            // 比下緣更高（如直幅超過極限）：裁切上下，置中
            visibleHeight = size.width / CGFloat(minAspectRatio)
            y = (size.height - visibleHeight) / 2.0
        } else if let maxAspect = maxAspectRatio, currentAspect > maxAspect {
            // 比上緣更寬（如超長橫幅）：裁切左右，置中
            visibleWidth = size.height * CGFloat(maxAspect)
            x = (size.width - visibleWidth) / 2.0
        }

        return CGRect(
            x: round(x),
            y: round(y),
            width: round(visibleWidth),
            height: round(visibleHeight)
        )
    }
}
