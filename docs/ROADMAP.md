# Roadmap and status

Folio is an early-stage open-source project. The core reader and document workflow are useful today, but this is not a claim of feature parity with Acrobat or Preview.

## Working today

- Native PDF windows with Finder/open-panel, drag-and-drop, recent documents, Save, Save As, Revert, close/termination handling, and printing.
- Continuous, single-page, and two-page reading modes with fit-width, fit-page, actual-size, zoom, page navigation, thumbnails, and outlines.
- Asynchronous search with snippets, match navigation, selection, and stale-session protection.
- Page insertion, extraction, reordering, rotation, duplication, and deletion with undo where exposed.
- Highlight, underline, strikethrough, free-text, notes, and visual ink signatures with a shared color palette and draggable markup placement.
- Local PDFKit OCR with progress, cooperative cancellation, revision protection, and lifecycle guards.
- Form filling through PDFKit widgets and the keyboard-accessible Form Fields inspector.
- Password handling and permission-aware operation gating.

## Near-term priorities

1. Display-backed validation of PDFView-native form Tab/Shift-Tab/Space traversal and choice navigation.
2. VoiceOver validation and refinement across the reader, page sidebar, search results, and form controls.
3. Rendered text and choice widget appearance checks after Save/Reopen.
4. Multi-window Save, Revert, close, and sheet-routing UI tests.
5. Repeatable performance and memory measurements for large documents and thumbnail scrolling.
6. Public release packaging, signing, notarization, and distribution guidance.

## Deliberate future decisions

- Editing existing PDF text.
- Redaction with verifiable removal semantics.
- Certified digital signatures and trust-chain handling.
- Broader form widget support beyond the inspector's text, choice, checkbox, and radio controls.

These features should be designed and tested before controls are exposed. Folio will prefer an honest limitation to a button that appears to work but cannot preserve PDF semantics.

## How to influence the roadmap

Open an issue with the user workflow, PDF characteristics, expected Mac behavior, accessibility needs, and privacy constraints. Small, testable vertical slices are preferred over broad feature checklists.
