import AppKit

struct SignatureDrawing {
    let strokes: [[CGPoint]]
    let canvasSize: CGSize
}

@MainActor
private final class SignatureCanvasView: NSView {
    private(set) var strokes: [[CGPoint]] = []
    private var activeStroke: [CGPoint] = []
    var onDrawingChanged: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        setAccessibilityRole(.image)
        setAccessibilityLabel("Signature drawing area")
    }

    required init?(coder: NSCoder) {
        fatalError("Signature canvas is created programmatically")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        NSColor.black.setStroke()
        for stroke in allStrokes {
            guard let first = stroke.first else { continue }
            let path = NSBezierPath()
            path.lineWidth = 2.4
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: first)
            for point in stroke.dropFirst() {
                path.line(to: point)
            }
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        activeStroke = [convert(event.locationInWindow, from: nil)]
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        activeStroke.append(convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        activeStroke.append(convert(event.locationInWindow, from: nil))
        if !activeStroke.isEmpty {
            strokes.append(activeStroke)
        }
        activeStroke.removeAll()
        needsDisplay = true
        onDrawingChanged?()
    }

    func clear() {
        strokes.removeAll()
        activeStroke.removeAll()
        needsDisplay = true
        onDrawingChanged?()
    }

    var drawing: SignatureDrawing {
        SignatureDrawing(strokes: allStrokes, canvasSize: bounds.size)
    }

    private var allStrokes: [[CGPoint]] {
        activeStroke.isEmpty ? strokes : strokes + [activeStroke]
    }
}

@MainActor
final class SignaturePanelView: NSView {
    private let canvas: SignatureCanvasView
    private let clearButton: NSButton
    private let useButton: NSButton
    private let onCancel: () -> Void
    private let onUse: (SignatureDrawing) -> Void

    init(onCancel: @escaping () -> Void, onUse: @escaping (SignatureDrawing) -> Void) {
        self.onCancel = onCancel
        self.onUse = onUse
        canvas = SignatureCanvasView(frame: NSRect(x: 0, y: 0, width: 420, height: 160))
        clearButton = NSButton(title: "Clear", target: nil, action: nil)
        useButton = NSButton(title: "Use Signature", target: nil, action: nil)
        super.init(frame: .zero)

        let title = NSTextField(labelWithString: "Draw your signature")
        title.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        let detail = NSTextField(labelWithString: "This creates a visual ink annotation. It is not a cryptographic certificate.")
        detail.font = NSFont.systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byWordWrapping

        clearButton.target = self
        clearButton.action = #selector(clearSignature)
        clearButton.isEnabled = false
        clearButton.setAccessibilityLabel("Clear signature")
        useButton.target = self
        useButton.action = #selector(useSignature)
        useButton.bezelStyle = .rounded
        useButton.keyEquivalent = "\r"
        useButton.setAccessibilityLabel("Use signature")
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelSignature))
        cancelButton.setAccessibilityLabel("Cancel signature")
        cancelButton.keyEquivalent = "\u{1b}"

        canvas.onDrawingChanged = { [weak self] in
            self?.clearButton.isEnabled = !(self?.canvas.drawing.strokes.isEmpty ?? true)
            self?.useButton.isEnabled = !(self?.canvas.drawing.strokes.isEmpty ?? true)
        }

        let buttons = NSStackView(views: [clearButton, NSView(), cancelButton, useButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.setHuggingPriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [title, detail, canvas, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
            canvas.widthAnchor.constraint(equalToConstant: 420),
            canvas.heightAnchor.constraint(equalToConstant: 160),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Signature panel is created programmatically")
    }

    @objc private func clearSignature() {
        canvas.clear()
    }

    @objc private func cancelSignature() {
        onCancel()
    }

    @objc private func useSignature() {
        guard !canvas.drawing.strokes.isEmpty else { return }
        onUse(canvas.drawing)
    }
}
