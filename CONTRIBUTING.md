# Contributing to Folio

Thank you for helping make Folio a dependable, native PDF workspace for macOS. Folio is intentionally local-first and uses AppKit, SwiftUI, PDFKit, and small native bridges rather than a web runtime.

## Before you start

- macOS 14.0 or newer
- Xcode 26.6 (or a compatible Xcode with the macOS SDK)
- Swift 6.x
- A local PDF fixture that you are allowed to use when testing document behavior

The repository uses Swift Package Manager. The Makefile explicitly selects Xcode because some machines default to Command Line Tools:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

## Build and test

```sh
make debug       # build a debug Folio.app bundle
make run         # build and launch the debug app
make test        # run the XCTest suite
make build       # build a release app bundle
make install     # install the bundle to ~/Applications
```

Before opening a pull request, run:

```sh
make test && make build
plutil -lint Folio.app/Contents/Info.plist
git diff --check
```

## What we value

- Native macOS behavior over web-style abstractions.
- Local processing and clear privacy boundaries.
- Real controls and honest capability labels; do not add fake or silently unsupported actions.
- Reversible document changes with reliable undo/redo and safe serialization.
- Accessibility as part of the feature, including keyboard and VoiceOver behavior.
- Small, focused changes with regression tests for document integrity and lifecycle edges.

## Pull requests

Please include:

1. The user workflow or bug being addressed.
2. The design or lifecycle invariant the change preserves.
3. Tests and manual validation performed.
4. Any display-backed, VoiceOver, or PDFKit limitations that remain.

Keep user-facing behavior, documentation, and tests in the same change when practical. Do not include private PDFs, credentials, crash logs with personal data, or generated build products.

## Reporting issues

Include the macOS version, Xcode/SDK version when relevant, Folio version or commit, reproduction steps, expected behavior, actual behavior, and whether the PDF is encrypted, permission-restricted, malformed, or contains forms. Redact sensitive document content before attaching anything.
