# Folio

Folio is a native, local-first PDF workspace for macOS. It uses AppKit, SwiftUI, PDFKit, and on-device PDFKit OCR rather than a web runtime or document cloud service.

> Folio is an early-stage open-source project. Start with the [development guide](DEVELOPMENT.md), [architecture](docs/ARCHITECTURE.md), and [roadmap](docs/ROADMAP.md).

## Requirements

- macOS 14.0 or newer
- Xcode 26.6 (or a compatible Xcode with the macOS SDK)
- Swift 6.x

The repository uses Swift Package Manager so it can be opened directly in Xcode without generated project files. The Makefile uses `/Applications/Xcode.app/Contents/Developer` explicitly because some machines select Command Line Tools with `xcode-select`.

## Documentation

- [Development guide](DEVELOPMENT.md) — setup, project shape, testing, and validation.
- [Architecture](docs/ARCHITECTURE.md) — ownership, lifecycle, concurrency, and PDFKit boundaries.
- [Roadmap and status](docs/ROADMAP.md) — current capabilities, priorities, and deliberate future decisions.
- [Accessibility](docs/ACCESSIBILITY.md) — supported controls, limitations, and contribution expectations.
- [Privacy](docs/PRIVACY.md) — local processing and data-handling boundaries.
- [Security](SECURITY.md) — vulnerability reporting and project scope.
- [Contributing](CONTRIBUTING.md) — pull requests, tests, and issue reports.
- [Changelog](CHANGELOG.md) — release history.

## Build and run

```sh
make debug       # build a debug Folio.app bundle
make run         # build, then launch Folio.app
make test        # run document integrity and workflow tests
make build       # release app bundle
make install     # copy Folio.app to ~/Applications
```

To open a PDF from the shell:

```sh
open -a Folio.app path/to/document.pdf
```

## Current capabilities

- Native PDF document windows, Finder/open-panel opening, recent documents, Save/Save As, safe close/termination handling, and printing.
- PDFKit reading with continuous, single-page, and two-page modes, fit-width/page, actual-size and zoom controls, page navigation, outline navigation, text selection/copy, and password prompts.
- Pages sidebar with lazy cached thumbnails, multi-selection, drag reordering, rotation, deletion, duplication, insertion from another PDF, extraction, and undo/redo.
- Debounced cancellable PDFKit search with match highlighting, result snippets, next/previous navigation, and result selection.
- Highlight, underline, strikethrough, prompted text boxes, prompted page notes, and drawn visual signature ink annotations with a color palette and draggable placement (explicitly not cryptographic signing).
- Local OCR through PDFKit's `saveTextFromOCROption`; recognized text is embedded as selectable text without uploading the document.

## Architecture

- `PDFEditorDocument`: `NSDocument` ownership, serialization, permissions, page mutations, OCR replacement, safe-copy writing, and undo snapshots.
- `PDFWindowController`: native `NSWindow`, AppKit-accessible toolbar, password flow, and SwiftUI document hosting.
- `DocumentViewState` / `PDFViewModel`: main-actor reader state, PDFKit view bridge, navigation, zoom, search, annotations, and page selection.
- SwiftUI views: welcome surface, reader layout, sidebar, thumbnail cache, outline, search bar, toolbar, and progress/error states.
- Tests exercise reopenability and page-count integrity after mutation, extraction, insertion, undo/redo, safe copying, asynchronous search, and OCR serialization.

## Privacy

Folio has no network document service. PDF rendering, search, page operations, and OCR run locally using Apple frameworks. OCR is explicit and only runs when the user invokes it.
