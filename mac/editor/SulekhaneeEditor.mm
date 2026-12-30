// Sulekhanee Editor for macOS (D34, D35): the Mac version of src/editor/editor.cpp, a plain
// text editor for every Sulekhanee language, for VoiceOver users and sighted users alike.
//
// As on Windows, the editor types with its own copy of the typing engine: a key pressed in
// its text is turned into text here, before macOS' input sources see it. So its language,
// its keyboard layout changes and its settings belong to the editor alone; the Sulekhanee
// input sources need not be installed and are not changed. The converters (Nudi / Baraha,
// Kruti Dev, Bamini, Bijoy), the encodings and the .docx writer are the Windows editor's.
//
// Only standard controls are used, each with a label, so VoiceOver reads all of it.
// Memory is managed by hand (no ARC): the file then also builds with GNUstep, which runs
// its self-test on Linux (mac/tests/gnustep/run.sh).
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>  // kVK_ key codes

#include <sys/stat.h>
#include <time.h>

#include <algorithm>
#include <initializer_list>
#include <string>
#include <vector>

#include "../../src/editor/docx.h"
#include "../../src/editor/legacy.h"
#include "../../src/editor/textfile.h"
#include "../src/SulekhaneeBridge.h"
#include "editor_core.h"
#include "version.h"

using namespace sulekhani::maceditor;
using sulekhani::editor::Encoding;

namespace {

NSString *const kAppName = @"Sulekhanee Editor";
const int kMaxRecent = 8;

NSString *N(const std::u16string &s) {
    return [NSString stringWithCharacters:reinterpret_cast<const unichar *>(s.data()) length:s.size()];
}
NSString *N8(const std::string &s) { return [NSString stringWithUTF8String:s.c_str()]; }

std::u16string U(NSString *s) {
    std::u16string out([s length], u'\0');
    if (!out.empty()) [s getCharacters:reinterpret_cast<unichar *>(&out[0]) range:NSMakeRange(0, [s length])];
    return out;
}
std::string U8(NSString *s) { return std::string([s UTF8String] ? [s UTF8String] : ""); }

// ---------------------------------------------------------------------------
// Languages (the list and the names of the bridge, in the order of tools/languages.py)

int LangCount() { return static_cast<int>(SulekhaneeLanguageCount()); }
std::string LangId(int i) { return SulekhaneeLanguageInfoAt(static_cast<size_t>(i))->langId; }

std::vector<std::string> LangIds() {
    std::vector<std::string> v;
    for (int i = 0; i < LangCount(); ++i) v.push_back(LangId(i));
    return v;
}

NSString *EnglishName(int i) {
    if (i < 0) return @"English";
    return N8(SulekhaneeLanguageInfoAt(static_cast<size_t>(i))->englishName);
}
NSString *NativeName(int i) {  // "ಕನ್ನಡ" from "ಕನ್ನಡ ಸುಲೇಖನೀ"
    NSString *n = N8(SulekhaneeLanguageInfoAt(static_cast<size_t>(i))->nativeName);
    return [[n componentsSeparatedByString:@" "] objectAtIndex:0];
}
NSString *LangLabel(int i) {  // "Kannada - ಕನ್ನಡ", "English", "(no language)"
    if (i == kNoLanguage) return @"(no language)";
    if (i < 0) return @"English";
    return [NSString stringWithFormat:@"%@ - %@", EnglishName(i), NativeName(i)];
}

// ---------------------------------------------------------------------------
// Settings: the editor's own defaults (org.computeraccess.SulekhaneeEditor)

struct SwitchKey {
    unichar key;       // 0: no shortcut
    NSUInteger flags;
    NSString *name;
};
const SwitchKey kSwitchKeys[] = {
    {' ', NSEventModifierFlagCommand | NSEventModifierFlagShift, @"Command+Shift+Space"},
    {NSF12FunctionKey, 0, @"F12 (on most Mac keyboards, Fn+F12)"},
    {NSF9FunctionKey, 0, @"F9 (on most Mac keyboards, Fn+F9)"},
    {NSF8FunctionKey, 0, @"F8 (on most Mac keyboards, Fn+F8)"},
    {0, 0, @"No shortcut (use the Language menu)"},
};
const int kSwitchKeyCount = sizeof(kSwitchKeys) / sizeof(kSwitchKeys[0]);

NSString *const kEncodingNames[] = {@"UTF-8", @"UTF-8 with BOM", @"UTF-16 LE", @"UTF-16 BE", @"ANSI (Windows 1252)"};
const int kEncodings = sulekhani::editor::kEncodingCount;

NSString *const kOldFontNames[] = {@"Nudi or Baraha (Kannada)", @"Kruti Dev or DevLys 010 (Hindi, Marathi, Sanskrit)",
                                   @"Bamini (Tamil)", @"Bijoy or SutonnyMJ (Bengali)"};
NSString *const kOldFontShort[] = {@"Nudi / Baraha", @"Kruti Dev", @"Bamini", @"Bijoy"};
NSString *const kOldFontScripts[] = {@"Kannada", @"Devanagari", @"Tamil", @"Bengali"};
const int kOldFonts = 4;

struct Settings {
    int startLang = -2;      // -2 the language used last, -1 English, 0.. a language
    int lastLang = -1;       // language when the editor closed
    int lastIndian = 0;      // the language the switch shortcut goes to
    int switchKey = 0;
    bool englishSystem = false;  // English typed by the macOS keyboard, not by the editor
    int newEncoding = 0;
    bool announce = true;
    int oldFont = 0;         // for a language that has no old font of its own
    bool onTop = false;
    bool wrap = true;
    bool statusBar = true;
    std::string fontName;    // empty: the system font
    int fontSize = 16;
    int zoom = 100;
    Slots slots;
};

Settings g_set;
bool g_selfTest = false;     // no settings are read or written, no message boxes
int g_lang = -1;             // -1 English, else a language: the same in every window
int g_page = 0;              // page of language shortcuts in use

int Clamp(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }

int DefInt(NSString *key, int def, int lo, int hi) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ? Clamp([[NSUserDefaults standardUserDefaults] integerForKey:key], lo, hi) : def;
}
std::string DefStr(NSString *key) {
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    return v ? U8(v) : std::string();
}

void LoadSettings() {
    g_set = Settings();
    g_set.slots = DefaultSlots(LangCount());
    if (g_selfTest) return;
    const int last = LangCount() - 1;
    g_set.startLang = DefInt(@"StartLanguage", -2, -2, last);
    g_set.lastLang = DefInt(@"LastLanguage", -1, -1, last);
    g_set.lastIndian = DefInt(@"LastIndianLanguage", 0, 0, last);
    g_set.switchKey = DefInt(@"SwitchKey", 0, 0, kSwitchKeyCount - 1);
    g_set.englishSystem = DefInt(@"EnglishUsesSystemKeyboard", 0, 0, 1) != 0;
    g_set.newEncoding = DefInt(@"NewFileEncoding", 0, 0, kEncodings - 1);
    g_set.announce = DefInt(@"Announce", 1, 0, 1) != 0;
    g_set.oldFont = DefInt(@"OldFont", 0, 0, kOldFonts - 1);
    g_set.onTop = DefInt(@"AlwaysOnTop", 0, 0, 1) != 0;
    g_set.wrap = DefInt(@"WordWrap", 1, 0, 1) != 0;
    g_set.statusBar = DefInt(@"StatusBar", 1, 0, 1) != 0;
    g_set.fontName = DefStr(@"FontName");
    g_set.fontSize = DefInt(@"FontSize", 16, 6, 144);
    g_set.zoom = DefInt(@"Zoom", 100, 10, 500);
    for (int p = 0; p < kPages; ++p)
        SlotsFromString(DefStr([NSString stringWithFormat:@"LanguageShortcuts%d", p + 1]), LangIds(), g_set.slots.lang[p]);
}

void SaveInt(NSString *key, int v) {
    if (!g_selfTest) [[NSUserDefaults standardUserDefaults] setInteger:v forKey:key];
}
void SaveStr(NSString *key, const std::string &v) {
    if (!g_selfTest) [[NSUserDefaults standardUserDefaults] setObject:N8(v) forKey:key];
}

// ---------------------------------------------------------------------------
// Files

NSData *DataOf(const std::string &bytes) { return [NSData dataWithBytes:bytes.data() length:bytes.size()]; }

bool ReadAll(NSString *path, std::string *out) {
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return false;
    out->assign(static_cast<const char *>([d bytes]), [d length]);
    return true;
}

// Written to a temporary file that then replaces the old one: a failed save never leaves a
// half-written document. In a folder where that is not possible, written in place.
bool WriteAll(NSString *path, const std::string &bytes) {
    NSData *d = DataOf(bytes);
    return [d writeToFile:path atomically:YES] || [d writeToFile:path atomically:NO];
}

double FileTime(NSString *path) {
    struct stat st;
    return stat([path fileSystemRepresentation], &st) == 0 ? static_cast<double>(st.st_mtime) : 0;
}

// ---------------------------------------------------------------------------
// The typing engines and the editor's own keyboard layout changes ("my keys", D21)

NSString *KeysPath(int lang) {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *dir = [[[dirs objectAtIndex:0] stringByAppendingPathComponent:@"Sulekhanee"]
        stringByAppendingPathComponent:@"Editor"];
    return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"keys_%@.txt", [N8(LangId(lang)) lowercaseString]]];
}

struct LangEngine {
    SulekhaneeEngineRef ref = nullptr;
    double keysTime = -1;
};
std::vector<LangEngine> g_engines;

// Reads the key file again when it changed. Returns what could not be read in it, or "".
std::string LoadKeys(int lang, bool force) {
    LangEngine &e = g_engines[static_cast<size_t>(lang)];
    if (g_selfTest || !e.ref) return "";
    NSString *path = KeysPath(lang);
    const double t = FileTime(path);
    if (!force && t == e.keysTime) return "";
    e.keysTime = t;
    std::string data, problems;
    ReadAll(path, &data);
    SulekhaneeEngineReloadCustomKeys(e.ref, data.c_str());
    char *errors = nullptr;
    SulekhaneeCustomKeyItem *items = nullptr;
    const size_t n = SulekhaneeParseCustomKeys(data.c_str(), &items, &errors);
    if (errors) problems = errors;
    SulekhaneeFreeCustomKeyItems(items, n);
    SulekhaneeFreeString(errors);
    return problems;
}

SulekhaneeEngineRef EngineFor(int lang) {
    if (lang < 0) return nullptr;
    if (g_engines.empty()) g_engines.resize(static_cast<size_t>(LangCount()));
    LangEngine &e = g_engines[static_cast<size_t>(lang)];
    if (!e.ref) {
        e.ref = SulekhaneeEngineCreate(LangId(lang).c_str());
        LoadKeys(lang, true);
    }
    return e.ref;
}

std::u16string ConvertOldFont(int font, const std::u16string &t) {
    switch (font) {
        case 1: return sulekhani::editor::KrutiDevToUnicode(t);
        case 2: return sulekhani::editor::BaminiToUnicode(t);
        case 3: return sulekhani::editor::BijoyToUnicode(t);
        default: return sulekhani::editor::KannadaLegacyToUnicode(t);
    }
}

NSString *ShortcutName(int k) { return [NSString stringWithFormat:@"Option+%d", k == 9 ? 0 : k + 1]; }

// The shortcut of a language as the menu shows it, or nil.
NSString *ShortcutOf(int lang) {
    for (int pass = 0; pass < kPages; ++pass) {
        const int p = (g_page + pass) % kPages;
        for (int k = 0; k < kSlots; ++k)
            if (g_set.slots.lang[p][k] == lang)
                return pass == 0 ? ShortcutName(k) : [NSString stringWithFormat:@"page %d, %@", p + 1, ShortcutName(k)];
    }
    return nil;
}

NSString *PageSummary(int page) {
    NSMutableArray *parts = [NSMutableArray array];
    for (int k = 0; k < kSlots; ++k) {
        const int lang = g_set.slots.lang[page][k];
        if (lang != kNoLanguage)
            [parts addObject:[NSString stringWithFormat:@"%@ %@", ShortcutName(k), EnglishName(lang)]];
    }
    return [NSString stringWithFormat:@"Language shortcuts, page %d: %@", page + 1,
                                      [parts count] ? [parts componentsJoinedByString:@", "] : @"no languages yet"];
}

NSFont *EditorFont(int percent) {
    const CGFloat size = std::max<CGFloat>(4, g_set.fontSize * percent / 100.0);
    NSFont *f = g_set.fontName.empty() ? nil : [NSFont fontWithName:N8(g_set.fontName) size:size];
    return f ? f : [NSFont systemFontOfSize:size];
}

void SetLabel(id control, NSString *label) {  // what VoiceOver says for a control
#ifdef __APPLE__
    [control setAccessibilityLabel:label];
#else
    (void)control;
    (void)label;
#endif
}

// Says a short message through VoiceOver.
void Say(NSString *text) {
#ifdef __APPLE__
    if (g_selfTest) return;
    NSWindow *w = [NSApp keyWindow] ? [NSApp keyWindow] : [NSApp mainWindow];
    if (!w) return;
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:text, NSAccessibilityAnnouncementKey,
                          [NSNumber numberWithInteger:NSAccessibilityPriorityHigh], NSAccessibilityPriorityKey, nil];
    NSAccessibilityPostNotificationWithUserInfo(w, NSAccessibilityAnnouncementRequestedNotification, info);
#else
    (void)text;
#endif
}

// A message box; returns the number of the button pressed (0 is the first, the default one).
int Ask(NSString *title, NSString *text, NSArray *buttons) {
    if (g_selfTest) return 0;
    NSAlert *a = [[[NSAlert alloc] init] autorelease];
    [a setMessageText:title];
    if (text) [a setInformativeText:text];
    for (NSString *b in buttons) [a addButtonWithTitle:b];
    return static_cast<int>([a runModal] - NSAlertFirstButtonReturn);
}
void Message(NSString *title, NSString *text) { Ask(title, text, [NSArray arrayWithObject:@"OK"]); }

NSTextField *Label(NSString *text, NSRect frame) {
    NSTextField *f = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [f setStringValue:text];
    [f setEditable:NO];
    [f setSelectable:NO];
    [f setBezeled:NO];
    [f setBordered:NO];
    [f setDrawsBackground:NO];
    return f;
}
NSButton *Button(NSString *title, NSRect frame, id target, SEL action) {
    NSButton *b = [[[NSButton alloc] initWithFrame:frame] autorelease];
    [b setTitle:title];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTarget:target];
    [b setAction:action];
    return b;
}
NSButton *CheckBox(NSString *title, NSRect frame, bool on) {
    NSButton *b = [[[NSButton alloc] initWithFrame:frame] autorelease];
    [b setButtonType:NSSwitchButton];
    [b setTitle:title];
    [b setState:on ? 1 : 0];
    return b;
}
NSPopUpButton *PopUp(NSRect frame, NSString *label, NSArray *items, int selected) {
    NSPopUpButton *p = [[[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO] autorelease];
    for (NSString *t in items) {
        [p addItemWithTitle:@"-"];  // set afterwards: addItemWithTitle: drops repeated titles
        [[p lastItem] setTitle:t];
    }
    [p selectItemAtIndex:selected];
    SetLabel(p, label);
    return p;
}
bool Checked(NSButton *b) { return [b state] != 0; }

}  // namespace

// ---------------------------------------------------------------------------
// Classes

@class EditorWindow;

// The text of a window, and (as field editor) the Find and Replace boxes: both type with the
// editor's own engine.
@interface SkTextView : NSTextView
@end

@interface EditorWindow : NSObject <NSWindowDelegate, NSTextViewDelegate> {
@public
    NSWindow *window;
    NSScrollView *scroll;
    SkTextView *text;
    NSTextField *status;
    NSString *path;      // nil: untitled
    NSString *note;      // the last short message, in the status bar
    Encoding encoding;
    bool crlf;
    bool modified;
}
- (id)initEditor;
- (void)setDocument:(const std::u16string &)t path:(NSString *)p encoding:(Encoding)e;
- (std::u16string)allText;
- (void)replaceRange:(NSRange)r with:(const std::u16string &)t;
- (BOOL)openPath:(NSString *)p;
- (BOOL)writeTo:(NSString *)p encoding:(Encoding)e;
- (BOOL)saveAskingName:(BOOL)ask;
- (BOOL)confirmDiscard;
- (void)tell:(NSString *)t;
- (void)updateTitle;
- (void)updateStatus;
- (void)applyLook;
- (void)applyFont;
- (BOOL)transform:(std::u16string (*)(const std::u16string &, int))f arg:(int)arg what:(NSString *)what;
- (BOOL)findNext:(BOOL)down quiet:(BOOL)quiet;
- (int)replaceAll;
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSMutableArray *editors;
    NSMenu *languageMenu;
    NSMenu *recentMenu;
    NSMenuItem *switchItem;
    // Find and replace
    NSPanel *findPanel;
    NSTextField *findField;
    NSTextField *replaceField;
    NSButton *matchCase;
    NSButton *wholeWord;
    SkTextView *findEditor;
    EditorWindow *findTarget;  // not retained
    // the last searches
    NSString *findWhat;
    NSString *replaceWith;
    // shortcuts dialog
    NSTableView *slotTable;
    NSPopUpButton *slotLanguage;
    Slots slotEdit;
}
- (EditorWindow *)current;
- (EditorWindow *)newEditor;
- (void)openFile:(NSString *)path;
- (void)setLanguage:(int)lang announce:(BOOL)announce;
- (void)chooseSlot:(int)k;
- (void)nextPage:(id)sender;
- (void)addRecent:(NSString *)path;
- (void)updateMenus;
- (void)refreshAll;
- (void)buildMenus;
- (NSMenu *)textMenu;
- (BOOL)typeKey:(NSEvent *)event in:(NSTextView *)view;
- (int)selfTest;
@end

static AppDelegate *g_app = nil;

// ---------------------------------------------------------------------------
// Typing (D34)

// Where our last text ended: the engine's "inherent a" memory lives only while typing goes on
// from there.
static NSTextView *g_lastView = nil;  // only compared, never used
static NSUInteger g_lastCaret = 0;

static void InsertTyped(NSTextView *view, NSString *s, NSRange range) {
    [view insertText:s replacementRange:range];
    [view scrollRangeToVisible:[view selectedRange]];
}

@implementation SkTextView

- (void)keyDown:(NSEvent *)event {
    if (![g_app typeKey:event in:self]) [super keyDown:event];
}

- (NSMenu *)menuForEvent:(NSEvent *)event {
    if ([self isFieldEditor]) return [super menuForEvent:event];
#ifdef __APPLE__
    // a right click outside the selected text first puts the caret there
    if (event && [event type] != NSEventTypeKeyDown) {
        const NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
        const NSUInteger i = [self characterIndexForInsertionAtPoint:p];
        if (!NSLocationInRange(i, [self selectedRange])) [self setSelectedRange:NSMakeRange(i, 0)];
    }
#endif
    return [g_app textMenu];
}

- (void)changeFont:(id)sender {  // the font panel: one font for the whole editor
    if ([self isFieldEditor]) return;
    NSFont *f = [sender convertFont:EditorFont(100)];
    g_set.fontName = U8([f fontName]);
    g_set.fontSize = Clamp(static_cast<int>([f pointSize] + 0.5), 6, 144);
    SaveStr(@"FontName", g_set.fontName);
    SaveInt(@"FontSize", g_set.fontSize);
    [g_app refreshAll];
}

- (NSArray *)acceptableDragTypes {
    NSArray *types = [super acceptableDragTypes];
    if ([self isFieldEditor] || [types containsObject:NSFilenamesPboardType]) return types;
    return [types arrayByAddingObject:NSFilenamesPboardType];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {  // files are opened, not inserted
    NSPasteboard *pb = [sender draggingPasteboard];
    if (![self isFieldEditor] && [[pb types] containsObject:NSFilenamesPboardType]) {
        NSArray *files = [pb propertyListForType:NSFilenamesPboardType];
        for (NSString *f in files) [g_app openFile:f];
        return [files count] > 0;
    }
    return [super performDragOperation:sender];
}

@end

// ---------------------------------------------------------------------------
// A document window

@implementation EditorWindow

- (id)initEditor {
    if (!(self = [super init])) return nil;
    encoding = static_cast<Encoding>(g_set.newEncoding);
    const NSRect frame = NSMakeRect(120, 160, 820, 560);
    window = [[NSWindow alloc] initWithContentRect:frame
                                         styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask |
                                                   NSResizableWindowMask
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setDelegate:self];
    [window setMinSize:NSMakeSize(320, 200)];
    NSView *content = [window contentView];
    const NSRect b = [content bounds];

    scroll = [[NSScrollView alloc] initWithFrame:b];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    text = [[SkTextView alloc] initWithFrame:NSMakeRect(0, 0, b.size.width, b.size.height)];
    [text setRichText:NO];
    [text setImportsGraphics:NO];
    [text setAllowsUndo:YES];
    [text setUsesFontPanel:YES];
    [text setVerticallyResizable:YES];
    [text setMinSize:NSMakeSize(0, 0)];
    [text setMaxSize:NSMakeSize(1e7, 1e7)];
    [text setTextContainerInset:NSMakeSize(6, 6)];
#ifdef __APPLE__
    // plain typing: nothing is replaced behind the user's back
    [text setAutomaticQuoteSubstitutionEnabled:NO];
    [text setAutomaticDashSubstitutionEnabled:NO];
    [text setAutomaticTextReplacementEnabled:NO];
    [text setAutomaticSpellingCorrectionEnabled:NO];
    [text setAutomaticLinkDetectionEnabled:NO];
    [text setAutomaticDataDetectionEnabled:NO];
    [text setSmartInsertDeleteEnabled:NO];
    [text setContinuousSpellCheckingEnabled:NO];
    [text setGrammarCheckingEnabled:NO];
#endif
    SetLabel(text, @"Document text");
    [text setDelegate:self];
    [scroll setDocumentView:text];
    [content addSubview:scroll];

    status = [Label(@"", NSMakeRect(8, 3, b.size.width - 16, 18)) retain];
    [status setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [content addSubview:status];
    [window setInitialFirstResponder:text];
    [self applyLook];
    [self updateTitle];
    [self updateStatus];
    return self;
}

- (void)dealloc {
    [window setDelegate:nil];
    [text setDelegate:nil];
    [window release];
    [scroll release];
    [text release];
    [status release];
    [path release];
    [note release];
    [super dealloc];
}

// One font for the whole text, in the colors of the system (light or dark).
- (void)applyFont {
    [text setFont:EditorFont(g_set.zoom)];
    [text setTextColor:[NSColor textColor]];
    [text setBackgroundColor:[NSColor textBackgroundColor]];
    [text setInsertionPointColor:[NSColor textColor]];
}

// Font, zoom, wrapping, status bar, always on top: the settings that every window shows.
- (void)applyLook {
    [self applyFont];
    const NSRect b = [[window contentView] bounds];
    const CGFloat bar = g_set.statusBar ? 24 : 0;
    [status setHidden:!g_set.statusBar];
    [scroll setFrame:NSMakeRect(0, bar, b.size.width, b.size.height - bar)];
    const NSSize inside = [scroll contentSize];
    [scroll setHasHorizontalScroller:!g_set.wrap];
    [text setHorizontallyResizable:!g_set.wrap];
    [[text textContainer] setWidthTracksTextView:g_set.wrap];
    if (g_set.wrap) {
        [text setAutoresizingMask:NSViewWidthSizable];
        [text setFrameSize:NSMakeSize(inside.width, std::max<CGFloat>(inside.height, [text frame].size.height))];
        [[text textContainer] setContainerSize:NSMakeSize(inside.width, 1e7)];
    } else {
        [text setAutoresizingMask:NSViewNotSizable];
        [[text textContainer] setContainerSize:NSMakeSize(1e7, 1e7)];
    }
    [window setLevel:g_set.onTop ? NSFloatingWindowLevel : NSNormalWindowLevel];
}

- (std::u16string)allText {
    return U([text string]);
}

- (void)setDocument:(const std::u16string &)t path:(NSString *)p encoding:(Encoding)e {
    bool wasCrLf = false;
    const std::u16string lf = ToLf(t, &wasCrLf);
    [text setString:N(lf)];
    [[text undoManager] removeAllActions];
    [self applyFont];
    [text setSelectedRange:NSMakeRange(0, 0)];
    if (p != path) {
        [path release];
        path = [p copy];
    }
    encoding = e;
    crlf = wasCrLf;
    modified = false;
    g_lastView = nil;
    [self updateTitle];
    [self updateStatus];
}

// Replaces text as one Undo step of its own.
- (void)replaceRange:(NSRange)r with:(const std::u16string &)t {
    NSString *s = N(t);
#ifdef __APPLE__
    [text breakUndoCoalescing];
#endif
    if (![text shouldChangeTextInRange:r replacementString:s]) return;
    [[text textStorage] replaceCharactersInRange:r withString:s];
    [self applyFont];  // text put into an empty document has no font yet
    [text didChangeText];
#ifdef __APPLE__
    [text breakUndoCoalescing];
#endif
    g_lastView = nil;
}

- (NSString *)docName {
    return path ? [path lastPathComponent] : @"Untitled";
}

- (void)updateTitle {
    [window setTitle:[NSString stringWithFormat:@"%@ - %@", [self docName], EnglishName(g_lang)]];
    [window setDocumentEdited:modified];
}

- (void)updateStatus {
    if (!g_set.statusBar) return;
    const NSRange sel = [text selectedRange];
    const std::u16string before = U([[text string] substringToIndex:std::min(NSMaxRange(sel), [[text string] length])]);
    const LineCol lc = LineColAt(before, before.size());
    [status setStringValue:[NSString stringWithFormat:@"Line %ld, column %ld    %@    %@    %d%%    %@", lc.line, lc.col,
                                                      LangLabel(g_lang), kEncodingNames[static_cast<int>(encoding)],
                                                      g_set.zoom, note ? note : @""]];
}

- (void)tell:(NSString *)t {  // a short note: status bar and VoiceOver
    [note release];
    note = [t copy];
    [self updateStatus];
    Say(t);
}

- (void)textDidChange:(NSNotification *)n {
    (void)n;
    if (!modified) {
        modified = true;
        [self updateTitle];
    }
}

- (void)textViewDidChangeSelection:(NSNotification *)n {
    (void)n;
    [self updateStatus];
}

- (BOOL)windowShouldClose:(id)sender {
    (void)sender;
    return [self confirmDiscard];
}

- (void)windowWillClose:(NSNotification *)n {
    (void)n;
    if (g_app->findTarget == self) g_app->findTarget = nil;
    if (g_lastView == text) g_lastView = nil;
    [[self retain] autorelease];
    [g_app->editors removeObject:self];
}

// Unsaved changes: ask before they are lost. NO: stop.
- (BOOL)confirmDiscard {
    if (!modified) return YES;
    const int r = Ask([NSString stringWithFormat:@"Do you want to save the changes to %@?", [self docName]],
                      @"Your changes are lost if you don't save them.",
                      [NSArray arrayWithObjects:@"Save", @"Cancel", @"Don't Save", nil]);
    if (r == 0) return [self saveAskingName:NO];
    return r == 2;
}

- (BOOL)openPath:(NSString *)p {
    std::string bytes;
    if (!ReadAll(p, &bytes)) {
        Message([NSString stringWithFormat:@"Cannot open %@.", [p lastPathComponent]], nil);
        return NO;
    }
    const Encoding e = sulekhani::editor::DetectEncoding(bytes);
    std::u16string t;
    if (e == Encoding::Ansi) t = sulekhani::editor::Cp1252ToUnicode(bytes);
    else sulekhani::editor::Decode(bytes, e, &t);
    [self setDocument:t path:p encoding:e];
    [g_app addRecent:p];
    [self tell:[NSString stringWithFormat:@"Opened %@", [p lastPathComponent]]];
    return YES;
}

- (BOOL)writeTo:(NSString *)p encoding:(Encoding)e {
    std::u16string t = [self allText];
    if (crlf) t = sulekhani::editor::ToCrLf(t);
    std::string bytes;
    if (e == Encoding::Ansi) {
        NSString *s = N(t);
        if (![s canBeConvertedToEncoding:NSWindowsCP1252StringEncoding]) {
            const int r = Ask(@"Some letters of this document cannot be saved in ANSI and would be lost.",
                              @"Save it as UTF-8 instead?", [NSArray arrayWithObjects:@"Save as UTF-8", @"Cancel", nil]);
            if (r != 0) return NO;
            return [self writeTo:p encoding:Encoding::Utf8];
        }
        NSData *d = [s dataUsingEncoding:NSWindowsCP1252StringEncoding];
        bytes.assign(static_cast<const char *>([d bytes]), [d length]);
    } else {
        bytes = sulekhani::editor::Encode(t, e);
    }
    if (!WriteAll(p, bytes)) {
        Message([NSString stringWithFormat:@"Cannot save %@.", [p lastPathComponent]],
                @"The folder may be read-only, or the disk may be full.");
        return NO;
    }
    if (p != path) {
        [path release];
        path = [p copy];
    }
    encoding = e;
    modified = false;
    // the editor's own keyboard layout files take effect at once
    for (int i = 0; i < static_cast<int>(g_engines.size()); ++i)
        if (g_engines[static_cast<size_t>(i)].ref && [KeysPath(i) isEqualToString:p]) LoadKeys(i, true);
    [self updateTitle];
    [self updateStatus];
    return YES;
}

- (BOOL)saveAskingName:(BOOL)ask {
    NSString *p = path;
    if (ask || !p) {
        NSSavePanel *panel = [NSSavePanel savePanel];
        [panel setTitle:@"Save as"];
        [panel setAllowedFileTypes:[NSArray arrayWithObject:@"txt"]];
        [panel setAllowsOtherFileTypes:YES];
        [panel setNameFieldStringValue:path ? [path lastPathComponent] : @"Untitled.txt"];
        if (path) [panel setDirectoryURL:[NSURL fileURLWithPath:[path stringByDeletingLastPathComponent]]];
        if ([panel runModal] != NSOKButton) return NO;
        p = [[panel URL] path];
    }
    if (![self writeTo:p encoding:encoding]) return NO;
    [g_app addRecent:p];
    [self tell:[NSString stringWithFormat:@"Saved %@", [p lastPathComponent]]];
    return YES;
}

// The selection, or the whole text when nothing is selected, replaced by f(text) as one step
// that Undo takes back.
- (BOOL)transform:(std::u16string (*)(const std::u16string &, int))f arg:(int)arg what:(NSString *)what {
    NSRange sel = [text selectedRange];
    const bool all = sel.length == 0;
    if (all) sel = NSMakeRange(0, [[text string] length]);
    const std::u16string in = U([[text string] substringWithRange:sel]);
    const std::u16string out = f(in, arg);
    if (out == in) {
        [self tell:[NSString stringWithFormat:@"Nothing to change in the %@", all ? @"document" : @"selection"]];
        return NO;
    }
    [self replaceRange:sel with:out];
    [text setSelectedRange:all ? NSMakeRange(out.size(), 0) : NSMakeRange(sel.location, out.size())];
    [self tell:[NSString stringWithFormat:@"%@ in the %@. Command+Z undoes it.", what, all ? @"whole document" : @"selection"]];
    return YES;
}

// ---- find and replace

- (NSRange)find:(NSString *)what in:(NSString *)all from:(NSRange)range down:(BOOL)down {
    NSUInteger opt = NSLiteralSearch | (down ? 0 : NSBackwardsSearch);
    if (!Checked(g_app->matchCase)) opt |= NSCaseInsensitiveSearch;
    const bool whole = Checked(g_app->wholeWord);
    const std::u16string t = whole ? U(all) : std::u16string();
    for (;;) {
        const NSRange r = [all rangeOfString:what options:opt range:range];
        if (r.location == NSNotFound || r.length == 0) return NSMakeRange(NSNotFound, 0);
        if (!whole || IsWholeWord(t, r.location, r.length)) return r;
        const NSUInteger end = NSMaxRange(range);
        range = down ? NSMakeRange(r.location + 1, end - r.location - 1)
                     : NSMakeRange(range.location, NSMaxRange(r) - 1 - range.location);
        if (range.length == 0) return NSMakeRange(NSNotFound, 0);
    }
}

- (BOOL)findNext:(BOOL)down quiet:(BOOL)quiet {
    NSString *what = g_app->findWhat, *all = [text string];
    if ([what length] == 0) return NO;
    const NSRange sel = [text selectedRange];
    const NSUInteger len = [all length];
    NSRange r = [self find:what
                        in:all
                      from:down ? NSMakeRange(NSMaxRange(sel), len - NSMaxRange(sel)) : NSMakeRange(0, sel.location)
                      down:down];
    bool wrapped = false;
    if (r.location == NSNotFound) {  // go on from the other end
        r = [self find:what in:all from:NSMakeRange(0, len) down:down];
        wrapped = r.location != NSNotFound;
    }
    if (r.location == NSNotFound) {
        if (!quiet) Message([NSString stringWithFormat:@"Cannot find \"%@\".", what], nil);
        return NO;
    }
    [text setSelectedRange:r];
    [text scrollRangeToVisible:r];
    const LineCol lc = LineColAt([self allText], r.location);
    [self tell:[NSString stringWithFormat:@"%@Found on line %ld", wrapped ? (down ? @"Continued from the top. " : @"Continued from the bottom. ") : @"", lc.line]];
    return YES;
}

- (int)replaceAll {
    NSString *what = g_app->findWhat, *all = [text string];
    const NSUInteger len = [all length];
    if ([what length] == 0) return 0;
    const std::u16string t = U(all), with = U(g_app->replaceWith);
    std::u16string out;
    NSUInteger from = 0;
    int count = 0;
    while (from < len) {
        const NSRange r = [self find:what in:all from:NSMakeRange(from, len - from) down:YES];
        if (r.location == NSNotFound) break;
        out += t.substr(from, r.location - from) + with;
        from = NSMaxRange(r);
        ++count;
    }
    if (count > 0) {
        out += t.substr(from);
        const NSUInteger keep = [text selectedRange].location;
        [self replaceRange:NSMakeRange(0, len) with:out];
        [text setSelectedRange:NSMakeRange(std::min<NSUInteger>(keep, out.size()), 0)];
    }
    [self tell:[NSString stringWithFormat:@"%d %@", count, count == 1 ? @"replacement" : @"replacements"]];
    return count;
}

@end

// ---------------------------------------------------------------------------
// The application: languages, menus, dialogs

@implementation AppDelegate

- (id)init {
    if (!(self = [super init])) return nil;
    editors = [[NSMutableArray alloc] init];
    findWhat = [@"" copy];
    replaceWith = [@"" copy];
    return self;
}

- (EditorWindow *)current {
    NSWindow *w = [NSApp keyWindow];
    for (EditorWindow *e in editors)
        if (e->window == w) return e;
    if (w && w == findPanel && findTarget) return findTarget;
    w = [NSApp mainWindow];
    for (EditorWindow *e in editors)
        if (e->window == w) return e;
    return [editors lastObject];
}

- (EditorWindow *)newEditor {
    EditorWindow *last = [self current];
    EditorWindow *e = [[[EditorWindow alloc] initEditor] autorelease];
    if (last) {
        [e->window cascadeTopLeftFromPoint:[last->window cascadeTopLeftFromPoint:NSZeroPoint]];
    } else if (!g_selfTest) {
        [e->window center];
        [e->window setFrameAutosaveName:@"Editor"];
    }
    [editors addObject:e];
    [e->window makeKeyAndOrderFront:nil];
    [e->window makeFirstResponder:e->text];
    return e;
}

- (void)openFile:(NSString *)path {
    for (EditorWindow *e in editors)
        if (e->path && [e->path isEqualToString:path]) {  // already open
            [e->window makeKeyAndOrderFront:nil];
            return;
        }
    EditorWindow *e = [self current];
    const bool fresh = !e || e->path || e->modified || [[e->text string] length] > 0;
    if (fresh) e = [self newEditor];
    if (![e openPath:path] && fresh && [editors count] > 1) [e->window close];
}

- (void)refreshAll {
    for (EditorWindow *e in editors) {
        [e applyLook];
        [e updateTitle];
        [e updateStatus];
    }
    [self updateMenus];
}

// ---- languages

- (void)setLanguage:(int)lang announce:(BOOL)announce {
    g_lang = lang;
    SaveInt(@"LastLanguage", lang);
    if (lang >= 0) {
        g_set.lastIndian = lang;
        SaveInt(@"LastIndianLanguage", lang);
        SulekhaneeEngineReset(EngineFor(lang));
        LoadKeys(lang, false);  // the key file may have changed
    }
    g_lastView = nil;
    for (EditorWindow *e in editors) {
        [e updateTitle];
        [e updateStatus];
    }
    [self updateMenus];
    if (announce && g_set.announce) {
        NSString *t = lang < 0 ? @"English" : [NSString stringWithFormat:@"%@ %@", EnglishName(lang), NativeName(lang)];
        if ([self current]) [[self current] tell:t];
        else Say(t);
    }
}

- (void)switchLanguage:(id)sender {
    (void)sender;
    [self setLanguage:g_lang < 0 ? g_set.lastIndian : -1 announce:YES];
}
- (void)stepLanguage:(NSMenuItem *)sender {  // English and the languages in a ring
    int l = g_lang + static_cast<int>([sender tag]);
    if (l >= LangCount()) l = -1;
    if (l < -1) l = LangCount() - 1;
    [self setLanguage:l announce:YES];
}
- (void)pickLanguage:(NSMenuItem *)sender {
    [self setLanguage:static_cast<int>([sender tag]) announce:YES];
}

- (void)chooseSlot:(int)k {
    const int lang = g_set.slots.lang[g_page][k];
    if (lang == kNoLanguage) {
        [[self current] tell:[NSString stringWithFormat:@"%@ has no language on page %d. To give it one: Language menu, "
                                                        @"Set up language shortcuts.",
                                                        ShortcutName(k), g_page + 1]];
        return;
    }
    [self setLanguage:lang announce:YES];
}

- (void)nextPage:(id)sender {
    (void)sender;
    g_page = (g_page + 1) % kPages;
    [self updateMenus];
    [[self current] tell:PageSummary(g_page)];
}

// ---- typing: YES when the key was turned into text (or a language shortcut) here

- (BOOL)typeKey:(NSEvent *)event in:(NSTextView *)view {
    const NSUInteger flags = [event modifierFlags];
    if (flags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) return NO;
    if (![view isEditable]) return NO;
    const bool shift = (flags & NSEventModifierFlagShift) != 0;
    const bool option = (flags & NSEventModifierFlagOption) != 0;
    const bool caps = (flags & NSEventModifierFlagCapsLock) != 0;
    const uint16_t code = [event keyCode];
    const unsigned sc = SulekhaneeMacKeyCodeToScanCode(code);
    if (!sc) {  // arrows, Return, Backspace, function keys...
        g_lastView = nil;
        return NO;
    }
    SulekhaneeEngineRef engine = EngineFor(g_lang);
    const NSRange sel = [view selectedRange];

    if (engine && SulekhaneeEngineWouldHandle(engine, code, shift, option, caps)) {
        std::u16string before;
        if (sel.length == 0 && sel.location > 0) {
            const NSUInteger from = sel.location >= 2 ? sel.location - 2 : 0;
            before = U([[view string] substringWithRange:NSMakeRange(from, sel.location - from)]);
        }
        if (view != g_lastView || sel.location != g_lastCaret || sel.length > 0) SulekhaneeEngineReset(engine);
        const SulekhaneeKeyResult r = SulekhaneeEngineOnKey(
            engine, code, shift, option, caps, reinterpret_cast<const uint16_t *>(before.data()), before.size());
        if (r.handled) {
            NSString *s = [NSString stringWithCharacters:reinterpret_cast<const unichar *>(r.textUtf16) length:r.textLen];
            if (r.deleteBefore > 0) InsertTyped(view, s, NSMakeRange(sel.location - r.deleteBefore, r.deleteBefore));
            else if (r.textLen > 0) InsertTyped(view, s, sel);
            g_lastView = view;
            g_lastCaret = [view selectedRange].location;
            return YES;
        }
    }
    if (engine) SulekhaneeEngineReset(engine);
    g_lastView = nil;

    if (option && !shift && view != findEditor) {  // Option+1 .. Option+0, Option+Minus (D35)
        if (sc >= 0x02 && sc <= 0x0B) {
            [self chooseSlot:static_cast<int>(sc) - 2];
            return YES;
        }
        if (sc == 0x0C) {
            [self nextPage:nil];
            return YES;
        }
    }
    if (g_lang < 0 && (g_set.englishSystem || option)) return NO;  // the macOS keyboard types it
    if (option) return YES;  // a letter this keyboard layout does not have: nothing
    const char16_t ch = UsEnglishChar(sc, shift, caps);
    if (!ch) return NO;
    InsertTyped(view, N(std::u16string(1, ch)), sel);
    return YES;
}

// ---- menus

static NSMenuItem *Add(NSMenu *m, NSString *title, SEL action, NSString *key, NSUInteger flags, id target, NSInteger tag) {
    NSMenuItem *i = [[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key] autorelease];
    if ([key length]) [i setKeyEquivalentModifierMask:flags];
    [i setTarget:target];
    [i setTag:tag];
    [m addItem:i];
    return i;
}
static NSMenu *AddMenu(NSMenu *m, NSString *title) {
    NSMenuItem *i = [[[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""] autorelease];
    NSMenu *sub = [[[NSMenu alloc] initWithTitle:title] autorelease];
    [m addItem:i];
    [m setSubmenu:sub forItem:i];
    return sub;
}
static void Line(NSMenu *m) { [m addItem:[NSMenuItem separatorItem]]; }

- (void)addConvertItems:(NSMenu *)m {
    Add(m, @"Old font of the current language", @selector(convertOldFont:), @"u", NSEventModifierFlagCommand | NSEventModifierFlagShift, self, -1);
    Line(m);
    for (int i = 0; i < kOldFonts; ++i) Add(m, kOldFontNames[i], @selector(convertOldFont:), @"", 0, self, i);
}

- (void)fillLanguageMenu:(NSMenu *)m {
    while ([m numberOfItems] > 0) [m removeItemAtIndex:0];
    for (int i = -1; i < LangCount(); ++i) {
        NSString *key = ShortcutOf(i);
        NSString *title = key ? [NSString stringWithFormat:@"%@ (%@)", LangLabel(i), key] : LangLabel(i);
        NSMenuItem *item = Add(m, title, @selector(pickLanguage:), @"", 0, self, i);
        [item setState:i == g_lang ? 1 : 0];
    }
}

- (void)updateMenus {
    [self fillLanguageMenu:languageMenu];
    const SwitchKey &k = kSwitchKeys[g_set.switchKey];
    [switchItem setKeyEquivalent:k.key ? [NSString stringWithCharacters:&k.key length:1] : @""];
    [switchItem setKeyEquivalentModifierMask:k.flags];
}

- (NSArray *)recent {
    NSArray *r = g_selfTest ? nil : [[NSUserDefaults standardUserDefaults] stringArrayForKey:@"RecentFiles"];
    return r ? r : [NSArray array];
}

- (void)updateRecentMenu {
    while ([recentMenu numberOfItems] > 0) [recentMenu removeItemAtIndex:0];
    NSArray *r = [self recent];
    for (NSUInteger i = 0; i < [r count]; ++i)
        Add(recentMenu, [r objectAtIndex:i], @selector(openRecent:), @"", 0, self, static_cast<NSInteger>(i));
    if ([r count] == 0) Add(recentMenu, @"(none)", NULL, @"", 0, nil, 0);
}

- (void)setRecent:(NSArray *)r {
    if (!g_selfTest) [[NSUserDefaults standardUserDefaults] setObject:r forKey:@"RecentFiles"];
    [self updateRecentMenu];
}

- (void)addRecent:(NSString *)p {
    NSMutableArray *r = [NSMutableArray arrayWithArray:[self recent]];
    [r removeObject:p];
    [r insertObject:p atIndex:0];
    while ([r count] > static_cast<NSUInteger>(kMaxRecent)) [r removeLastObject];
    [self setRecent:r];
}

- (void)buildMenus {
    const NSUInteger cmd = NSEventModifierFlagCommand, shift = NSEventModifierFlagShift, opt = NSEventModifierFlagOption,
                     ctrl = NSEventModifierFlagControl;
    NSMenu *bar = [[[NSMenu alloc] initWithTitle:@""] autorelease];

    NSMenu *m = AddMenu(bar, kAppName);
    Add(m, @"About Sulekhanee Editor", @selector(about:), @"", 0, self, 0);
    Line(m);
    Add(m, @"Settings...", @selector(openSettings:), @",", cmd, self, 0);
    Line(m);
#ifdef __APPLE__
    [NSApp setServicesMenu:AddMenu(m, @"Services")];
    Line(m);
#endif
    Add(m, @"Hide Sulekhanee Editor", @selector(hide:), @"h", cmd, NSApp, 0);
    Add(m, @"Hide Others", @selector(hideOtherApplications:), @"h", cmd | opt, NSApp, 0);
    Add(m, @"Show All", @selector(unhideAllApplications:), @"", 0, NSApp, 0);
    Line(m);
    Add(m, @"Quit Sulekhanee Editor", @selector(terminate:), @"q", cmd, NSApp, 0);

    m = AddMenu(bar, @"File");
    Add(m, @"New", @selector(newDocument:), @"n", cmd, self, 0);
    Add(m, @"Open...", @selector(openDocument:), @"o", cmd, self, 0);
    NSMenu *sub = AddMenu(m, @"Open an old-font (ANSI) file");
    for (int i = 0; i < kOldFonts; ++i)
        Add(sub, [kOldFontNames[i] stringByAppendingString:@"..."], @selector(openOldFont:), @"", 0, self, i);
    recentMenu = [AddMenu(m, @"Open recent") retain];
    Line(m);
    Add(m, @"Close", @selector(performClose:), @"w", cmd, nil, 0);
    Add(m, @"Save", @selector(save:), @"s", cmd, self, 0);
    Add(m, @"Save as...", @selector(saveAs:), @"s", cmd | shift, self, 0);
    Add(m, @"Export to Word (.docx)...", @selector(exportWord:), @"e", cmd | shift, self, 0);
    sub = AddMenu(m, @"Encoding");
    for (int i = 0; i < kEncodings; ++i) Add(sub, kEncodingNames[i], @selector(setEncoding:), @"", 0, self, i);
    Line(m);
    Add(m, @"Print...", @selector(printText:), @"p", cmd, self, 0);

    m = AddMenu(bar, @"Edit");
    Add(m, @"Undo", @selector(undo:), @"z", cmd, nil, 0);
    Add(m, @"Redo", @selector(redo:), @"z", cmd | shift, nil, 0);
    Line(m);
    Add(m, @"Cut", @selector(cut:), @"x", cmd, nil, 0);
    Add(m, @"Copy", @selector(copy:), @"c", cmd, nil, 0);
    Add(m, @"Paste", @selector(pasteAsPlainText:), @"v", cmd, nil, 0);
    Add(m, @"Delete", @selector(delete:), @"", 0, nil, 0);
    Add(m, @"Select All", @selector(selectAll:), @"a", cmd, nil, 0);
    Line(m);
    Add(m, @"Find...", @selector(openFind:), @"f", cmd, self, 0);
    Add(m, @"Find Next", @selector(findNext:), @"g", cmd, self, 1);
    Add(m, @"Find Previous", @selector(findNext:), @"g", cmd | shift, self, 0);
    Add(m, @"Replace...", @selector(openFind:), @"f", cmd | opt, self, 1);
    Add(m, @"Go to Line...", @selector(goToLine:), @"l", cmd, self, 0);
    Line(m);
    Add(m, @"Insert Time and Date", @selector(insertTime:), @"t", cmd | ctrl, self, 0);

    m = AddMenu(bar, @"Format");
    Add(m, @"Word Wrap", @selector(toggleWrap:), @"", 0, self, 0);
    Add(m, @"Font...", @selector(chooseFont:), @"t", cmd, self, 0);

    m = AddMenu(bar, @"View");
    Add(m, @"Zoom In", @selector(zoom:), @"+", cmd, self, 10);
    Add(m, @"Zoom Out", @selector(zoom:), @"-", cmd, self, -10);
    Add(m, @"Restore Default Zoom", @selector(zoom:), @"0", cmd, self, 0);
    Line(m);
    Add(m, @"Status Bar", @selector(toggleStatus:), @"", 0, self, 0);
    Add(m, @"Always on Top", @selector(toggleTop:), @"t", cmd | shift, self, 0);
    Line(m);
    Add(m, @"Say Where I Am", @selector(sayWhere:), @"l", cmd | shift, self, 0);

    m = AddMenu(bar, @"Language");
    languageMenu = [AddMenu(m, @"Select language") retain];
    switchItem = [Add(m, @"Switch between English and the last language", @selector(switchLanguage:), @"", 0, self, 0) retain];
    Add(m, @"Next language", @selector(stepLanguage:), @"]", cmd | shift, self, 1);
    Add(m, @"Previous language", @selector(stepLanguage:), @"[", cmd | shift, self, -1);
    Line(m);
    Add(m, @"Next page of language shortcuts (Option+Minus)", @selector(nextPage:), @"", 0, self, 0);
    Add(m, @"Set up language shortcuts (Option+1 to Option+0)...", @selector(setUpShortcuts:), @"", 0, self, 0);
    Line(m);
    Add(m, @"Change the keyboard layout of this language", @selector(editKeys:), @"", 0, self, 0);
    Add(m, @"Reload the changed keyboard layout", @selector(reloadKeys:), @"", 0, self, 0);
    Add(m, @"Show all keyboard layouts", @selector(openPage:), @"", 0, self, 0);

    m = AddMenu(bar, @"Tools");
    [self addConvertItems:AddMenu(m, @"Convert old-font (ANSI) text to Unicode")];
    Add(m, @"Digits to 0-9", @selector(digits:), @"", 0, self, 0);
    Add(m, @"Digits to the language's digits", @selector(digits:), @"", 0, self, 1);
    Add(m, @"Word Count", @selector(wordCount:), @"c", cmd | shift, self, 0);

    m = AddMenu(bar, @"Window");
    Add(m, @"Minimize", @selector(performMiniaturize:), @"m", cmd, nil, 0);
    Add(m, @"Zoom", @selector(performZoom:), @"", 0, nil, 0);
#ifdef __APPLE__
    [NSApp setWindowsMenu:m];
#endif

    m = AddMenu(bar, @"Help");
    Add(m, @"Sulekhanee Editor Help", @selector(openPage:), @"?", cmd, self, 1);
    Add(m, @"User manual of the Windows version", @selector(openPage:), @"", 0, self, 2);

    [NSApp setMainMenu:bar];
    [self updateMenus];
    [self updateRecentMenu];
}

// The menu of the right click (VoiceOver: Control+Option+Shift+M) in the text.
- (NSMenu *)textMenu {
    NSMenu *m = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    Add(m, @"Undo", @selector(undo:), @"", 0, nil, 0);
    Add(m, @"Redo", @selector(redo:), @"", 0, nil, 0);
    Line(m);
    Add(m, @"Cut", @selector(cut:), @"", 0, nil, 0);
    Add(m, @"Copy", @selector(copy:), @"", 0, nil, 0);
    Add(m, @"Paste", @selector(pasteAsPlainText:), @"", 0, nil, 0);
    Add(m, @"Delete", @selector(delete:), @"", 0, nil, 0);
    Add(m, @"Select All", @selector(selectAll:), @"", 0, nil, 0);
    Line(m);
    Add(m, @"Find...", @selector(openFind:), @"", 0, self, 0);
    Add(m, @"Replace...", @selector(openFind:), @"", 0, self, 1);
    Add(m, @"Go to Line...", @selector(goToLine:), @"", 0, self, 0);
    Line(m);
    [self fillLanguageMenu:AddMenu(m, @"Select language")];
    Add(m, @"Switch between English and the last language", @selector(switchLanguage:), @"", 0, self, 0);
    Line(m);
    [self addConvertItems:AddMenu(m, @"Convert old-font (ANSI) text to Unicode")];
    Add(m, @"Digits to 0-9", @selector(digits:), @"", 0, self, 0);
    Add(m, @"Digits to the language's digits", @selector(digits:), @"", 0, self, 1);
    Add(m, @"Word Count", @selector(wordCount:), @"", 0, self, 0);
    Add(m, @"Say Where I Am", @selector(sayWhere:), @"", 0, self, 0);
    return m;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    const SEL a = [item action];
    EditorWindow *e = [self current];
    if (a == @selector(toggleWrap:)) [item setState:g_set.wrap ? 1 : 0];
    if (a == @selector(toggleStatus:)) [item setState:g_set.statusBar ? 1 : 0];
    if (a == @selector(toggleTop:)) [item setState:g_set.onTop ? 1 : 0];
    if (a == @selector(setEncoding:)) [item setState:e && [item tag] == static_cast<NSInteger>(e->encoding) ? 1 : 0];
    static const SEL needWindow[] = {@selector(save:),         @selector(saveAs:),     @selector(exportWord:),
                                     @selector(setEncoding:),  @selector(printText:),  @selector(openFind:),
                                     @selector(findNext:),     @selector(goToLine:),   @selector(insertTime:),
                                     @selector(convertOldFont:), @selector(digits:),   @selector(wordCount:),
                                     @selector(sayWhere:)};
    for (SEL s : needWindow)
        if (a == s) return e != nil;
    return YES;
}

// ---- commands: File

- (void)newDocument:(id)sender {
    (void)sender;
    [[self newEditor] tell:@"New document"];
}

- (NSString *)askOpen:(NSString *)title {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    [p setTitle:title];
    [p setAllowsMultipleSelection:NO];
    [p setCanChooseDirectories:NO];
    return [p runModal] == NSOKButton ? [[p URL] path] : nil;
}

- (void)openDocument:(id)sender {
    (void)sender;
    NSString *p = [self askOpen:@"Open"];
    if (p) [self openFile:p];
}

- (void)openRecent:(NSMenuItem *)sender {
    NSArray *r = [self recent];
    if (static_cast<NSUInteger>([sender tag]) >= [r count]) return;
    NSString *p = [r objectAtIndex:static_cast<NSUInteger>([sender tag])];
    if (![[NSFileManager defaultManager] fileExistsAtPath:p]) {
        Message([NSString stringWithFormat:@"%@ no longer exists.", [p lastPathComponent]], @"It is taken off the list.");
        NSMutableArray *left = [NSMutableArray arrayWithArray:r];
        [left removeObject:p];
        [self setRecent:left];
        return;
    }
    [self openFile:p];
}

// A text file written with an old font, converted to Unicode into a new document. The
// original file stays as it is.
- (void)openOldFont:(NSMenuItem *)sender {
    const int font = static_cast<int>([sender tag]);
    NSString *p = [self askOpen:[NSString stringWithFormat:@"Open a %@ file", kOldFontShort[font]]];
    if (!p) return;
    std::string bytes;
    if (!ReadAll(p, &bytes)) {
        Message([NSString stringWithFormat:@"Cannot open %@.", [p lastPathComponent]], nil);
        return;
    }
    std::u16string t;
    const Encoding enc = sulekhani::editor::DetectEncoding(bytes);
    if (enc == Encoding::Ansi) t = sulekhani::editor::Cp1252ToUnicode(bytes);
    else sulekhani::editor::Decode(bytes, enc, &t);  // old-font text kept in a Unicode file
    t = ConvertOldFont(font, t);
    g_set.oldFont = font;
    SaveInt(@"OldFont", font);
    EditorWindow *e = [self current];
    if (!e || e->path || e->modified || [[e->text string] length] > 0) e = [self newEditor];
    [e setDocument:t path:nil encoding:Encoding::Utf8];
    e->modified = true;
    [e updateTitle];
    [e tell:[NSString stringWithFormat:@"Converted %@ from %@ to Unicode %@. Save it under a new name.", [p lastPathComponent],
                                       kOldFontShort[font], kOldFontScripts[font]]];
}

- (void)save:(id)sender {
    (void)sender;
    [[self current] saveAskingName:NO];
}
- (void)saveAs:(id)sender {
    (void)sender;
    [[self current] saveAskingName:YES];
}

- (void)exportWord:(id)sender {
    (void)sender;
    EditorWindow *e = [self current];
    NSString *base = e->path ? [[e->path lastPathComponent] stringByDeletingPathExtension] : @"Untitled";
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setTitle:@"Export to Word"];
    [panel setAllowedFileTypes:[NSArray arrayWithObject:@"docx"]];
    [panel setNameFieldStringValue:[base stringByAppendingString:@".docx"]];
    if ([panel runModal] != NSOKButton) return;
    NSString *p = [[panel URL] path];
    if (!WriteAll(p, [self wordFileOf:e title:base])) {
        Message([NSString stringWithFormat:@"Cannot write %@.", [p lastPathComponent]],
                @"If the file is open in Word, close it and try again.");
        return;
    }
    [e tell:[NSString stringWithFormat:@"Exported %@", [p lastPathComponent]]];
}

- (std::string)wordFileOf:(EditorWindow *)e title:(NSString *)title {
    sulekhani::editor::DocxOptions opt;  // its font, Nirmala UI, is in Windows and Word
    if (!g_set.fontName.empty()) opt.font = U([EditorFont(100) familyName]);
    opt.halfPoints = g_set.fontSize * 2;
    opt.lang = SulekhaneeLanguageInfoAt(static_cast<size_t>(g_lang >= 0 ? g_lang : g_set.lastIndian))->bcp47Tag;
    opt.title = U(title);
    const time_t now = time(nullptr);
    struct tm t = {};
    localtime_r(&now, &t);
    const uint16_t dosDate = static_cast<uint16_t>(((t.tm_year - 80) << 9) | ((t.tm_mon + 1) << 5) | t.tm_mday);
    const uint16_t dosTime = static_cast<uint16_t>((t.tm_hour << 11) | (t.tm_min << 5) | (t.tm_sec / 2));
    return sulekhani::editor::MakeDocx([e allText], opt, dosTime, dosDate);
}

- (void)setEncoding:(NSMenuItem *)sender {
    EditorWindow *e = [self current];
    e->encoding = static_cast<Encoding>([sender tag]);
    if (e->path) e->modified = true;  // saved in the new encoding next time
    [e updateTitle];
    [e tell:[NSString stringWithFormat:@"Encoding %@", kEncodingNames[[sender tag]]]];
}

- (void)printText:(id)sender {
    (void)sender;
    EditorWindow *e = [self current];
    NSPrintInfo *info = [[[NSPrintInfo sharedPrintInfo] copy] autorelease];
    [info setLeftMargin:72];
    [info setRightMargin:72];
    [info setTopMargin:72];
    [info setBottomMargin:72];
    [info setHorizontallyCentered:NO];
    [info setVerticallyCentered:NO];
    const NSSize paper = [info paperSize];
    NSTextView *v = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, paper.width - 144, paper.height - 144)] autorelease];
    [v setRichText:NO];
    [v setString:[e->text string]];
    [v setFont:EditorFont(100)];
    [v setTextColor:[NSColor blackColor]];
    [v sizeToFit];
    NSPrintOperation *op = [NSPrintOperation printOperationWithView:v printInfo:info];
    [op setJobTitle:[e->window title]];
    if ([op runOperation]) [e tell:@"Sent to the printer"];
}

// ---- commands: Edit

- (void)buildFindPanel {
    findPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(200, 300, 470, 176)
                                           styleMask:NSTitledWindowMask | NSClosableWindowMask
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
    [findPanel setReleasedWhenClosed:NO];
    [findPanel setTitle:@"Find and Replace"];
    [findPanel setDelegate:self];  // windowWillReturnFieldEditor: below
    NSView *c = [findPanel contentView];
    [c addSubview:Label(@"Find:", NSMakeRect(16, 138, 90, 20))];
    findField = [[NSTextField alloc] initWithFrame:NSMakeRect(110, 136, 344, 24)];
    SetLabel(findField, @"Find");
    [c addSubview:findField];
    [c addSubview:Label(@"Replace with:", NSMakeRect(16, 106, 90, 20))];
    replaceField = [[NSTextField alloc] initWithFrame:NSMakeRect(110, 104, 344, 24)];
    SetLabel(replaceField, @"Replace with");
    [c addSubview:replaceField];
    matchCase = [CheckBox(@"Match case", NSMakeRect(110, 76, 130, 20), false) retain];
    wholeWord = [CheckBox(@"Match whole word", NSMakeRect(250, 76, 190, 20), false) retain];
    [c addSubview:matchCase];
    [c addSubview:wholeWord];
    NSButton *next = Button(@"Find Next", NSMakeRect(338, 40, 120, 30), self, @selector(panelFind:));
    [next setTag:1];
    [next setKeyEquivalent:@"\r"];
    NSButton *prev = Button(@"Find Previous", NSMakeRect(214, 40, 124, 30), self, @selector(panelFind:));
    [c addSubview:prev];
    [c addSubview:next];
    [c addSubview:Button(@"Replace", NSMakeRect(110, 8, 104, 30), self, @selector(panelReplace:))];
    [c addSubview:Button(@"Replace All", NSMakeRect(214, 8, 124, 30), self, @selector(panelReplaceAll:))];
    NSButton *close = Button(@"Close", NSMakeRect(338, 8, 120, 30), self, @selector(closeFind:));
    [close setKeyEquivalent:@"\033"];
    [c addSubview:close];
    [findField setNextKeyView:replaceField];
    [replaceField setNextKeyView:matchCase];
    [matchCase setNextKeyView:wholeWord];
    [wholeWord setNextKeyView:prev];
    [findPanel setInitialFirstResponder:findField];
}

// The Find and Replace boxes type with the editor's own engine too.
- (id)windowWillReturnFieldEditor:(NSWindow *)w toObject:(id)client {
    if (w != findPanel || (client != findField && client != replaceField)) return nil;
    if (!findEditor) {
        findEditor = [[SkTextView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [findEditor setFieldEditor:YES];
        [findEditor setRichText:NO];
    }
    return findEditor;
}

- (void)setFind:(NSString *)what replace:(NSString *)with {
    [findWhat autorelease];
    findWhat = [what copy];
    [replaceWith autorelease];
    replaceWith = [with copy];
}

- (void)readFindPanel {
    [findPanel makeFirstResponder:nil];  // ends editing, so the fields have their text
    [self setFind:[findField stringValue] replace:[replaceField stringValue]];
}

- (void)openFind:(NSMenuItem *)sender {
    if (!findPanel) [self buildFindPanel];
    EditorWindow *e = [self current];
    if (!e) return;
    findTarget = e;
    const NSRange sel = [e->text selectedRange];
    if (sel.length > 0 && sel.length < 200) {
        NSString *s = [[e->text string] substringWithRange:sel];
        if ([s rangeOfString:@"\n"].location == NSNotFound) [findField setStringValue:s];
    }
    [findPanel makeKeyAndOrderFront:nil];
    NSTextField *f = [sender tag] == 1 && [[findField stringValue] length] ? replaceField : findField;
    [findPanel makeFirstResponder:f];
    [f selectText:nil];
}

- (void)findNext:(NSMenuItem *)sender {
    if ([findPanel isKeyWindow]) [self readFindPanel];
    if ([findWhat length] == 0) [self openFind:nil];
    else [[self current] findNext:[sender tag] == 1 quiet:NO];
}
- (void)panelFind:(NSButton *)sender {
    [self readFindPanel];
    if ([findTarget findNext:[sender tag] == 1 quiet:NO]) [findTarget->window makeKeyAndOrderFront:nil];
    else [findPanel makeFirstResponder:findField];
}
- (void)panelReplace:(id)sender {
    [self readFindPanel];
    EditorWindow *e = findTarget;
    if (!e) return;
    const NSRange sel = [e->text selectedRange];
    if (sel.length > 0) {
        const NSUInteger opt = Checked(matchCase) ? NSLiteralSearch : NSCaseInsensitiveSearch | NSLiteralSearch;
        NSString *s = [[e->text string] substringWithRange:sel];
        if ([s compare:findWhat options:opt] == NSOrderedSame) {
            [e replaceRange:sel with:U(replaceWith)];
            [e->text setSelectedRange:NSMakeRange(sel.location + [replaceWith length], 0)];
        }
    }
    [e findNext:YES quiet:NO];
    [findPanel makeFirstResponder:sender];
}
- (void)panelReplaceAll:(id)sender {
    [self readFindPanel];
    [findTarget replaceAll];
    [findPanel makeFirstResponder:sender];
}
- (void)closeFind:(id)sender {
    (void)sender;
    [self readFindPanel];
    [findPanel orderOut:nil];
    if (findTarget) [findTarget->window makeKeyAndOrderFront:nil];
}

- (void)goToLine:(id)sender {
    (void)sender;
    EditorWindow *e = [self current];
    const std::u16string t = [e allText];
    const LineCol lc = LineColAt(t, NSMaxRange([e->text selectedRange]));
    NSAlert *a = [[[NSAlert alloc] init] autorelease];
    [a setMessageText:@"Go to line"];
    [a addButtonWithTitle:@"Go"];
    [a addButtonWithTitle:@"Cancel"];
    NSTextField *f = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)] autorelease];
    [f setStringValue:[NSString stringWithFormat:@"%ld", lc.line]];
    SetLabel(f, @"Line number");
    [a setAccessoryView:f];
#ifdef __APPLE__
    [a layout];
    [[a window] setInitialFirstResponder:f];
#endif
    if ([a runModal] != NSAlertFirstButtonReturn) return;
    size_t pos = 0;
    long lines = 0;
    if (!LineStart(t, [[f stringValue] integerValue], &pos, &lines)) {
        Message([NSString stringWithFormat:@"The document has %ld lines.", LineColAt(t, t.size()).line], nil);
        return;
    }
    [e->text setSelectedRange:NSMakeRange(pos, 0)];
    [e->text scrollRangeToVisible:NSMakeRange(pos, 0)];
}

- (void)insertTime:(id)sender {
    (void)sender;
    EditorWindow *e = [self current];
    NSString *t = [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                 dateStyle:NSDateFormatterShortStyle
                                                 timeStyle:NSDateFormatterShortStyle];
    const NSRange sel = [e->text selectedRange];
    [e replaceRange:sel with:U(t)];
    [e->text setSelectedRange:NSMakeRange(sel.location + [t length], 0)];
}

// ---- commands: Format, View

- (void)toggleWrap:(id)sender {
    (void)sender;
    g_set.wrap = !g_set.wrap;
    SaveInt(@"WordWrap", g_set.wrap);
    [self refreshAll];
    [[self current] tell:g_set.wrap ? @"Word wrap on" : @"Word wrap off"];
}
- (void)chooseFont:(id)sender {
    NSFontManager *m = [NSFontManager sharedFontManager];
    [m setSelectedFont:EditorFont(100) isMultiple:NO];
    [m orderFrontFontPanel:sender];
}
- (void)zoom:(NSMenuItem *)sender {
    g_set.zoom = [sender tag] == 0 ? 100 : Clamp(g_set.zoom + static_cast<int>([sender tag]), 10, 500);
    SaveInt(@"Zoom", g_set.zoom);
    [self refreshAll];
    [[self current] tell:[NSString stringWithFormat:@"Zoom %d%%", g_set.zoom]];
}
- (void)toggleStatus:(id)sender {
    (void)sender;
    g_set.statusBar = !g_set.statusBar;
    SaveInt(@"StatusBar", g_set.statusBar);
    [self refreshAll];
}
- (void)toggleTop:(id)sender {
    (void)sender;
    g_set.onTop = !g_set.onTop;
    SaveInt(@"AlwaysOnTop", g_set.onTop);
    [self refreshAll];
    [[self current] tell:g_set.onTop ? @"Always on top" : @"Not on top"];
}
- (void)sayWhere:(id)sender {
    (void)sender;
    EditorWindow *e = [self current];
    const LineCol lc = LineColAt([e allText], NSMaxRange([e->text selectedRange]));
    [e tell:[NSString stringWithFormat:@"Line %ld, column %ld, %@", lc.line, lc.col, EnglishName(g_lang)]];
}

// ---- commands: Language

- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {
    (void)t;
    return kPages * kSlots;
}
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row {
    (void)t;
    (void)c;
    const int p = static_cast<int>(row) / kSlots, k = static_cast<int>(row) % kSlots;
    return [NSString stringWithFormat:@"Page %d, %@: %@", p + 1, ShortcutName(k), LangLabel(slotEdit.lang[p][k])];
}
- (void)tableViewSelectionDidChange:(NSNotification *)n {
    (void)n;
    const NSInteger row = [slotTable selectedRow];
    if (row >= 0) [slotLanguage selectItemAtIndex:slotEdit.lang[row / kSlots][row % kSlots] + 2];
}
- (void)slotLanguageChanged:(id)sender {
    (void)sender;
    const NSInteger row = [slotTable selectedRow];
    if (row < 0) return;
    slotEdit.lang[row / kSlots][row % kSlots] = static_cast<int>([slotLanguage indexOfSelectedItem]) - 2;
    [slotTable reloadData];
}
- (void)slotDefaults:(id)sender {
    (void)sender;
    slotEdit = DefaultSlots(LangCount());
    [slotTable reloadData];
    [self tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                    object:slotTable]];
    Say(@"Default shortcuts restored. Press OK to keep them.");
}
- (void)dialogDone:(NSButton *)sender { [NSApp stopModalWithCode:[sender tag]]; }

static NSPanel *Dialog(NSString *title, CGFloat w, CGFloat h, id target) {  // with OK and Cancel
    NSPanel *d = [[[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                             styleMask:NSTitledWindowMask
                                               backing:NSBackingStoreBuffered
                                                 defer:NO] autorelease];
    [d setReleasedWhenClosed:NO];
    [d setTitle:title];
    NSButton *ok = Button(@"OK", NSMakeRect(w - 108, 12, 96, 30), target, @selector(dialogDone:));
    [ok setTag:1];
    [ok setKeyEquivalent:@"\r"];
    NSButton *cancel = Button(@"Cancel", NSMakeRect(w - 208, 12, 96, 30), target, @selector(dialogDone:));
    [cancel setKeyEquivalent:@"\033"];
    [[d contentView] addSubview:cancel];
    [[d contentView] addSubview:ok];
    [d center];
    return d;
}
static bool RunDialog(NSPanel *d) {
    const NSInteger r = [NSApp runModalForWindow:d];
    [d orderOut:nil];
    return r == 1;
}

- (void)setUpShortcuts:(id)sender {
    (void)sender;
    slotEdit = g_set.slots;
    NSPanel *d = Dialog(@"Language shortcuts (Option+1 to Option+0)", 500, 440, self);
    NSView *c = [d contentView];
    [c addSubview:Label(@"Press Option with a number (1 to 0) to switch to a language. Option+Minus goes to the next page of "
                        @"10 shortcuts. Pick a shortcut in the list, then choose its language.",
                        NSMakeRect(16, 380, 468, 48))];
    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame:NSMakeRect(16, 120, 468, 250)] autorelease];
    [sv setHasVerticalScroller:YES];
    [sv setBorderType:NSBezelBorder];
    slotTable = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 450, 250)] autorelease];
    NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier:@"shortcut"] autorelease];
    [col setWidth:440];
    [col setEditable:NO];
    [slotTable addTableColumn:col];
    [slotTable setHeaderView:nil];
    [slotTable setDataSource:self];
    [slotTable setDelegate:self];
    SetLabel(slotTable, @"Shortcuts");
    [sv setDocumentView:slotTable];
    [c addSubview:sv];
    [c addSubview:Label(@"Language for this shortcut:", NSMakeRect(16, 88, 190, 20))];
    NSMutableArray *names = [NSMutableArray array];
    for (int i = kNoLanguage; i < LangCount(); ++i) [names addObject:LangLabel(i)];
    slotLanguage = PopUp(NSMakeRect(210, 84, 274, 26), @"Language for this shortcut", names, 0);
    [slotLanguage setTarget:self];
    [slotLanguage setAction:@selector(slotLanguageChanged:)];
    [c addSubview:slotLanguage];
    [c addSubview:Button(@"Restore the default shortcuts", NSMakeRect(12, 48, 240, 30), self, @selector(slotDefaults:))];
    [slotTable reloadData];
    [slotTable selectRowIndexes:[NSIndexSet indexSetWithIndex:static_cast<NSUInteger>(g_page * kSlots)] byExtendingSelection:NO];
    [d setInitialFirstResponder:slotTable];
    const bool ok = RunDialog(d);
    [slotTable setDataSource:nil];
    [slotTable setDelegate:nil];
    slotTable = nil;
    slotLanguage = nil;
    if (!ok) return;
    g_set.slots = slotEdit;
    for (int p = 0; p < kPages; ++p)
        SaveStr([NSString stringWithFormat:@"LanguageShortcuts%d", p + 1], SlotsToString(g_set.slots.lang[p], LangIds()));
    [self updateMenus];
    [[self current] tell:PageSummary(g_page)];
}

// The editor's own key changes for the current language: a small text file (the format of "my
// keys", D21), opened in a window of the editor. Nothing outside the editor changes.
- (void)editKeys:(id)sender {
    (void)sender;
    const int lang = g_lang >= 0 ? g_lang : g_set.lastIndian;
    NSString *p = KeysPath(lang);
    if (![[NSFileManager defaultManager] fileExistsAtPath:p]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:[p stringByDeletingLastPathComponent]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        char *head = SulekhaneeFormatCustomKeys(nullptr, 0, (U8(EnglishName(lang)) + " (Sulekhanee Editor only)").c_str());
        const bool ok = WriteAll(p, head);
        SulekhaneeFreeString(head);
        if (!ok) {
            Message(@"Cannot create the keyboard layout file.", p);
            return;
        }
    }
    [self openFile:p];
    [[self current] tell:[NSString stringWithFormat:@"The keyboard layout file of %@ is open. Change it and save it; the "
                                                    @"editor then uses it. In this file AltGr means the Option key.",
                                                    EnglishName(lang)]];
}

- (void)reloadKeys:(id)sender {
    (void)sender;
    const int lang = g_lang >= 0 ? g_lang : g_set.lastIndian;
    EngineFor(lang);
    const std::string problems = LoadKeys(lang, true);
    if (problems.empty()) [[self current] tell:[NSString stringWithFormat:@"Keyboard layout of %@ reloaded", EnglishName(lang)]];
    else Message(@"Some lines of the keyboard layout file could not be read.", N8(problems));
}

- (void)openPage:(NSMenuItem *)sender {
    static NSString *const kPagesOfHelp[] = {@"KEYBOARDS", @"EDITOR_MAC", @"USER_MANUAL"};
    NSString *name = kPagesOfHelp[[sender tag]];
    NSString *p = [[NSBundle mainBundle] pathForResource:name ofType:@"html" inDirectory:@"docs"];
    if (p) [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:p]];
    else Message([NSString stringWithFormat:@"%@.html was not found in this program.", name], nil);
}

// ---- commands: Tools

static std::u16string ToAsciiDigits(const std::u16string &t, int) { return sulekhani::editor::IndicDigitsToAscii(t); }
static std::u16string ToScriptDigits(const std::u16string &t, int zero) {
    return sulekhani::editor::AsciiDigitsToScript(sulekhani::editor::IndicDigitsToAscii(t), static_cast<char16_t>(zero));
}
static std::u16string FromOldFont(const std::u16string &t, int font) { return ConvertOldFont(font, t); }

- (void)convertOldFont:(NSMenuItem *)sender {
    int font = static_cast<int>([sender tag]);
    if (font < 0) {
        font = OldFontOf(LangId(g_lang >= 0 ? g_lang : g_set.lastIndian));
        if (font < 0) font = g_set.oldFont;
    }
    [[self current] transform:FromOldFont
                          arg:font
                         what:[NSString stringWithFormat:@"Converted %@ text to Unicode %@", kOldFontShort[font], kOldFontScripts[font]]];
    g_set.oldFont = font;
    SaveInt(@"OldFont", font);
}

- (void)digits:(NSMenuItem *)sender {
    if ([sender tag] == 0) {
        [[self current] transform:ToAsciiDigits arg:0 what:@"Digits changed to 0-9"];
        return;
    }
    const int lang = g_lang >= 0 ? g_lang : g_set.lastIndian;
    [[self current] transform:ToScriptDigits arg:DigitZero(LangId(lang)) what:@"Digits changed"];
}

- (void)wordCount:(id)sender {
    (void)sender;
    EditorWindow *e = [self current];
    const NSRange sel = [e->text selectedRange];
    const Counts c = CountText(sel.length ? U([[e->text string] substringWithRange:sel]) : [e allText]);
    Message(sel.length ? @"Word count of the selection" : @"Word count of the document",
            [NSString stringWithFormat:@"%ld words\n%ld characters\n%ld characters without spaces\n%ld lines", c.words, c.chars,
                                       c.nonSpace, c.lines]);
}

- (void)openSettings:(id)sender {
    (void)sender;
    NSPanel *d = Dialog(@"Sulekhanee Editor settings", 560, 330, self);
    NSView *c = [d contentView];
    NSMutableArray *start = [NSMutableArray arrayWithObjects:@"The language I used last", @"English", nil];
    for (int i = 0; i < LangCount(); ++i) [start addObject:LangLabel(i)];
    NSMutableArray *keys = [NSMutableArray array];
    for (const SwitchKey &k : kSwitchKeys) [keys addObject:k.name];
    NSArray *english = [NSArray arrayWithObjects:@"US English (built into the editor)", @"The keyboard that is on in macOS", nil];
    NSArray *enc = [NSArray arrayWithObjects:kEncodingNames count:static_cast<NSUInteger>(kEncodings)];
    struct Row {
        NSString *label;
        NSArray *items;
        int value;
        NSPopUpButton *popup;
    } rows[] = {{@"Language when the editor starts:", start, g_set.startLang + 2, nil},
                {@"Switch English and language with:", keys, g_set.switchKey, nil},
                {@"Keyboard layout for English:", english, g_set.englishSystem ? 1 : 0, nil},
                {@"Save new files in this encoding:", enc, g_set.newEncoding, nil}};
    CGFloat y = 288;
    for (Row &r : rows) {
        [c addSubview:Label(r.label, NSMakeRect(16, y, 230, 20))];
        r.popup = PopUp(NSMakeRect(250, y - 4, 294, 26), r.label, r.items, r.value);
        [c addSubview:r.popup];
        y -= 34;
    }
    NSButton *announce = CheckBox(@"Say the language name when it changes", NSMakeRect(16, y, 520, 20), g_set.announce);
    NSButton *top = CheckBox(@"Keep the editor windows always on top", NSMakeRect(16, y - 28, 520, 20), g_set.onTop);
    [c addSubview:announce];
    [c addSubview:top];
    [c addSubview:Label(@"These settings are for Sulekhanee Editor only. They do not change the Sulekhanee input sources in "
                        @"macOS or any other program.",
                        NSMakeRect(16, y - 72, 528, 36))];
    [d setInitialFirstResponder:rows[0].popup];
    if (!RunDialog(d)) return;
    g_set.startLang = static_cast<int>([rows[0].popup indexOfSelectedItem]) - 2;
    g_set.switchKey = static_cast<int>([rows[1].popup indexOfSelectedItem]);
    g_set.englishSystem = [rows[2].popup indexOfSelectedItem] == 1;
    g_set.newEncoding = static_cast<int>([rows[3].popup indexOfSelectedItem]);
    g_set.announce = Checked(announce);
    g_set.onTop = Checked(top);
    SaveInt(@"StartLanguage", g_set.startLang);
    SaveInt(@"SwitchKey", g_set.switchKey);
    SaveInt(@"EnglishUsesSystemKeyboard", g_set.englishSystem);
    SaveInt(@"NewFileEncoding", g_set.newEncoding);
    SaveInt(@"Announce", g_set.announce);
    SaveInt(@"AlwaysOnTop", g_set.onTop);
    [self refreshAll];
    [[self current] tell:@"Settings saved"];
}

- (void)about:(id)sender {
    (void)sender;
    Message([NSString stringWithFormat:@"%@ %s", kAppName, SK_VERSION_STR],
            @"Part of Sulekhanee Native Keyboard (GPL-3.0-or-later).\n"
            @"Sulekhanee and its Windows version: Dr. Narayan Raikar.\n"
            @"macOS version: Dr. Gopalakrishna Hangari.\n\n"
            @"Nudi / Baraha conversion is based on ASCII2Unicode by Aravinda VK (GPL-3.0-or-later). Kruti Dev, Bamini and "
            @"Bijoy conversion is ported from legacy-fonts-to-unicode (MIT), which builds on BharatType, aril and "
            @"bijoy2unicode (MIT).");
}

// ---- the application

- (void)applicationWillFinishLaunching:(NSNotification *)n {
    (void)n;
    [self buildMenus];
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    (void)n;
    if (g_selfTest) {
        exit([self selfTest]);
    }
    if ([editors count] == 0) [self newEditor];
    [self setLanguage:g_set.startLang == -2 ? g_set.lastLang : g_set.startLang announce:NO];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)application:(NSApplication *)a openFiles:(NSArray *)files {
    for (NSString *f in files) [self openFile:f];
    [a replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)visible {
    (void)a;
    if (!visible && [editors count] == 0) [self newEditor];
    return YES;
}

- (void)applicationDidBecomeActive:(NSNotification *)n {  // a key file may have been saved elsewhere
    (void)n;
    if (g_lang >= 0) LoadKeys(g_lang, false);
    g_lastView = nil;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a {
    (void)a;
    for (EditorWindow *e in [NSArray arrayWithArray:editors]) {
        if (e->modified) [e->window makeKeyAndOrderFront:nil];
        if (![e confirmDiscard]) return NSTerminateCancel;
    }
    return NSTerminateNow;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a {
    (void)a;
    return YES;
}

// ---- self-test (mac/build.sh runs it): the real window and typing path, fed with key events

static int g_pass = 0, g_fail = 0;
static FILE *g_log = nullptr;
static void Report(const char *name, bool ok, const std::u16string &got, const std::u16string &want) {
    ok ? ++g_pass : ++g_fail;
    if (!ok) fprintf(g_log, "FAIL %s\n  got:  %s\n  want: %s\n", name, U8(N(got)).c_str(), U8(N(want)).c_str());
}
static void Expect(const char *name, const std::u16string &got, const std::u16string &want) {
    Report(name, got == want, got, want);
}
static void Expect(const char *name, bool ok) { Report(name, ok, ok ? u"yes" : u"no", u"yes"); }

struct TestKey {
    int code;
    NSUInteger flags;
};
static void Feed(EditorWindow *e, NSTextView *view, std::initializer_list<TestKey> keys) {
    for (const TestKey &k : keys)
        [view keyDown:[NSEvent keyEventWithType:NSKeyDown
                                       location:NSZeroPoint
                                  modifierFlags:k.flags
                                      timestamp:0
                                   windowNumber:[e->window windowNumber]
                                        context:nil
                                     characters:@"?"
                    charactersIgnoringModifiers:@"?"
                                      isARepeat:NO
                                        keyCode:static_cast<unsigned short>(k.code)]];
}
// Lets the event end, so that Undo sees what was done so far as a step of its own.
static void EndEvent() {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
}
static NSMenuItem *Tagged(NSInteger tag) {
    NSMenuItem *i = [[[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""] autorelease];
    [i setTag:tag];
    return i;
}

- (int)selfTest {
    g_log = stdout;
    const std::vector<std::string> ids = LangIds();
    const auto lang = [&](const char *id) {
        return static_cast<int>(std::find(ids.begin(), ids.end(), std::string(id)) - ids.begin());
    };
    const int kn = lang("KN"), sa = lang("SA"), hi = lang("HI"), gu = lang("GU");
    const NSUInteger S = NSEventModifierFlagShift, C = NSEventModifierFlagCapsLock, O = NSEventModifierFlagOption;
    EditorWindow *e = [self newEditor];
    const auto typed = [&](int l, std::initializer_list<TestKey> keys) {
        [e setDocument:u"" path:nil encoding:Encoding::Utf8];
        [self setLanguage:l announce:NO];
        Feed(e, e->text, keys);
        return [e allText];
    };
    Expect("kn k e", typed(kn, {{kVK_ANSI_K, 0}, {kVK_ANSI_E, 0}}), u"ಕೆ");
    Expect("kn k a i (inherent a, then a standalone vowel)", typed(kn, {{kVK_ANSI_K, 0}, {kVK_ANSI_A, 0}, {kVK_ANSI_I, 0}}), u"ಕಇ");
    Expect("kn k Shift+a", typed(kn, {{kVK_ANSI_K, 0}, {kVK_ANSI_A, S}}), u"ಕಾ");
    Expect("kn k Space e", typed(kn, {{kVK_ANSI_K, 0}, {kVK_Space, 0}, {kVK_ANSI_E, 0}}), u"ಕ ಎ");
    Expect("kn k Shift+r Shift+x (replaces the letter before the caret)",
           typed(kn, {{kVK_ANSI_K, 0}, {kVK_ANSI_R, S}, {kVK_ANSI_X, S}}), u"ಕೄ");
    Expect("kn Caps k e", typed(kn, {{kVK_ANSI_K, C}, {kVK_ANSI_E, 0}}), u"ಕ್ಷೆ");
    Expect("sa . . (double danda)", typed(sa, {{kVK_ANSI_Period, 0}, {kVK_ANSI_Period, 0}}), u"॥");
    Expect("sa s o a (avagraha)", typed(sa, {{kVK_ANSI_S, 0}, {kVK_ANSI_O, 0}, {kVK_ANSI_A, 0}}), u"सोऽ");
    Expect("English Shift+h i", typed(-1, {{kVK_ANSI_H, S}, {kVK_ANSI_I, 0}}), u"Hi");
    Expect("English Caps h", typed(-1, {{kVK_ANSI_H, C}}), u"H");

    // the text before the caret decides, also when it was there already
    [e setDocument:u"ಕ" path:nil encoding:Encoding::Utf8];
    [e->text setSelectedRange:NSMakeRange(1, 0)];
    [self setLanguage:kn announce:NO];
    Feed(e, e->text, {{kVK_ANSI_E, 0}});
    Expect("kn e after an existing ka", [e allText], u"ಕೆ");
    Expect("typing marks the document as changed", e->modified);
    [e->text setSelectedRange:NSMakeRange(0, 2)];
    Feed(e, e->text, {{kVK_ANSI_G, 0}});
    Expect("typing replaces the selection", [e allText], u"ಗ");

    // Option+number (D35)
    g_page = 0;
    Feed(e, e->text, {{kVK_ANSI_3, O}});
    Expect("Option+3 is Hindi", g_lang == hi);
    Feed(e, e->text, {{kVK_ANSI_0, O}});
    Expect("Option+0 is English", g_lang == -1);
    Feed(e, e->text, {{kVK_ANSI_Minus, O}, {kVK_ANSI_1, O}});
    Expect("Option+Minus, then Option+1 is Gujarati", g_lang == gu);
    Feed(e, e->text, {{kVK_ANSI_7, O}});
    Expect("a shortcut with no language changes nothing", g_lang == gu);
    Feed(e, e->text, {{kVK_ANSI_Minus, O}});
    Expect("Option+Minus again is page 1", g_page == 0);
    Expect("language shortcuts type nothing", [e allText], u"ಗ");
    [self switchLanguage:nil];
    [self switchLanguage:nil];
    Expect("the switch shortcut comes back to the last language", g_lang == gu);

    // old fonts, digits, Undo as one step
    [e setDocument:u"fdlku" path:nil encoding:Encoding::Utf8];
    [self setLanguage:hi announce:NO];
    EndEvent();
    [self convertOldFont:Tagged(-1)];
    Expect("Kruti Dev to Unicode (font of the language)", [e allText], u"किसान");
    EndEvent();
    [[e->text undoManager] undo];
    Expect("Undo of the Kruti Dev conversion", [e allText], u"fdlku");
    [e setDocument:u"ªÀµÀð" path:nil encoding:Encoding::Utf8];
    [self convertOldFont:Tagged(0)];
    Expect("Nudi to Unicode", [e allText], u"ವರ್ಷ");
    [e setDocument:u"12 ೩" path:nil encoding:Encoding::Utf8];
    [self setLanguage:kn announce:NO];
    [self digits:Tagged(1)];
    Expect("digits to Kannada", [e allText], u"೧೨ ೩");
    [self digits:Tagged(0)];
    Expect("digits to 0-9", [e allText], u"12 3");

    // find and replace
    [self buildFindPanel];
    findTarget = e;
    [e setDocument:u"ಕ b ಕ B" path:nil encoding:Encoding::Utf8];
    [self setFind:@"ಕ" replace:@"ಖಾ"];
    Expect("find", [e findNext:YES quiet:YES] && NSEqualRanges([e->text selectedRange], NSMakeRange(0, 1)));
    Expect("find next", [e findNext:YES quiet:YES] && NSEqualRanges([e->text selectedRange], NSMakeRange(4, 1)));
    Expect("find goes on from the top", [e findNext:YES quiet:YES] && [e->text selectedRange].location == 0);
    Expect("find previous goes on from the bottom", [e findNext:NO quiet:YES] && [e->text selectedRange].location == 4);
    EndEvent();
    Expect("replace all counts", [e replaceAll] == 2);
    Expect("replace all", [e allText], u"ಖಾ b ಖಾ B");
    EndEvent();
    [[e->text undoManager] undo];
    Expect("Undo of replace all", [e allText], u"ಕ b ಕ B");
    [self setFind:@"b" replace:@"c"];
    Expect("not matching case", [e replaceAll] == 2);
    [e setDocument:u"b B bb" path:nil encoding:Encoding::Utf8];
    [matchCase setState:1];
    [wholeWord setState:1];
    Expect("match case and whole word", [e replaceAll] == 1);
    Expect("match case and whole word, text", [e allText], u"c B bb");
    [matchCase setState:0];
    [wholeWord setState:0];
    [self setLanguage:kn announce:NO];
    [findPanel makeKeyAndOrderFront:nil];
    [findPanel makeFirstResponder:findField];
    Expect("the Find box uses the editor's typing", [findPanel firstResponder] == findEditor && findEditor != nil);
    Feed(e, findEditor, {{kVK_ANSI_K, 0}, {kVK_ANSI_E, 0}});
    [self readFindPanel];
    Expect("typing Kannada in the Find box", U(findWhat), u"ಕೆ");
    [findPanel orderOut:nil];

    // saving and opening
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"sulekhanee_editor_selftest.txt"];
    std::string bytes;
    [e setDocument:u"ಕನ್ನಡ\r\nline\r\n" path:nil encoding:Encoding::Utf8];
    Expect("lines end with LF inside", [e allText], u"ಕನ್ನಡ\nline\n");
    Expect("save", [e writeTo:file encoding:Encoding::Utf8] && ReadAll(file, &bytes));
    Expect("a Windows file keeps CR LF", sulekhani::editor::FromUtf8Lenient(bytes), u"ಕನ್ನಡ\r\nline\r\n");
    Expect("saved is not changed", !e->modified);
    [e setDocument:u"ಕ\nb" path:nil encoding:Encoding::Utf8];
    [e writeTo:file encoding:Encoding::Utf16Le];
    Expect("open UTF-16", [e openPath:file] && e->encoding == Encoding::Utf16Le);
    Expect("open UTF-16, text", [e allText], u"ಕ\nb");
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    const std::string docx = [self wordFileOf:e title:@"t"];
    Expect("Word export", docx.size() > 500 && docx.compare(0, 2, "PK") == 0);

    // looks, menus, dialogs: every setting can be applied, every command has a target
    for (int i = 0; i < 2; ++i) {
        [self toggleWrap:nil];
        [self toggleStatus:nil];
        [self toggleTop:nil];
        [self zoom:Tagged(i ? 0 : 50)];
    }
    Expect("text is still there after changing the looks", [e allText], u"ಕ\nb");
    int items = 0, dead = 0;
    NSMutableArray *todo = [NSMutableArray arrayWithObjects:[NSApp mainMenu], [self textMenu], nil];
    NSMutableSet *keys = [NSMutableSet set];
    int clash = 0;
    while ([todo count]) {
        NSMenu *m = [[[todo lastObject] retain] autorelease];
        [todo removeLastObject];
        for (NSMenuItem *i in [m itemArray]) {
            if ([i isSeparatorItem]) continue;
            if ([i hasSubmenu]) {
                [todo addObject:[i submenu]];
                continue;
            }
            ++items;
            if ([i target] == self && ![self respondsToSelector:[i action]]) ++dead;
            if ([[i keyEquivalent] length]) {
                NSString *k = [NSString stringWithFormat:@"%@/%lu", [i keyEquivalent], static_cast<unsigned long>([i keyEquivalentModifierMask])];
                if ([keys containsObject:k] && ![[i keyEquivalent] isEqual:@"u"]) ++clash;
                [keys addObject:k];
            }
        }
    }
    Expect("menus are built", items > 90);
    Expect("every menu command exists", dead == 0);
    Expect("no two commands share a shortcut", clash == 0);
    Expect("Select language submenu", [languageMenu numberOfItems] == LangCount() + 1);

    fprintf(g_log, "SulekhaneeEditor self-test: %d passed, %d failed\n", g_pass, g_fail);
    fflush(g_log);
    return g_fail ? 1 : 0;
}

@end

int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    g_selfTest = argc > 1 && std::string(argv[1]) == "--selftest";
    [NSApplication sharedApplication];
    LoadSettings();
    g_app = [[AppDelegate alloc] init];
    [NSApp setDelegate:g_app];
    [NSApp run];
    [pool release];
    return 0;
}
