import AppKit
import CoreGraphics
import PDFKit
import XCTest
@testable import Folio

@MainActor
final class PDFEditorDocumentTests: XCTestCase {
    func testReadAndRoundTripPreservesPageCount() throws {
        let source = try makeDocumentData(pageCount: 4)
        let document = PDFEditorDocument()

        try document.read(from: source, ofType: "com.adobe.pdf")

        XCTAssertEqual(document.pageCount, 4)
        let serialized = try document.serializedData()
        XCTAssertEqual(PDFDocument(data: serialized)?.pageCount, 4)
    }

    func testInkSignatureAnnotationRoundTrips() throws {
        let document = try makeEditorDocument(pageCount: 1)
        guard let page = document.pdfDocument?.page(at: 0) else { return XCTFail("Missing page") }
        let signature = PDFAnnotation(bounds: CGRect(x: 40, y: 40, width: 200, height: 80), forType: .ink, withProperties: nil)
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.line(to: CGPoint(x: 100, y: 50))
        signature.add(path)
        signature.color = .black
        page.addAnnotation(signature)

        let reopened = PDFDocument(data: try document.serializedData())
        XCTAssertEqual(reopened?.page(at: 0)?.annotations.first?.type, "Ink")
    }

    func testAnnotationMoveIsUndoable() throws {
        let document = try makeEditorDocument(pageCount: 1)
        guard let page = document.pdfDocument?.page(at: 0) else { return XCTFail("Missing page") }
        let annotation = PDFAnnotation(bounds: CGRect(x: 40, y: 40, width: 120, height: 60), forType: .ink, withProperties: nil)
        page.addAnnotation(annotation)
        document.markCurrentContentAsLoaded()
        let originalBounds = annotation.bounds
        let movedBounds = originalBounds.offsetBy(dx: 160, dy: 90)

        XCTAssertTrue(document.moveAnnotation(annotation, on: page, from: originalBounds, to: movedBounds))
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.annotations.first?.bounds, movedBounds)
        XCTAssertEqual(PDFDocument(data: try document.serializedData())?.page(at: 0)?.annotations.first?.bounds, movedBounds)
        XCTAssertTrue(document.isDocumentEdited)

        document.undoManager?.undo()
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.annotations.first?.bounds, originalBounds)
        XCTAssertFalse(document.isDocumentEdited)

        document.undoManager?.redo()
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.annotations.first?.bounds, movedBounds)
        XCTAssertTrue(document.isDocumentEdited)
    }

    func testMarkupAnnotationsRoundTrip() throws {
        let document = try makeEditorDocument(pageCount: 1)
        guard let page = document.pdfDocument?.page(at: 0) else { return XCTFail("Missing page") }
        let bounds = CGRect(x: 40, y: 40, width: 120, height: 24)

        document.performMutation(named: "Add Markup") {
            for subtype in [PDFAnnotationSubtype.highlight, .underline, .strikeOut] {
                let annotation = PDFAnnotation(bounds: bounds, forType: subtype, withProperties: nil)
                annotation.contents = "Markup"
                page.addAnnotation(annotation)
            }
            let textBox = PDFAnnotation(bounds: bounds.offsetBy(dx: 0, dy: 100), forType: .freeText, withProperties: nil)
            textBox.contents = "Text box"
            page.addAnnotation(textBox)
            let note = PDFAnnotation(bounds: bounds.offsetBy(dx: 0, dy: 140), forType: .text, withProperties: nil)
            note.contents = "Note"
            page.addAnnotation(note)
        }

        let annotations = PDFDocument(data: try document.serializedData())?.page(at: 0)?.annotations ?? []
        let substantiveTypes = Set(annotations.compactMap(\.type)).subtracting(["Popup"])
        XCTAssertEqual(substantiveTypes, Set(["Highlight", "Underline", "StrikeOut", "FreeText", "Text"]))
        XCTAssertTrue(annotations.contains { $0.contents == "Text box" })
        XCTAssertTrue(annotations.contains { $0.contents == "Note" })
    }

    func testSelectedMarkupColorIsUsedForHighlight() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeSearchableTextData(pageCount: 1), ofType: "com.adobe.pdf")
        let state = DocumentViewState(document: document)
        let pdfView = PDFView()
        state.connect(pdfView: pdfView)
        guard let page = document.pdfDocument?.page(at: 0),
              let selection = page.selection(for: page.bounds(for: .mediaBox)) else {
            return XCTFail("Missing searchable selection")
        }
        pdfView.setCurrentSelection(selection, animate: false)
        state.setMarkupColor(.green)
        state.applyMarkup(.highlight)

        guard let annotation = page.annotations.first(where: { $0.type == "Highlight" }),
              let actual = annotation.color.usingColorSpace(.deviceRGB),
              let expected = MarkupColor.green.color.usingColorSpace(.deviceRGB) else {
            return XCTFail("Missing colored highlight")
        }
        XCTAssertEqual(actual.redComponent, expected.redComponent, accuracy: 0.01)
        XCTAssertEqual(actual.greenComponent, expected.greenComponent, accuracy: 0.01)
        XCTAssertEqual(actual.blueComponent, expected.blueComponent, accuracy: 0.01)
        XCTAssertEqual(actual.alphaComponent, 0.45, accuracy: 0.01)
    }

    func testAnnotationDragGeometryClampsToPage() {
        let pageBounds = CGRect(x: 0, y: 0, width: 600, height: 800)
        let original = CGRect(x: 40, y: 50, width: 120, height: 60)
        let translated = FolioPDFView.translatedBounds(original, by: CGPoint(x: 1_000, y: 1_000), within: pageBounds)

        XCTAssertEqual(translated.maxX, pageBounds.maxX, accuracy: 0.01)
        XCTAssertEqual(translated.maxY, pageBounds.maxY, accuracy: 0.01)
        XCTAssertEqual(translated.width, original.width, accuracy: 0.01)
        XCTAssertEqual(translated.height, original.height, accuracy: 0.01)
    }

    func testMarkupColorMenuUpdatesState() throws {
        let document = try makeEditorDocument(pageCount: 1)
        let state = DocumentViewState(document: document)
        let controller = NativeDocumentToolbarController(document: document, state: state)
        let item = try XCTUnwrap(controller.makeToolbarItem(for: NativeDocumentToolbarController.annotationIdentifier))
        let button = try XCTUnwrap(item.view as? NSPopUpButton)
        let markupMenu = try XCTUnwrap(button.menu)
        let colorItem = try XCTUnwrap(markupMenu.items.first(where: { $0.title == "Color" }))
        let colorMenu = try XCTUnwrap(colorItem.submenu)
        let redIndex = try XCTUnwrap(colorMenu.items.firstIndex(where: { $0.representedObject as? String == MarkupColor.red.rawValue }))

        colorMenu.performActionForItem(at: redIndex)
        XCTAssertEqual(state.markupColor, .red)
    }

    func testFolioPDFViewMovesAnnotationFromMouseDrag() throws {
        let fixture = try makeAnnotationDragFixture()
        let originalBounds = fixture.annotation.bounds
        try sendAnnotationDrag(fixture, finish: .mouseUp)

        XCTAssertEqual(fixture.annotation.bounds.origin.x, originalBounds.origin.x + 90, accuracy: 0.01)
        XCTAssertEqual(fixture.annotation.bounds.origin.y, originalBounds.origin.y + 70, accuracy: 0.01)
        XCTAssertTrue(fixture.document.isDocumentEdited)
    }

    func testFolioPDFViewCancelsAnnotationDragWithoutEditing() throws {
        let fixture = try makeAnnotationDragFixture()
        let originalBounds = fixture.annotation.bounds
        try sendAnnotationDrag(fixture, finish: .cancel)

        XCTAssertEqual(fixture.annotation.bounds, originalBounds)
        XCTAssertFalse(fixture.document.isDocumentEdited)
    }

    func testFolioPDFViewRollsBackPreviewWhenDocumentRejectsMove() throws {
        let fixture = try makeAnnotationDragFixture()
        let originalBounds = fixture.annotation.bounds
        try sendAnnotationDrag(fixture, finish: .mouseUp, beginOCRBeforeFinish: true)

        XCTAssertEqual(fixture.annotation.bounds, originalBounds)
        XCTAssertFalse(fixture.document.isDocumentEdited)
    }

    func testReorderPreservesPageIdentity() throws {
        let document = try makeTaggedEditorDocument(pageCount: 3)

        document.movePage(from: 0, to: 2)

        let tags = (0..<document.pageCount).compactMap { index in
            document.pdfDocument?.page(at: index)?.annotations.first?.contents
        }
        XCTAssertEqual(tags, ["page-1", "page-0", "page-2"])
    }

    func testPageMutationCanBeUndoneAndRedone() throws {
        let document = try makeEditorDocument(pageCount: 3)

        XCTAssertTrue(document.deletePages(at: [1]))
        XCTAssertEqual(document.pageCount, 2)

        document.undoManager?.undo()
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertFalse(document.isDocumentEdited)

        document.undoManager?.redo()
        XCTAssertEqual(document.pageCount, 2)
        XCTAssertTrue(document.isDocumentEdited)
    }

    func testInsertPagesPreservesAllSourcePages() throws {
        let document = try makeEditorDocument(pageCount: 2)
        let source = try makePDFDocument(pageCount: 3)

        XCTAssertTrue(document.insertPages(from: source, at: 1))
        XCTAssertEqual(document.pageCount, 5)
        XCTAssertEqual(PDFDocument(data: try document.serializedData())?.pageCount, 5)
    }

    func testCannotDeleteEveryPage() throws {
        let document = try makeEditorDocument(pageCount: 2)

        XCTAssertFalse(document.deletePages(at: [0, 1]))
        XCTAssertEqual(document.pageCount, 2)
    }

    func testExtractedDocumentContainsOnlyRequestedPages() throws {
        let document = try makeEditorDocument(pageCount: 5)

        let extracted = try document.makeExtractedDocument(from: [1, 3])

        XCTAssertEqual(extracted.pageCount, 2)
        XCTAssertNotNil(extracted.dataRepresentation())
    }

    func testAsyncSearchCompletesForARealTextPDF() async throws {
        let document = PDFEditorDocument()
        try document.read(from: makeSearchableTextData(pageCount: 8), ofType: "com.adobe.pdf")
        let state = DocumentViewState(document: document)
        state.searchQuery = "section"
        state.searchQueryChanged()
        try await Task.sleep(for: .milliseconds(250))
        state.searchQuery = "res judicata"
        state.searchQueryChanged()

        for _ in 0..<60 where state.isSearching {
            try await Task.sleep(for: .milliseconds(50))
        }

        XCTAssertFalse(state.isSearching)
        XCTAssertFalse(state.searchResults.isEmpty)
        XCTAssertTrue(state.searchResults.allSatisfy { ($0.string ?? "").localizedCaseInsensitiveContains("res judicata") })
        if state.searchResults.count > 6 {
            state.selectSearchResult(6)
            XCTAssertEqual(state.searchResultIndex, 6)
        }
    }

    func testFormUndoDoesNotClearAnEarlierPageEdit() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let page = document.pdfDocument?.page(at: 0),
              let widget = page.annotations.first else { return XCTFail("Missing form widget") }
        let pdfViewModel = PDFViewModel()
        pdfViewModel.connect(pdfView: PDFView(), document: document)

        document.undoManager?.groupsByEvent = false
        document.undoManager?.beginUndoGrouping()
        document.rotatePages(at: [0], by: 90)
        document.undoManager?.endUndoGrouping()
        XCTAssertTrue(document.isDocumentEdited)
        document.undoManager?.beginUndoGrouping()
        widget.widgetStringValue = "Alice"
        pdfViewModel.flushFormState()
        document.undoManager?.endUndoGrouping()
        document.undoManager?.undo()
        document.refreshDocumentChangeCount()

        XCTAssertEqual(widget.widgetStringValue, "")
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.rotation, 90)
        XCTAssertTrue(document.isDocumentEdited)

        document.undoManager?.undo()
        document.refreshDocumentChangeCount()
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testPendingFormEditIsFlushedBeforePageMutation() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let page = document.pdfDocument?.page(at: 0),
              let widget = page.annotations.first else { return XCTFail("Missing form widget") }
        let pdfViewModel = PDFViewModel()
        pdfViewModel.connect(pdfView: PDFView(), document: document)

        widget.widgetStringValue = "Alice"
        document.rotatePages(at: [0], by: 90)
        document.undoManager?.undo()
        document.refreshDocumentChangeCount()

        XCTAssertEqual(widget.widgetStringValue, "Alice")
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.rotation, 0)

        document.undoManager?.undo()
        document.refreshDocumentChangeCount()
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.annotations.first?.widgetStringValue, "")
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testDocumentMutationsAreBlockedDuringOCR() throws {
        let document = try makeEditorDocument(pageCount: 1)
        XCTAssertTrue(document.beginOCR())
        document.rotatePages(at: [0], by: 90)
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.rotation, 0)
        let sourceData = try document.serializedData()
        let sourceRevision = document.revision
        XCTAssertThrowsError(try document.replace(
            with: sourceData,
            actionName: "Unrelated Replacement",
            expectedRevision: sourceRevision + 1
        ))
        XCTAssertNoThrow(try document.replace(
            with: sourceData,
            actionName: "Recognize Text",
            expectedRevision: sourceRevision
        ))
        document.endOCR()
    }

    func testSuccessfulSaveClearsForcedDirtyAfterMixedUndo() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let page = document.pdfDocument?.page(at: 0),
              let widget = page.annotations.first else { return XCTFail("Missing form widget") }
        let pdfViewModel = PDFViewModel()
        pdfViewModel.connect(pdfView: PDFView(), document: document)
        document.undoManager?.groupsByEvent = false
        document.undoManager?.beginUndoGrouping()
        document.rotatePages(at: [0], by: 90)
        document.undoManager?.endUndoGrouping()
        document.undoManager?.beginUndoGrouping()
        widget.widgetStringValue = "Alice"
        pdfViewModel.flushFormState()
        document.undoManager?.endUndoGrouping()
        document.undoManager?.undo()
        document.refreshDocumentChangeCount()
        XCTAssertTrue(document.isDocumentEdited)

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("folio-mixed-save-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: destination) }
        try document.writeSafely(to: destination, ofType: "com.adobe.pdf", for: .saveAsOperation)
        document.refreshDocumentChangeCount()
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testNilAndEmptyFormValuesRemainDistinctForDirtyTracking() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let widget = document.pdfDocument?.page(at: 0)?.annotations.first else {
            return XCTFail("Missing form widget")
        }
        let before = document.formValueSnapshot()
        widget.widgetStringValue = nil
        document.recordFormEdit(before: before)
        document.refreshDocumentChangeCount()

        XCTAssertTrue(document.isDocumentEdited)
    }

    func testFailedSaveDoesNotClearDirtyState() throws {
        let document = try makeEditorDocument(pageCount: 1)
        document.rotatePages(at: [0], by: 90)
        XCTAssertTrue(document.isDocumentEdited)

        let missingParent = FileManager.default.temporaryDirectory
            .appendingPathComponent("folio-missing-\(UUID().uuidString)", isDirectory: true)
        let destination = missingParent.appendingPathComponent("document.pdf")
        XCTAssertThrowsError(try document.writeSafely(
            to: destination,
            ofType: "com.adobe.pdf",
            for: .saveAsOperation
        ))
        document.refreshDocumentChangeCount()
        XCTAssertTrue(document.isDocumentEdited)
    }

    func testSuccessfulSaveUpdatesDirtyBaseline() throws {
        let document = try makeEditorDocument(pageCount: 1)
        document.rotatePages(at: [0], by: 90)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("folio-save-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: destination) }

        try document.writeSafely(to: destination, ofType: "com.adobe.pdf", for: .saveAsOperation)
        document.refreshDocumentChangeCount()
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(PDFDocument(url: destination)?.page(at: 0)?.rotation, 90)
    }

    func testFormWidgetAppearanceChangesWhenStateChanges() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeRichFormData(), ofType: "com.adobe.pdf")
        guard let page = document.pdfDocument?.page(at: 0),
              let checkbox = page.annotations.first(where: { $0.fieldName == "agree" }) else {
            return XCTFail("Missing checkbox")
        }
        let before = page.thumbnail(of: CGSize(width: 320, height: 420), for: .mediaBox).tiffRepresentation
        checkbox.buttonWidgetState = PDFWidgetCellState(rawValue: 0)!
        let after = page.thumbnail(of: CGSize(width: 320, height: 420), for: .mediaBox).tiffRepresentation

        XCTAssertNotNil(before)
        XCTAssertNotNil(after)
        XCTAssertNotEqual(before, after)

        let reopened = PDFDocument(data: try document.serializedData())
        let saved = reopened?.page(at: 0)?.thumbnail(of: CGSize(width: 320, height: 420), for: .mediaBox).tiffRepresentation
        XCTAssertNotNil(saved)
        XCTAssertNotEqual(before, saved)
        XCTAssertEqual(after, saved)
    }

    func testInspectorTextEditsUndoAsOneAction() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let field = document.formFieldDescriptors().first else {
            return XCTFail("Missing form field")
        }
        document.undoManager?.removeAllActions()
        document.undoManager?.groupsByEvent = false

        document.updateFormField(field, stringValue: "A")
        document.updateFormField(field, stringValue: "Alice")
        document.flushFormStates()

        XCTAssertEqual(document.formFieldValue(for: field), "Alice")
        document.undoManager?.undo()
        document.refreshDocumentChangeCount()
        XCTAssertEqual(document.formFieldValue(for: field), "")
        XCTAssertFalse(document.undoManager?.canUndo ?? true)
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testInstallingDocumentFlushesPendingNativeFormEdit() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let widget = document.pdfDocument?.page(at: 0)?.annotations.first else {
            return XCTFail("Missing form widget")
        }
        let pdfViewModel = PDFViewModel()
        pdfViewModel.connect(pdfView: PDFView(), document: document)
        document.undoManager?.removeAllActions()
        widget.widgetStringValue = "Alice"

        guard let replacement = PDFDocument(data: try makeFormData()),
              let replacementWidget = replacement.page(at: 0)?.annotations.first else {
            return XCTFail("Could not create replacement form")
        }
        replacementWidget.widgetStringValue = "Replacement"
        document.install(replacement)
        XCTAssertTrue(document.undoManager?.canUndo ?? false)
        document.undoManager?.undo()
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.annotations.first?.widgetStringValue, "Replacement")
        XCTAssertFalse(document.undoManager?.canRedo ?? true)
    }

    func testFormDescriptorTracksWidgetAcrossPageReorderAndRejectsStaleReplacement() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeFormData(), ofType: "com.adobe.pdf")
        guard let descriptor = document.formFieldDescriptors().first else {
            return XCTFail("Missing form field")
        }
        let originalID = descriptor.id
        XCTAssertTrue(document.insertPages(from: try makePDFDocument(pageCount: 1), at: 0))

        document.updateFormField(descriptor, stringValue: "Alice")
        XCTAssertEqual(document.formFieldDescriptors().first(where: { $0.id == originalID })?.pageIndex, 1)
        XCTAssertEqual(document.pdfDocument?.page(at: 1)?.annotations.first?.widgetStringValue, "Alice")

        guard let replacement = PDFDocument(data: try makeFormData()) else {
            return XCTFail("Could not create replacement form")
        }
        document.install(replacement)
        document.updateFormField(descriptor, stringValue: "Should not apply")
        XCTAssertEqual(document.pdfDocument?.page(at: 0)?.annotations.first?.widgetStringValue, "")
    }

    func testAmbiguousFormIdentityFailsSafeAcrossRestore() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeDuplicateFormData(), ofType: "com.adobe.pdf")
        let fields = document.formFieldDescriptors()
        XCTAssertEqual(fields.count, 2)
        document.updateFormField(fields[0], stringValue: "Shared")
        document.updateFormField(fields[1], stringValue: "Shared")
        document.flushFormStates()

        document.movePage(from: 0, to: 1)
        document.undoManager?.undo()
        document.refreshDocumentChangeCount()

        let restoredFields = document.formFieldDescriptors()
        XCTAssertEqual(restoredFields.count, 2)
        let oldIDs = Set(fields.map(\.id))
        let restoredIDs = Set(restoredFields.map(\.id))
        XCTAssertTrue(oldIDs.isDisjoint(with: restoredIDs))
        XCTAssertEqual(restoredFields.map { document.formFieldValue(for: $0) }, ["Shared", "Shared"])
        document.updateFormField(fields[0], stringValue: "Wrong")
        XCTAssertEqual(restoredFields.map { document.formFieldValue(for: $0) }, ["Shared", "Shared"])
    }

    func testFormFieldInspectorDescriptorsAndUpdatesWidgets() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeRichFormData(), ofType: "com.adobe.pdf")
        let fields = document.formFieldDescriptors()
        XCTAssertEqual(fields.map(\.label), ["agree", "choice: A", "choice: B", "submit", "color"])
        XCTAssertEqual(fields.map(\.kind), [.checkbox, .radio, .radio, .unsupported, .choice])
        XCTAssertEqual(fields.last?.choices, ["Red", "Blue"])

        guard let checkbox = fields.first,
              let firstRadio = fields.dropFirst().first,
              let secondRadio = fields.dropFirst(2).first,
              let choice = fields.last else { return XCTFail("Missing form fields") }
        document.updateFormField(checkbox, isOn: false)
        document.updateFormField(firstRadio, isOn: true)
        document.updateFormField(choice, stringValue: "Red")

        XCTAssertFalse(document.formFieldIsOn(checkbox))
        XCTAssertTrue(document.formFieldIsOn(firstRadio))
        XCTAssertFalse(document.formFieldIsOn(secondRadio))
        XCTAssertEqual(document.formFieldValue(for: choice), "Red")
        let reopened = PDFDocument(data: try document.serializedData())
        let reopenedFields = reopened?.page(at: 0)?.annotations.filter { $0.type == "Widget" } ?? []
        XCTAssertEqual(reopenedFields.first?.buttonWidgetState.rawValue, 0)
        XCTAssertEqual(reopenedFields.first { $0.buttonWidgetStateString == "A" }?.buttonWidgetState.rawValue, 1)
        XCTAssertEqual(reopenedFields.first { $0.buttonWidgetStateString == "B" }?.buttonWidgetState.rawValue, 0)
        XCTAssertEqual(reopenedFields.first { $0.fieldName == "color" }?.widgetStringValue, "Red")
    }

    func testButtonAndChoiceFormValuesRoundTrip() throws {
        let document = PDFEditorDocument()
        try document.read(from: makeRichFormData(), ofType: "com.adobe.pdf")
        let annotations = document.pdfDocument?.page(at: 0)?.annotations ?? []
        let checkbox = annotations.first { $0.fieldName == "agree" }
        let choice = annotations.first { $0.fieldName == "color" }
        XCTAssertEqual(checkbox?.buttonWidgetState.rawValue, 1)
        XCTAssertEqual(checkbox?.buttonWidgetStateString, "Yes")
        XCTAssertEqual(choice?.widgetStringValue, "Blue")
        XCTAssertEqual(choice?.choices, ["Red", "Blue"])

        let reopened = PDFDocument(data: try document.serializedData())
        let reopenedAnnotations = reopened?.page(at: 0)?.annotations ?? []
        XCTAssertEqual(reopenedAnnotations.first { $0.fieldName == "agree" }?.buttonWidgetState.rawValue, 1)
        XCTAssertEqual(reopenedAnnotations.first { $0.fieldName == "color" }?.widgetStringValue, "Blue")
    }

    func testFormValueChangeCanBeMarkedDirtyAndReopened() throws {
        let data = try makeFormData()
        let document = PDFEditorDocument()
        try document.read(from: data, ofType: "com.adobe.pdf")
        guard let widget = document.pdfDocument?.page(at: 0)?.annotations.first else {
            return XCTFail("Form fixture did not contain a widget")
        }
        XCTAssertFalse(document.isDocumentEdited)

        let pdfViewModel = PDFViewModel()
        pdfViewModel.connect(pdfView: PDFView(), document: document)
        widget.widgetStringValue = "Alice"
        pdfViewModel.flushFormState()
        let serialized = try document.serializedData()

        XCTAssertTrue(document.isDocumentEdited)
        document.undoManager?.undo()
        XCTAssertEqual(widget.widgetStringValue, "")
        XCTAssertFalse(document.isDocumentEdited)
        document.undoManager?.redo()
        XCTAssertEqual(widget.widgetStringValue, "Alice")
        XCTAssertTrue(document.isDocumentEdited)
        let reopened = PDFDocument(data: serialized)
        XCTAssertEqual(reopened?.page(at: 0)?.annotations.first?.widgetStringValue, "Alice")
    }

    func testLocalOCROutputIsReopenable() async throws {
        let document = PDFEditorDocument()
        try document.read(from: makeOCRFixtureData(), ofType: "com.adobe.pdf")

        let recognizedData = try await document.recognizedTextData()
        let recognizedDocument = PDFDocument(data: recognizedData)

        XCTAssertEqual(recognizedDocument?.pageCount, document.pageCount)
        XCTAssertFalse(recognizedDocument?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    func testCopyIsReopenableAndDoesNotChangeDocumentURL() throws {
        let document = try makeEditorDocument(pageCount: 2)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("folio-test-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: destination) }

        try document.writeCopy(to: destination)

        XCTAssertEqual(PDFDocument(url: destination)?.pageCount, 2)
        XCTAssertNil(document.fileURL)
    }

    private func makeEditorDocument(pageCount: Int) throws -> PDFEditorDocument {
        let document = PDFEditorDocument()
        try document.read(from: makeDocumentData(pageCount: pageCount), ofType: "com.adobe.pdf")
        return document
    }

    private func makeTaggedEditorDocument(pageCount: Int) throws -> PDFEditorDocument {
        let pdf = PDFDocument()
        for index in 0..<pageCount {
            let page = PDFPage()
            let tag = PDFAnnotation(bounds: CGRect(x: 20, y: 20, width: 80, height: 20), forType: .text, withProperties: nil)
            tag.contents = "page-\(index)"
            page.addAnnotation(tag)
            pdf.insert(page, at: pdf.pageCount)
        }
        guard let data = pdf.dataRepresentation() else { throw FolioError.noPDFData }
        let document = PDFEditorDocument()
        try document.read(from: data, ofType: "com.adobe.pdf")
        return document
    }

    private func makeFormData() throws -> Data {
        let pdf = PDFDocument()
        let page = PDFPage()
        let widget = PDFAnnotation(bounds: CGRect(x: 80, y: 600, width: 300, height: 40), forType: .widget, withProperties: nil)
        widget.widgetFieldType = .text
        widget.fieldName = "name"
        widget.widgetStringValue = ""
        widget.font = NSFont.systemFont(ofSize: 18)
        page.addAnnotation(widget)
        pdf.insert(page, at: 0)
        guard let data = pdf.dataRepresentation() else { throw FolioError.noPDFData }
        return data
    }

    private func makeDuplicateFormData() throws -> Data {
        let pdf = PDFDocument()
        for _ in 0..<2 {
            let page = PDFPage()
            let widget = PDFAnnotation(bounds: CGRect(x: 80, y: 600, width: 300, height: 40), forType: .widget, withProperties: nil)
            widget.widgetFieldType = .text
            widget.fieldName = "same"
            widget.widgetStringValue = ""
            widget.removeValue(forAnnotationKey: .name)
            page.addAnnotation(widget)
            pdf.insert(page, at: pdf.pageCount)
        }
        guard let data = pdf.dataRepresentation() else { throw FolioError.noPDFData }
        return data
    }

    private func makeRichFormData() throws -> Data {
        let pdf = PDFDocument()
        let page = PDFPage()

        let checkbox = PDFAnnotation(bounds: CGRect(x: 80, y: 600, width: 32, height: 32), forType: .widget, withProperties: nil)
        checkbox.widgetFieldType = .button
        checkbox.widgetControlType = PDFWidgetControlType(rawValue: 2)!
        checkbox.fieldName = "agree"
        checkbox.buttonWidgetStateString = "Yes"
        checkbox.buttonWidgetState = PDFWidgetCellState(rawValue: 1)!
        page.addAnnotation(checkbox)

        let radio = PDFAnnotation(bounds: CGRect(x: 80, y: 540, width: 32, height: 32), forType: .widget, withProperties: nil)
        radio.widgetFieldType = .button
        radio.widgetControlType = PDFWidgetControlType(rawValue: 1)!
        radio.fieldName = "choice"
        radio.buttonWidgetStateString = "A"
        radio.buttonWidgetState = PDFWidgetCellState(rawValue: 0)!
        page.addAnnotation(radio)

        let secondRadio = PDFAnnotation(bounds: CGRect(x: 130, y: 540, width: 32, height: 32), forType: .widget, withProperties: nil)
        secondRadio.widgetFieldType = .button
        secondRadio.widgetControlType = PDFWidgetControlType(rawValue: 1)!
        secondRadio.fieldName = "choice"
        secondRadio.buttonWidgetStateString = "B"
        secondRadio.buttonWidgetState = PDFWidgetCellState(rawValue: 1)!
        page.addAnnotation(secondRadio)

        let pushButton = PDFAnnotation(bounds: CGRect(x: 80, y: 430, width: 120, height: 32), forType: .widget, withProperties: nil)
        pushButton.widgetFieldType = .button
        pushButton.widgetControlType = PDFWidgetControlType(rawValue: 0)!
        pushButton.fieldName = "submit"
        pushButton.caption = "Submit"
        page.addAnnotation(pushButton)

        let choice = PDFAnnotation(bounds: CGRect(x: 80, y: 480, width: 220, height: 32), forType: .widget, withProperties: nil)
        choice.widgetFieldType = .choice
        choice.fieldName = "color"
        choice.choices = ["Red", "Blue"]
        choice.widgetStringValue = "Blue"
        page.addAnnotation(choice)

        pdf.insert(page, at: 0)
        guard let data = pdf.dataRepresentation() else { throw FolioError.noPDFData }
        return data
    }

    private enum DragFinish {
        case mouseUp
        case cancel
    }

    private func makeAnnotationDragFixture() throws -> (
        document: PDFEditorDocument,
        annotation: PDFAnnotation,
        view: FolioPDFView,
        window: NSWindow,
        start: CGPoint,
        end: CGPoint
    ) {
        let document = try makeEditorDocument(pageCount: 1)
        guard let page = document.pdfDocument?.page(at: 0) else { throw FolioError.unreadablePDF }
        let annotation = PDFAnnotation(bounds: CGRect(x: 80, y: 120, width: 120, height: 60), forType: .ink, withProperties: nil)
        page.addAnnotation(annotation)
        document.markCurrentContentAsLoaded()

        let view = FolioPDFView(frame: NSRect(x: 0, y: 0, width: 612, height: 792))
        view.editorDocument = document
        view.autoScales = false
        view.scaleFactor = 1
        view.document = document.pdfDocument
        view.layoutDocumentView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 612, height: 792), styleMask: [], backing: .buffered, defer: false)
        window.contentView = view
        window.displayIfNeeded()

        let annotationCenter = CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)
        let start = view.convert(annotationCenter, from: page)
        let end = CGPoint(x: start.x + 90, y: start.y + 70)
        return (document, annotation, view, window, start, end)
    }

    private func sendAnnotationDrag(
        _ fixture: (document: PDFEditorDocument, annotation: PDFAnnotation, view: FolioPDFView, window: NSWindow, start: CGPoint, end: CGPoint),
        finish: DragFinish,
        beginOCRBeforeFinish: Bool = false
    ) throws {
        let mouseDown = try makeMouseEvent(.leftMouseDown, at: fixture.start, in: fixture.view, window: fixture.window, number: 1)
        let mouseDragged = try makeMouseEvent(.leftMouseDragged, at: fixture.end, in: fixture.view, window: fixture.window, number: 2)
        fixture.view.mouseDown(with: mouseDown)
        fixture.view.mouseDragged(with: mouseDragged)

        if beginOCRBeforeFinish {
            XCTAssertTrue(fixture.document.beginOCR())
        }
        defer {
            if beginOCRBeforeFinish {
                fixture.document.endOCR()
            }
        }

        switch finish {
        case .mouseUp:
            let mouseUp = try makeMouseEvent(.leftMouseUp, at: fixture.end, in: fixture.view, window: fixture.window, number: 3)
            fixture.view.mouseUp(with: mouseUp)
        case .cancel:
            fixture.view.cancelOperation(nil)
        }
    }

    private func makeMouseEvent(
        _ type: NSEvent.EventType,
        at point: CGPoint,
        in view: NSView,
        window: NSWindow,
        number: Int
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: view.convert(point, to: nil),
            modifierFlags: [],
            timestamp: TimeInterval(number) / 10,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: number,
            clickCount: 1,
            pressure: 1
        ))
    }

    private func makePDFDocument(pageCount: Int) throws -> PDFDocument {
        let data = try makeDocumentData(pageCount: pageCount)
        guard let document = PDFDocument(data: data) else { throw FolioError.unreadablePDF }
        return document
    }

    private func makeSearchableTextData(pageCount: Int) throws -> Data {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw FolioError.noPDFData
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20),
            .foregroundColor: NSColor.black
        ]
        for index in 0..<pageCount {
            context.beginPDFPage(nil)
            let graphics = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            NSAttributedString(
                string: "section res judicata section page \(index + 1)",
                attributes: attributes
            ).draw(at: CGPoint(x: 60, y: 700))
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    private func makeOCRFixtureData() throws -> Data {
        let width = 1_200
        let height = 800
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw FolioError.noPDFData
        }

        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 42),
            .foregroundColor: NSColor.black
        ]
        NSAttributedString(string: "Folio OCR fixture line one", attributes: attributes)
            .draw(at: CGPoint(x: 80, y: 600))
        NSAttributedString(string: "Local text recognition should preserve this line.", attributes: attributes)
            .draw(at: CGPoint(x: 80, y: 500))
        NSGraphicsContext.restoreGraphicsState()

        guard let image = context.makeImage(),
              let page = PDFPage(image: NSImage(cgImage: image, size: NSSize(width: width, height: height))) else {
            throw FolioError.noPDFData
        }
        let document = PDFDocument()
        document.insert(page, at: 0)
        guard let data = document.dataRepresentation() else { throw FolioError.noPDFData }
        return data
    }

    private func makeDocumentData(pageCount: Int) throws -> Data {
        let pdf = PDFDocument()
        for _ in 0..<pageCount {
            pdf.insert(PDFPage(), at: pdf.pageCount)
        }
        guard let data = pdf.dataRepresentation() else {
            throw FolioError.noPDFData
        }
        return data
    }
}
