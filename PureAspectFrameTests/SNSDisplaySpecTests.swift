import Testing
import Foundation
import CoreGraphics
@testable import PureAspectFrame

struct SNSDisplaySpecTests {
    @Test func instagramSpecConstants() {
        let spec = SNSDisplaySpec.spec(for: .instagram)
        #expect(spec.minAspectRatio == 0.8)
        #expect(spec.maxAspectRatio == 1.91)
        #expect(spec.previewCornerRadius == 0)
        #expect(spec.previewSeamGap == 0)
        #expect(spec.fileSeamGap == 0)
        #expect(spec.fits(sliceCount: 1))
        #expect(spec.fits(sliceCount: 4))
        #expect(spec.fits(sliceCount: 5))
        #expect(spec.fits(sliceCount: 10))
    }

    @Test func threadsSpecConstants() {
        let spec = SNSDisplaySpec.spec(for: .threads)
        #expect(abs(spec.minAspectRatio - 0.75) < 0.0001) // 3:4
        #expect(spec.maxAspectRatio == nil)
        #expect(spec.previewCornerRadius == 12)
        #expect(spec.previewSeamGap == 6)
        #expect(spec.fileSeamGap == 0)
        #expect(spec.fits(sliceCount: 1))
        #expect(spec.fits(sliceCount: 4))
        #expect(spec.fits(sliceCount: 5))
        #expect(spec.fits(sliceCount: 10))
    }

    @Test func xTwitterSpecConstants() {
        let spec = SNSDisplaySpec.spec(for: .x)
        #expect(spec.minAspectRatio == 0)
        #expect(spec.maxAspectRatio == nil)
        #expect(spec.previewCornerRadius == 8)
        #expect(spec.previewSeamGap == 4)
        #expect(spec.fileSeamGap == 0)
        #expect(spec.sourceSeamGap(mediaHeight: 4328) == 25)
        #expect(SNSDisplaySpec.xSourceSeamGap(mediaHeight: 4328, calibration: .browser) == 25)
        #expect(SNSDisplaySpec.xSourceSeamGap(mediaHeight: 4328, calibration: .iPhoneApp) == 44)
        #expect(spec.multiImagePresentation == .horizontalStrips)
        #expect(spec.maxDisplayableSlices == 20)
        #expect(spec.fits(sliceCount: 1))
        #expect(spec.fits(sliceCount: 4))
        #expect(spec.fits(sliceCount: 20))
        #expect(!spec.fits(sliceCount: 21))
    }

    @Test func w9VisibleCropRectCalculations() {
        // W9: 切片 1080×2400（寬高比 0.45）的發佈預覽
        let sliceSize = CGSize(width: 1080, height: 2400)
        
        // 1. Instagram: 可見 1080×1350 (0.8 下緣夾限，上下均分裁切)
        let igSpec = SNSDisplaySpec.spec(for: .instagram)
        let igRect = igSpec.visibleCropRect(for: sliceSize)
        #expect(igRect.size.width == 1080)
        #expect(igRect.size.height == 1350)
        #expect(igRect.origin.x == 0)
        #expect(igRect.origin.y == 525) // (2400 - 1350) / 2
        
        // 2. Threads: 可見 1080×1440 (3:4 = 0.75 下緣夾限，上下均分裁切)
        let threadsSpec = SNSDisplaySpec.spec(for: .threads)
        let threadsRect = threadsSpec.visibleCropRect(for: sliceSize)
        #expect(threadsRect.size.width == 1080)
        #expect(threadsRect.size.height == 1440)
        #expect(threadsRect.origin.x == 0)
        #expect(threadsRect.origin.y == 480) // (2400 - 1440) / 2
        
        // 3. X: 直條預覽不裁切，1080×2400 整張可見
        let xSpec = SNSDisplaySpec.spec(for: .x)
        let xRect = xSpec.visibleCropRect(for: sliceSize)
        #expect(xRect.size.width == 1080)
        #expect(xRect.size.height == 2400)
        #expect(xRect.origin == .zero)
        
        // 4. X 一則放得下 20 張
        #expect(xSpec.fits(sliceCount: 5))
        #expect(xSpec.fits(sliceCount: 20))
        #expect(igSpec.fits(sliceCount: 5))
        #expect(threadsSpec.fits(sliceCount: 5))
    }

    @Test func widerThanUpperBoundCropRectCalculations() {
        // 寬圖超出上限測試
        // 1. Instagram 上緣 1.91 (2000×1000, 寬高比 2.0 > 1.91)
        let wideSize = CGSize(width: 2000, height: 1000)
        let igSpec = SNSDisplaySpec.spec(for: .instagram)
        let igRect = igSpec.visibleCropRect(for: wideSize)
        #expect(igRect.size.height == 1000)
        #expect(igRect.size.width == 1910) // 1000 * 1.91
        #expect(igRect.origin.x == 45) // (2000 - 1910) / 2
        #expect(igRect.origin.y == 0)
        
        // 2. X 無上緣，2500×1000 完整保留
        let xSpec = SNSDisplaySpec.spec(for: .x)
        let xRect = xSpec.visibleCropRect(for: CGSize(width: 2500, height: 1000))
        #expect(xRect.size.height == 1000)
        #expect(xRect.size.width == 2500)
        #expect(xRect.origin == .zero)
        
        // 3. Threads 無上緣限制，完整保留
        let threadsSpec = SNSDisplaySpec.spec(for: .threads)
        let threadsRect = threadsSpec.visibleCropRect(for: CGSize(width: 2500, height: 1000))
        #expect(threadsRect.size.width == 2500)
        #expect(threadsRect.size.height == 1000)
        #expect(threadsRect.origin == .zero)
    }

    @Test func imageWithinBoundsCropRectCalculation() {
        // 在標準範圍內的圖片完整顯示，無裁切
        let square = CGSize(width: 1080, height: 1080)
        for platform in SNSPlatform.allCases {
            let spec = SNSDisplaySpec.spec(for: platform)
            let rect = spec.visibleCropRect(for: square)
            #expect(rect == CGRect(origin: .zero, size: square))
        }
    }
}
