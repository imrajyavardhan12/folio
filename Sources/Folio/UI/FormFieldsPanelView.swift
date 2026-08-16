import AppKit
import SwiftUI

@MainActor
final class FormFieldsPanelController: NSWindowController, NSWindowDelegate {
    init(document: PDFEditorDocument) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 500),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Form Fields"
        panel.isFloatingPanel = true
        panel.minSize = NSSize(width: 360, height: 300)
        super.init(window: panel)
        panel.delegate = self
        panel.contentView = NSHostingView(
            rootView: FormFieldsPanelView(document: document) { [weak self] in
                self?.dismiss()
            }
        )
    }

    required init?(coder: NSCoder) {
        fatalError("Form fields panels are created programmatically")
    }

    func present(from parent: NSWindow) {
        guard let window else { return }
        if window.sheetParent == nil {
            parent.beginSheet(window, completionHandler: nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        guard let window else { return }
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let parent = window?.sheetParent, let window {
            parent.endSheet(window)
        }
    }
}

private struct FormFieldsPanelView: View {
    @ObservedObject var document: PDFEditorDocument
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Form Fields")
                        .font(.title3.weight(.semibold))
                    Text("Keyboard-accessible controls for this PDF")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            if document.isOCRInProgress {
                Label("Form editing is paused while text recognition runs.", systemImage: "hourglass")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            } else if document.pdfDocument?.isLocked == true {
                Label("Unlock the PDF to edit its form fields.", systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            } else if document.formEditingDenied {
                Label("Form filling is disabled by this PDF's permissions.", systemImage: "lock.doc")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            } else {
                Text("Changes are part of the document and can be undone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }

            let fields = document.formFieldDescriptors()
            if fields.isEmpty {
                ContentUnavailableView("No form fields", systemImage: "rectangle.and.pencil.and.ellipsis", description: Text("This PDF does not expose editable form fields."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(fields) { field in
                            FormFieldRow(document: document, field: field)
                        }
                    }
                    .padding(18)
                }
            }
        }
        .frame(minWidth: 360, minHeight: 300)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct FormFieldRow: View {
    @ObservedObject var document: PDFEditorDocument
    let field: PDFEditorDocument.FormFieldDescriptor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(field.label)
                    .font(.callout.weight(.medium))
                Spacer()
                Text("Page \(field.pageIndex + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            switch field.kind {
            case .text:
                TextField("", text: textBinding)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(field.label)
                    .disabled(!document.canEditForms)
            case .choice:
                if field.choices.isEmpty {
                    Text("No choices available")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(field.label, selection: textBinding) {
                        ForEach(field.choices, id: \.self) { choice in
                            Text(choice).tag(choice)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(field.label)
                    .disabled(!document.canEditForms)
                }
            case .checkbox:
                Toggle("", isOn: buttonBinding)
                    .toggleStyle(.checkbox)
                    .accessibilityLabel(field.label)
                    .disabled(!document.canEditForms)
            case .radio:
                Button {
                    document.updateFormField(field, isOn: true)
                } label: {
                    Label(
                        document.formFieldIsOn(field) ? "Selected" : "Select",
                        systemImage: document.formFieldIsOn(field) ? "largecircle.fill.circle" : "circle"
                    )
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(field.label)
                .accessibilityValue(document.formFieldIsOn(field) ? "Selected" : "Not selected")
                .accessibilityAddTraits(document.formFieldIsOn(field) ? .isSelected : [])
                .disabled(!document.canEditForms)
            case .unsupported:
                Text("This field type is not editable in the inspector.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { document.formFieldValue(for: field) },
            set: { document.updateFormField(field, stringValue: $0) }
        )
    }

    private var buttonBinding: Binding<Bool> {
        Binding(
            get: { document.formFieldIsOn(field) },
            set: { document.updateFormField(field, isOn: $0) }
        )
    }
}
