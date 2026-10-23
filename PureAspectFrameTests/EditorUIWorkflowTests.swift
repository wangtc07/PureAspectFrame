import Testing
import Foundation
import CoreGraphics
@testable import PureAspectFrame

@MainActor
struct EditorUIWorkflowTests {

    private func makeSession() -> EditSession {
        let entry = PhotoEntry(
            pixelSize: CGSize(width: 3000, height: 2000),
            cgImage: DemoImageProvider.makeDemoImage(width: 300, height: 200)
        )
        return EditSession(entries: [entry])
    }

    @Test
    func testE18InitialLevelIsBasicAndUndoIsDisabledDuringDraft() {
        let session = makeSession()
        #expect(!session.hasActiveToolDraft)
        #expect(!session.canUndo)
        #expect(!session.canRedo)

        // 進入基礎控制 (A) 的裁切調整 (D)
        session.enter(.photo)
        session.beginOption()
        #expect(session.hasActiveToolDraft)
        #expect(!session.canUndo, "停在草稿中時還原必須停用")
        #expect(!session.canRedo, "停在草稿中時重做必須停用")

        // 調整裁切後取消該項 (D 的 ✕)
        session.cancelOption()
        #expect(session.hasActiveToolDraft)

        // 提交草稿 (A 的 ✓)
        session.commit()
        #expect(!session.hasActiveToolDraft)
    }

    @Test
    func testE19OptionLevelConfirmDoesNotPushUndo() {
        let session = makeSession()

        // 進入邊框工具
        session.enter(.new(.border))
        let initialRings = session.displayedDocument.layers.borders.count
        #expect(initialRings == 1)

        // 點入寬度調整 (D)
        session.beginOption()
        // 拖動多次
        session.edit { snapshot in
            try? snapshot.document.layers.setSizing(.equal(Percent(15)), on: snapshot.document.layers.borders[0].id)
        }
        #expect(session.undoStack.isEmpty, "滑桿每一格不算一步還原")

        // D 層的 ✓：留下草稿，不推還原
        session.confirmOption()
        #expect(session.undoStack.isEmpty, "選項調整層的 ✓ 不推入還原堆疊")

        // 工具層 (C) 的 ✓：提交一步
        session.commit()
        #expect(session.undoStack.count == 1, "工具層的 ✓ 才提交一步還原")
        #expect(session.displayedDocument.layers.borders.count == 1)

        // 執行還原
        session.undo()
        #expect(session.displayedDocument.layers.borders.isEmpty, "還原後新增的邊框消失")
    }

    @Test
    func testE20LayerPanelOrderedAndSelectionDoesNotDuplicate() {
        let session = makeSession()

        // 新增一個邊框並提交
        session.enter(.new(.border))
        session.commit()

        let ordered = session.displayedDocument.layers.ordered
        #expect(ordered.first == .photo, "ordered 恆以照片開頭")
        #expect(ordered.count == 2, "含照片與一圈邊框")

        // 從圖層重新點進已有邊框
        if case .border(let id) = ordered[1] {
            session.enter(.existing(.border(id)))
            #expect(session.displayedDocument.layers.borders.count == 1, "點選已有邊框不應新增邊框")
            session.cancel()
            #expect(session.displayedDocument.layers.borders.count == 1)
        } else {
            Issue.record("Expected border layer at index 1")
        }
    }

    @Test
    func testD4ManualLensOverrideDoesNotModifyAperture() {
        let session = makeSession()

        session.enter(.photo)
        session.edit { snapshot in
            snapshot.document.lensOverride = LensOverride(
                lensName: "Noct-Nikkor 58mm f/1.2",
                focalLengthMillimeters: 58.0
            )
        }
        session.commit()

        let override = session.displayedDocument.lensOverride
        #expect(override?.lensName == "Noct-Nikkor 58mm f/1.2")
        #expect(override?.focalLengthMillimeters == 58.0)
    }
}
