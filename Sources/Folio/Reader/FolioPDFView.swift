import AppKit
import PDFKit

@MainActor
final class FolioPDFView: PDFView {
    weak var editorDocument: PDFEditorDocument?

    private struct AnnotationDrag {
        let annotation: PDFAnnotation
        let page: PDFPage
        let startPoint: CGPoint
        let originalBounds: CGRect
        let pageBounds: CGRect
        let startingRevision: Int
    }

    private var annotationDrag: AnnotationDrag?
    private var pushedDragCursor = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidResignActive),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("FolioPDFView is created programmatically")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            cancelAnnotationDrag()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        guard event.buttonNumber == 0,
              let drag = makeAnnotationDrag(for: event) else {
            super.mouseDown(with: event)
            return
        }
        annotationDrag = drag
        NSCursor.closedHand.push()
        pushedDragCursor = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag = annotationDrag else {
            super.mouseDragged(with: event)
            return
        }
        let currentPoint = convert(event.locationInWindow, from: nil)
        let pagePoint = convert(currentPoint, to: drag.page)
        let delta = CGPoint(
            x: pagePoint.x - drag.startPoint.x,
            y: pagePoint.y - drag.startPoint.y
        )
        let nextBounds = Self.translatedBounds(
            drag.originalBounds,
            by: delta,
            within: drag.pageBounds
        )
        guard nextBounds != drag.annotation.bounds else { return }
        drag.annotation.bounds = nextBounds
        annotationsChanged(on: drag.page)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag = annotationDrag else {
            super.mouseUp(with: event)
            return
        }
        finishAnnotationDrag(drag)
    }

    override func cancelOperation(_ sender: Any?) {
        guard annotationDrag != nil else {
            super.cancelOperation(sender)
            return
        }
        cancelAnnotationDrag()
    }

    @objc private func applicationDidResignActive() {
        cancelAnnotationDrag()
    }

    static func translatedBounds(_ bounds: CGRect, by delta: CGPoint, within pageBounds: CGRect) -> CGRect {
        var translated = bounds.offsetBy(dx: delta.x, dy: delta.y)
        if translated.width <= pageBounds.width {
            translated.origin.x = min(
                max(translated.origin.x, pageBounds.minX),
                pageBounds.maxX - translated.width
            )
        } else {
            translated.origin.x = pageBounds.minX
        }
        if translated.height <= pageBounds.height {
            translated.origin.y = min(
                max(translated.origin.y, pageBounds.minY),
                pageBounds.maxY - translated.height
            )
        } else {
            translated.origin.y = pageBounds.minY
        }
        return translated
    }

    private func makeAnnotationDrag(for event: NSEvent) -> AnnotationDrag? {
        guard let editorDocument,
              editorDocument.canAnnotate,
              !editorDocument.isOCRInProgress,
              let pagePoint = pagePoint(for: event),
              let annotation = pagePoint.page.annotation(at: pagePoint.point),
              Self.isMovable(annotation) else {
            return nil
        }
        return AnnotationDrag(
            annotation: annotation,
            page: pagePoint.page,
            startPoint: pagePoint.point,
            originalBounds: annotation.bounds,
            pageBounds: pagePoint.page.bounds(for: .cropBox),
            startingRevision: editorDocument.revision
        )
    }

    private func pagePoint(for event: NSEvent) -> (page: PDFPage, point: CGPoint)? {
        let viewPoint = convert(event.locationInWindow, from: nil)
        guard let page = page(for: viewPoint, nearest: false) else { return nil }
        return (page, convert(viewPoint, to: page))
    }

    private func finishAnnotationDrag(_ drag: AnnotationDrag, commit: Bool = true) {
        defer {
            annotationDrag = nil
            if pushedDragCursor {
                NSCursor.pop()
                pushedDragCursor = false
            }
            needsDisplay = true
        }
        guard commit,
              let editorDocument,
              drag.annotation.bounds != drag.originalBounds else {
            drag.annotation.bounds = drag.originalBounds
            annotationsChanged(on: drag.page)
            return
        }

        let finalBounds = drag.annotation.bounds
        let committed = editorDocument.moveAnnotation(
            drag.annotation,
            on: drag.page,
            from: drag.originalBounds,
            to: finalBounds,
            expectedRevision: drag.startingRevision
        )
        if !committed {
            drag.annotation.bounds = drag.originalBounds
        }
        annotationsChanged(on: drag.page)
    }

    private func cancelAnnotationDrag() {
        guard let drag = annotationDrag else { return }
        finishAnnotationDrag(drag, commit: false)
    }

    private static func isMovable(_ annotation: PDFAnnotation) -> Bool {
        switch annotation.type {
        case "Ink", "Highlight", "Underline", "StrikeOut", "FreeText", "Text":
            return true
        default:
            return false
        }
    }
}
