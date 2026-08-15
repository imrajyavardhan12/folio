import SwiftUI

struct SignatureDrawing {
    let strokes: [[CGPoint]]
    let canvasSize: CGSize
}

struct SignatureSheetView: View {
    let onCancel: () -> Void
    let onUse: (SignatureDrawing) -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var activeStroke: [CGPoint] = []
    private let canvasSize = CGSize(width: 420, height: 160)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Draw your signature")
                    .font(.title3.weight(.semibold))
                Text("This creates a visual ink annotation. It is not a cryptographic certificate.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                Canvas { context, _ in
                    for stroke in allStrokes {
                        guard let first = stroke.first else { continue }
                        var path = Path()
                        path.move(to: first)
                        for point in stroke.dropFirst() {
                            path.addLine(to: point)
                        }
                        context.stroke(
                            path,
                            with: .color(.black),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
                .frame(width: canvasSize.width, height: canvasSize.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            activeStroke.append(value.location)
                        }
                        .onEnded { _ in
                            if !activeStroke.isEmpty {
                                strokes.append(activeStroke)
                                activeStroke = []
                            }
                        }
                )
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
            .accessibilityLabel("Signature drawing area")

            HStack {
                Button("Clear") {
                    strokes.removeAll()
                    activeStroke.removeAll()
                }
                .disabled(strokes.isEmpty && activeStroke.isEmpty)
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Use Signature") {
                    var completed = strokes
                    if !activeStroke.isEmpty { completed.append(activeStroke) }
                    onUse(SignatureDrawing(strokes: completed, canvasSize: canvasSize))
                }
                .buttonStyle(.borderedProminent)
                .disabled(strokes.isEmpty && activeStroke.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 470)
    }

    private var allStrokes: [[CGPoint]] {
        activeStroke.isEmpty ? strokes : strokes + [activeStroke]
    }
}
