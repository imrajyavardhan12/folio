# Architecture

Folio is a native macOS document application. `NSDocument` owns the file and edit lifecycle; SwiftUI describes many surfaces; AppKit owns windows, menus, toolbars, panels, printing, and accessibility-sensitive bridges; PDFKit owns PDF rendering and PDF primitives.

## Ownership layers

```text
NSApplication / AppDelegate
        |
        +-- NSDocumentController
                |
                +-- PDFEditorDocument  (one PDF and its lifecycle)
                        |
                        +-- PDFWindowController (one document window)
                                |
                                +-- DocumentViewState / PDFViewModel
                                        |
                                        +-- PDFView + SwiftUI reader surfaces
```

A document can have multiple windows. Commands are routed to the owning document window, including when a password, form, or other sheet is key. The app does not use the globally key window as an unqualified document lookup.

## Document lifecycle

`PDFEditorDocument` loads a `PDFDocument`, installs it on the main actor, tracks a semantic content fingerprint, and lets `NSDocument` manage Save, Save As, Revert, recent documents, close prompts, and termination. Native writes use PDFKit serialization through an atomic safe-write boundary. The saved fingerprint is updated only after a successful write, so a failed save cannot silently clear the dirty state.

Page operations, annotations, form edits, and OCR replacement update the document revision and participate in undo/redo where exposed. Form state is flushed before serialization, page mutations, installation of a replacement document, close, and termination.

## Forms and identity safety

PDFKit widgets remain the source of truth for rendering and native page interaction. Folio also provides a Form Fields inspector with real text fields, choice pickers, checkboxes, and radio controls as a keyboard/accessibility fallback.

Inspector descriptors use a generation-scoped identity tied to the widget annotation rather than a page/array position. Page reordering preserves valid bindings. Descriptors from a replaced document and ambiguous duplicate identities fail safely instead of mutating a different widget. Text typing is coalesced into a per-field undo group.

## OCR and concurrency

OCR is local and uses PDFKit's `saveTextFromOCROption`. Recognition is guarded by a document-level operation state:

- Page, annotation, form, undo, save, revert, and unrelated replacement mutations are blocked while recognition runs.
- The PDF view is hidden and interaction is disabled while OCR is active.
- Cancel is cooperative because PDFKit does not expose fine-grained serialization cancellation.
- Close and quit are refused while recognition is active.
- Replacement output is accepted only if the starting document revision still matches.

This prevents a late OCR result from overwriting edits made during recognition.

## Permissions and privacy

Restricted PDFs remain readable and navigable. Folio gates only the operation covered by the PDF permission, such as editing pages, filling forms, adding markup, extracting pages, or printing.

Rendering, search, page operations, serialization, and OCR run locally through Apple frameworks. Folio has no document cloud service or web runtime.

## Native bridges and boundaries

`PDFReaderRepresentable` embeds the `FolioPDFView`/`PDFView` bridge in SwiftUI. `FolioPDFView` hit-tests movable markup annotations in page coordinates, previews a drag, and commits one undoable document mutation on mouse-up. The native toolbar and menus are AppKit controls so standard Mac commands, accessibility roles, popup behavior, color selection, and window routing remain reliable. `FolioObjCBridge` contains only the Objective-C callback shim required by `NSDocument`.

## Explicit product boundaries

Visual signature annotations are deliberately non-cryptographic. Existing-text editing, redaction, and certified digital signatures are not exposed as incomplete or misleading controls; they remain future product decisions.
