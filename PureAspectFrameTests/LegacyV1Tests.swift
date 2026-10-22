import Testing
import Foundation
import CoreGraphics
@testable import PureAspectFrame

struct LegacyV1Tests {
    @Test func legacyBorderSettingsIsNotEncodable() {
        #expect(!((LegacyV1.BorderSettings.self as Any) is Encodable.Type))
    }

    @Test func legacyMirrorTypesDecodeChineseRawValues() throws {
        let edge = try JSONDecoder().decode(LegacyV1.PaddingEdge.self, from: Data(#""上""#.utf8))
        #expect(edge == .top)

        let footerLogo = try JSONDecoder().decode(LegacyV1.FooterItemType.self, from: Data(#""品牌標誌""#.utf8))
        #expect(footerLogo == .logo)

        let footerCam = try JSONDecoder().decode(LegacyV1.FooterItemType.self, from: Data(#""相機機身""#.utf8))
        #expect(footerCam == .camera)

        let canvasIG = try JSONDecoder().decode(LegacyV1.CanvasRatio.self, from: Data(#""4:5 (IG)""#.utf8))
        #expect(canvasIG == .ig4x5)

        let canvasXHS = try JSONDecoder().decode(LegacyV1.CanvasRatio.self, from: Data(#""3:4 (小紅書)""#.utf8))
        #expect(canvasXHS == .xhs3x4)

        let canvasMini = try JSONDecoder().decode(LegacyV1.CanvasRatio.self, from: Data(#""Mini (54×86)""#.utf8))
        #expect(canvasMini == .polaroidMini)

        let cropFree = try JSONDecoder().decode(LegacyV1.InternalCropRatio.self, from: Data(#""自由""#.utf8))
        #expect(cropFree == .free)

        let splitPreset = try JSONDecoder().decode(LegacyV1.SplitPlatformPreset.self, from: Data(#""IG 輪播 (無縫 0px)""#.utf8))
        #expect(splitPreset == .igCarousel)
    }

    @Test func migrationEqualBordersAndOriginalRatio() throws {
        let json = """
        {
            "canvasRatio": "原圖比例",
            "internalRatio": "自由",
            "isZeroCrop": false,
            "borderSettings": {
                "unit": "%",
                "paddingTop": 10,
                "paddingBottom": 10,
                "paddingLeft": 10,
                "paddingRight": 10,
                "cornerRadius": 5,
                "cornerRadiusUnit": "%"
            },
            "backgroundMode": {
                "white": {}
            },
            "footerSettings": {
                "isEnabled": false
            },
            "splitSettings": {
                "isEnabled": false
            }
        }
        """
        let (doc, crop) = try LegacyV1.migrate(Data(json.utf8))
        #expect(crop == CropTransform.identity)
        #expect(doc.layers.photo.imageRatio == .original)
        #expect(doc.layers.photo.cornerRadius == Percent(5))
        #expect(doc.background.color == RGBColor.white)
        #expect(doc.background.frostRadius == nil)
        #expect(doc.layers.borders.count == 1)
        let ring = try #require(doc.layers.borders.first)
        #expect(ring.color == RGBColor.white)
        #expect(ring.sizing == .equal(Percent(10)))
        #expect(!ring.sizing.isDriving)

        let reencoded = try JSONEncoder().encode(doc)
        let reencodedString = String(decoding: reencoded, as: UTF8.self)
        #expect(!reencodedString.contains("paddingTop"))
        #expect(!reencodedString.contains("isLinkedActive"))
        #expect(!reencodedString.contains("gapPx"))
    }

    @Test func migrationPerSideBordersAndDrivingCanvasRatio() throws {
        let json = """
        {
            "canvasRatio": "4:5 (IG)",
            "internalRatio": "4:5",
            "borderSettings": {
                "unit": "%",
                "paddingTop": 5,
                "paddingBottom": 8,
                "paddingLeft": 6,
                "paddingRight": 6
            },
            "backgroundMode": {
                "black": {}
            },
            "footerSettings": {
                "isEnabled": false
            },
            "splitSettings": {
                "isEnabled": false
            }
        }
        """
        let (doc, _) = try LegacyV1.migrate(Data(json.utf8))
        #expect(doc.layers.photo.imageRatio == .r4x5)
        #expect(doc.background.color == RGBColor.black)
        #expect(doc.layers.borders.count == 1)
        let ring = try #require(doc.layers.borders.first)
        #expect(ring.color == RGBColor.black)
        guard case .ratio(let sizing) = ring.sizing else {
            Issue.record("預期為 ratio sizing")
            return
        }
        #expect(sizing.aspect == .r4x5)
        #expect(sizing.role == .drives)
        #expect(sizing.minimum.top == Percent(5))
        #expect(sizing.minimum.bottom == Percent(8))
        #expect(sizing.minimum.left == Percent(6))
        #expect(sizing.minimum.right == Percent(6))
    }

    @Test func migrationFrostedGlassFooterAndSplit() throws {
        let json = """
        {
            "canvasRatio": "1:1",
            "internalRatio": "1:1",
            "borderSettings": {
                "unit": "%",
                "paddingTop": 5,
                "paddingBottom": 5,
                "paddingLeft": 5,
                "paddingRight": 5
            },
            "backgroundMode": {
                "frostedGlass": {
                    "blurRadius": 15
                }
            },
            "footerSettings": {
                "isEnabled": true,
                "activeItems": ["品牌標誌", "相機機身", "間距調整", "鏡頭型號", "間距調整", "自訂簽名", "間距調整", "拍攝日期"],
                "customText": "My Leica Signature",
                "fontSizeScale": 0.02
            },
            "splitSettings": {
                "isEnabled": true,
                "splitCount": 3,
                "preset": "自訂",
                "gapPx": 54
            }
        }
        """
        let (doc, _) = try LegacyV1.migrate(Data(json.utf8))
        #expect(doc.background.frostRadius == Percent(15))
        #expect(doc.signatureText == "My Leica Signature")

        let info = try #require(doc.layers.infos[.frameBottom])
        #expect(info.fontScale == 0.02)
        #expect(info.regions.count == 3)
        #expect(info.regions[0].alignment == .leading)
        #expect(info.regions[0].bricks == [.watermark, .fixedText("相機機身")])
        #expect(info.regions[1].alignment == .center)
        #expect(info.regions[1].bricks == [.fixedText("鏡頭型號")])
        #expect(info.regions[2].alignment == .trailing)
        #expect(info.regions[2].bricks == [.signature, .fixedText("拍攝日期")])

        let split = try #require(doc.layers.split)
        #expect(split.count == 3)
        guard case .custom(let gapPercent) = split.gap else {
            Issue.record("預期自訂縫轉為百分比")
            return
        }
        #expect(abs(gapPercent.value - 5.0) < 1e-4)
    }

    @Test func geometricParityWithLegacyRendererWithinOnePixel() throws {
        let json = """
        {
            "canvasRatio": "1:1",
            "internalRatio": "原圖比例",
            "isZeroCrop": true,
            "borderSettings": {
                "unit": "%",
                "paddingTop": 5,
                "paddingBottom": 5,
                "paddingLeft": 5,
                "paddingRight": 5
            },
            "backgroundMode": {
                "white": {}
            },
            "footerSettings": {
                "isEnabled": false
            },
            "splitSettings": {
                "isEnabled": false
            }
        }
        """
        let (doc, crop) = try LegacyV1.migrate(Data(json.utf8))
        let photoSize = CGSize(width: 6000, height: 4000)
        let scene = FrameScene(document: doc, photoPixelSize: photoSize, crop: crop, pixels: .sns)

        #expect(scene.canvasSize == PixelRect(x: 0, y: 0, width: 1080, height: 1080))
        #expect(abs(scene.display.x - 54) <= 1)
        #expect(abs(scene.display.y - 54) <= 1)
        #expect(abs(scene.display.width - 972) <= 1)
        #expect(abs(scene.display.height - 648) <= 1)
    }
}
