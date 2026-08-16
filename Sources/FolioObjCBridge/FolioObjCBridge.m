#import "FolioObjCBridge.h"

typedef void (*FolioShouldCloseCallback)(id, SEL, NSDocument *, BOOL, void *);

void FolioNotifyDocumentShouldClose(id delegate,
                                    SEL selector,
                                    NSDocument *document,
                                    BOOL shouldClose,
                                    void *contextInfo) {
    if (delegate == nil || selector == NULL ||
        ![delegate respondsToSelector:selector]) {
        return;
    }

    IMP implementation = [delegate methodForSelector:selector];
    if (implementation == NULL) {
        return;
    }

    FolioShouldCloseCallback callback = (FolioShouldCloseCallback)implementation;
    callback(delegate, selector, document, shouldClose, contextInfo);
}
