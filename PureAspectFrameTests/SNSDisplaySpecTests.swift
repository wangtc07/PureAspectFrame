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
        #expect(abs(spec.minAspectRatio - (9.0 / 19.0)) < 0.0001) // 9:19
        #expect(spec.maxAspectRatio == 2.0) // 2:1
        #expect(spec.previewCornerRadius == 12)
        #expect(spec.previewSeamGap == 4)
        #expect(spec.fileSeamGap == 0)
        #expect(spec.maxDisplayableSlices == 4)
        #expect(spec.fits(sliceCount: 1))
        #expect(spec.fits(sliceCount: 2))
        #expect(spec.fits(sliceCount: 3))
        #expect(spec.fits(sliceCount: 4))
        #expect(!spec.fits(sliceCount: 5))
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
        
        // 3. X: 可見 1080×2280 (9:19 裁切置中: 1080 * 19 / 9 = 2280)
        let xSpec = SNSDisplaySpec.spec(for: .x)
        let xRect = xSpec.visibleCropRect(for: sliceSize)
        #expect(xRect.size.width == 1080)
        #expect(xRect.size.height == 2280)
        #expect(xRect.origin.x == 0)
        #expect(xRect.origin.y == 60) // (2400 - 2280) / 2
        
        // 4. X 有 5 張時預覽為放不下 (上限 4)
        #expect(!xSpec.fits(sliceCount: 5))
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
        
        // 2. X 上緣 2:1 (2.0) (2500×1000, 寬高比 2.5 > 2.0)
        let xSpec = SNSDisplaySpec.spec(for: .x)
        let xRect = xSpec.visibleCropRect(for: CGSize(width: 2500, height: 1000))
        #expect(xRect.size.height == 1000)
        #expect(xRect.size.width == 2000) // 1000 * 2.0
        #expect(xRect.origin.x == 250) // (2500 - 2000) / 2
        #expect(xRect.origin.y == 0)
        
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
