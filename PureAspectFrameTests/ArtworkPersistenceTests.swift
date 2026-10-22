import Testing
import Foundation
import SwiftData
@testable import PureAspectFrame

@MainActor
struct ArtworkPersistenceTests {
    @Test func artworkRecordSnapshotAndLegacyFallback() throws {
        let legacyJSON = """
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
            "backgroundMode": { "white": {} },
            "footerSettings": { "isEnabled": false },
            "splitSettings": { "isEnabled": false }
        }
        """
        let record = ArtworkRecord(
            title: "Legacy Art",
            storagePolicy: .settingsOnly,
            settingsJSON: legacyJSON
        )
        #expect(record.documentJSON == nil)
        #expect(record.cropJSON == nil)
        #expect(record.batchID == nil)

        let doc = record.document
        #expect(doc.layers.borders.count == 1)
        #expect(doc.layers.borders.first?.sizing.isDriving == true)

        let newBatchID = UUID()
        record.batchID = newBatchID
        #expect(record.batchID == newBatchID)

        var newDoc = FrameDocument()
        newDoc.signatureText = "Updated V3 Doc"
        let cropMap = [record.id: CropTransform(scale: 2.0, offsetX: 10, offsetY: 20)]
        record.setSnapshot(document: newDoc, crops: cropMap)

        #expect(record.documentJSON != nil)
        #expect(record.cropJSON != nil)
        #expect(record.document.signatureText == "Updated V3 Doc")
        #expect(record.crops[record.id]?.scale == 2.0)
    }

    @Test func frameTemplateDocumentReader() throws {
        let template = FrameTemplate(
            name: "Polaroid Style",
            canvasRatio: .polaroidSquare,
            internalRatio: .square1x1,
            isZeroCrop: false,
            borderSettings: BorderSettings(),
            backgroundMode: .white
        )
        #expect(template.documentJSON == nil)
        let doc = template.document
        #expect(doc.layers.borders.count == 1)

        var v3Doc = FrameDocument()
        v3Doc.signatureText = "V3 Template Signature"
        let v3JSON = try String(decoding: JSONEncoder().encode(v3Doc), as: UTF8.self)
        template.documentJSON = v3JSON
        #expect(template.document.signatureText == "V3 Template Signature")
    }

    @Test func swiftDataFileStoreLightweightMigrationWithOptionalFields() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("artwork_test.store")
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, url: storeURL)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let record = ArtworkRecord(
            title: "Test Store Record",
            storagePolicy: .settingsOnly,
            settingsJSON: "{}"
        )
        context.insert(record)
        try context.save()

        let fetchDesc = FetchDescriptor<ArtworkRecord>()
        let fetched = try context.fetch(fetchDesc)
        #expect(fetched.count == 1)
        let item = try #require(fetched.first)
        #expect(item.documentJSON == nil)
        #expect(item.cropJSON == nil)
        #expect(item.batchID == nil)

        item.batchID = UUID()
        var doc = FrameDocument()
        doc.signatureText = "Persisted Document"
        item.setSnapshot(document: doc, crops: [:])
        try context.save()

        let fetchedAgain = try context.fetch(fetchDesc)
        let updated = try #require(fetchedAgain.first)
        #expect(updated.batchID != nil)
        #expect(updated.document.signatureText == "Persisted Document")
    }
}
