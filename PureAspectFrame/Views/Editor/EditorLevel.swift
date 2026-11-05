#if os(iOS)
import Foundation

/// 編輯器底部導覽的四個層級 (§16.10)
public enum EditorBottomLevel: Equatable {
    /// A. 基礎控制：剛導入或點相片時。選項列有「比例」「裁切」，底部：左 ✕、中「工具」、右 ✓
    case basic
    /// B. 只有工具選項：點開「工具」後。選項列有「邊框」「資訊」「切割」「導出」
    case tools
    /// 導出設定。不是蓋在照片上的圖層，預覽改顯示算好的成品。
    case output
    /// C. 工具選項列：點入某一工具後。選項列為該工具各選項，底部：左 ✕、中名稱、右 ✓
    case options(ToolTarget)
    /// D. 選項調整：點入某一選項後。上方為調整控制，底部：左 ✕、右 ✓
    case adjust(ToolTarget, ActiveOption)
}

public enum ActiveOption: Hashable, Equatable {
    // 照片基礎選項
    case photoRatio
    case photoCrop

    // 邊框選項
    case borderSizingType     // 邊寬方式（邊框比例 / 直接設定邊寬）
    case borderPerSideOrEqual // 等距或逐邊 (只在直接設定邊寬)
    case borderCanvasAspect   // 畫布比例與連結 (只在邊框比例)
    case borderWidth          // 寬度 (滑桿)
    case borderColor          // 顏色
    case borderOpacity        // 不透明度
    case borderBackground     // 底色與毛玻璃

    // 資訊選項
    case infoSlot             // 位置 (圖片上/外框 × 上下左右)
    case infoSpacing          // 間距
    case infoRegions          // 區塊與對齊
    case infoContent          // 內容磚塊
    case infoRotation         // 旋轉 90°
    case infoLensOverride     // 手動鏡頭 (D4)
    case infoSignature        // 簽名 (D5)
    case infoWatermark        // 水印圖片 (D6)

    // 切割選項
    case splitCount           // 切割張數 (2..10)
    case splitGap             // 間距 (自訂%或平台)

    /// 拍立得固定圖窗時不可改（基本比例、邊寬、留白）。
    public var isLockedByPolaroidCanvas: Bool {
        switch self {
        case .photoRatio, .borderWidth, .borderPerSideOrEqual:
            return true
        default:
            return false
        }
    }
}

#endif
