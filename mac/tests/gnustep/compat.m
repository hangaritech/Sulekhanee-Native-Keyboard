// See compat.h. Typing goes through the same steps as on macOS: ask, change, tell.
#import "compat.h"

@implementation NSTextView (SulekhaneeTest)
- (void)insertText:(id)string replacementRange:(NSRange)range {
    if (range.location == NSNotFound) range = [self selectedRange];
    if (![self shouldChangeTextInRange:range replacementString:string]) return;
    [[self textStorage] replaceCharactersInRange:range withString:string];
    [self didChangeText];
    [self setSelectedRange:NSMakeRange(range.location + [string length], 0)];
}
@end

@implementation NSPrintOperation (SulekhaneeTest)
- (void)setJobTitle:(NSString *)title {
    (void)title;
}
@end

@implementation NSAlert (SulekhaneeTest)
- (void)setAccessoryView:(NSView *)view {
    (void)view;
}
@end
