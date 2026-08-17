# Development guide

## Project shape

Folio is a Swift Package Manager executable target that is assembled into a native `.app` bundle by the Makefile.

- `Sources/Folio/App` — application entry point, menus, document-controller routing, and lifecycle.
- `Sources/Folio/Document` — `NSDocument` ownership, PDF serialization, permissions, page operations, forms, OCR, and undo state.
- `Sources/Folio/UI` — native windows, toolbar, panels, welcome state, signatures, and SwiftUI surfaces.
- `Sources/Folio/Reader` — PDFKit view bridge, navigation, zoom, search, thumbnails, and reader state.
- `Sources/Folio/Models` — shared reader and operation state.
- `Sources/FolioObjCBridge` — the narrow Objective-C bridge needed for an `NSDocument` close callback that Swift cannot express safely.
- `Tests/FolioTests` — document, persistence, search, form, annotation, and OCR regression coverage.

See [the architecture guide](docs/ARCHITECTURE.md) for the ownership and concurrency model.

## Toolchain

Folio targets macOS 14.0 and is developed with Xcode 26.6 and Swift 6.x. Use the full Xcode developer directory:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer make test
```

If `swift` or `xcodebuild` resolves to Command Line Tools, set `DEVELOPER_DIR` for the command or export it in your shell.

## Local workflow

1. Create or update a focused local PDF fixture.
2. Add a regression test for document integrity or lifecycle behavior.
3. Implement the smallest native change that satisfies the workflow.
4. Build and run the app with `make run`.
5. Exercise the workflow through menus, shortcuts, keyboard navigation, and accessibility inspection where possible.
6. Run the full validation commands before committing.

Use only test documents that contain no private information. Generated fixtures belong outside the repository unless they are small, deterministic, and intentionally part of the test suite.

## Validation expectations

The automated suite should cover:

- Reopenability and page-count/page-order integrity after writes.
- Failed-save behavior and dirty-state preservation.
- Undo/redo across mixed page, annotation, and form edits.
- Permission gates for restricted PDFs.
- Async search replacement and stale callback behavior.
- OCR cancellation, mutation protection, and replacement validation.
- Form identity, widget appearance, and stale-document safety.

Display-backed checks are still important for PDFKit-native form traversal, VoiceOver, rendered widget appearance, and multi-window behavior. When those cannot run in CI or a headless session, document them as explicit limitations rather than treating source inspection as proof.

## Release bundle

`make build` creates `Folio.app` with the executable, `Info.plist`, and icon resources. The Makefile applies ad-hoc signing for local execution. Release distribution signing and notarization are not yet part of this repository.
