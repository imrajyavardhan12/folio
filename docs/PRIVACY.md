# Privacy

Folio is designed for local, everyday PDF work.

- PDF rendering, selection, search, page operations, serialization, and OCR use local Apple frameworks.
- OCR is explicit and uses PDFKit's on-device text recognition path; documents are not uploaded to a Folio service.
- Folio has no document cloud backend, account system, analytics service, or web runtime.
- Files are read from and written to locations chosen through normal macOS document panels and file handling.
- Passwords are passed to PDFKit for the active document and are not stored by Folio.
- Visual signatures are stored as PDF ink annotations. They are not cryptographic signatures and do not provide certificate-based identity or tamper evidence.

Folio cannot control system-level behavior outside the app, such as macOS file-provider extensions, security software, backups, or cloud folders selected by the user. For sensitive work, use a local folder and review the permissions of the files and folders you open.

## Reporting a privacy or security issue

Please do not post sensitive PDFs, passwords, personal data, or exploit details in a public issue. Follow the private reporting guidance in [SECURITY.md](../SECURITY.md) with a minimal reproduction and the affected commit or release.
