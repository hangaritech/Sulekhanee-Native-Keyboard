// Names of newer macOS versions that GNUstep does not have yet; used only by run.sh.
#pragma once
#ifdef __OBJC__
#import <AppKit/AppKit.h>
#define NSEventModifierFlagCommand NSCommandKeyMask
#define NSEventModifierFlagShift NSShiftKeyMask
#define NSEventModifierFlagOption NSAlternateKeyMask
#define NSEventModifierFlagControl NSControlKeyMask
#define NSEventModifierFlagCapsLock NSAlphaShiftKeyMask
@interface NSTextView (SulekhaneeTest)
- (void)insertText:(id)string replacementRange:(NSRange)range;
@end
@interface NSPrintOperation (SulekhaneeTest)
- (void)setJobTitle:(NSString *)title;
@end
@interface NSAlert (SulekhaneeTest)
- (void)setAccessoryView:(NSView *)view;
@end
#endif
