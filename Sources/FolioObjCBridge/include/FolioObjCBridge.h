#ifndef FOLIO_OBJC_BRIDGE_H
#define FOLIO_OBJC_BRIDGE_H

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Invokes NSDocument's documented document:shouldClose:contextInfo: callback.
/// The selector is supplied by AppKit because the callback is not imported as a Swift protocol.
void FolioNotifyDocumentShouldClose(id delegate,
                                    SEL selector,
                                    NSDocument *document,
                                    BOOL shouldClose,
                                    void * _Nullable contextInfo);

NS_ASSUME_NONNULL_END

#endif
