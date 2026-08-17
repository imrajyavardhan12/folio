# Accessibility

Accessibility is a product requirement, not a release-day pass. Folio combines native AppKit controls with SwiftUI surfaces and PDFKit's document view.

## Current support

- Native menus and standard keyboard shortcuts for common document commands.
- AppKit toolbar controls with accessibility roles and labels for navigation, page number, zoom, search, markup, and actions.
- A native search field with result status and next/previous navigation.
- Labeled page navigation, page count, sidebar mode, and popup controls.
- A Form Fields inspector with real text fields, choice pickers, checkboxes, and radio controls, each labeled with field and page context.
- Explicit state and cancellation messaging for OCR.
- Unsupported form widget types are identified as unsupported rather than presented as misleading editable controls.

## Current limitations

PDFView-native page-widget Tab/Shift-Tab/Space traversal, choice navigation, and VoiceOver behavior depend partly on PDFKit and require display-backed verification. The inspector is the functional keyboard/accessibility fallback while that behavior is being validated.

VoiceOver traversal of the complete hosted reader, thumbnail list, outline, and search-result surfaces also needs a dedicated display-backed pass. Headless accessibility inspection is useful for roles and labels but cannot prove the full user experience.

## Contribution expectations

New controls should have:

- A meaningful accessibility label and value.
- Correct enabled/disabled state and selection traits.
- Keyboard access and a visible focus path.
- An explanation when a PDF permission or lifecycle state blocks an action.
- A test or manual validation note when behavior depends on AppKit, PDFKit, or VoiceOver runtime behavior.

Do not claim VoiceOver or keyboard support solely from SwiftUI source annotations. Verify the resulting accessibility tree and interaction whenever a display is available.
