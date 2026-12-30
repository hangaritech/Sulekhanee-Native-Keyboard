// Tests of mac/editor/editor_core.h and mac/src/typing_memory.h; no macOS needed.
#include <cstdio>

#include "../editor/editor_core.h"
#include "../src/typing_memory.h"

using namespace sulekhani::maceditor;
using sulekhani::mac::TypingMemory;

static int g_pass = 0, g_fail = 0;
static void Check(const char* name, bool ok) {
    if (ok) {
        ++g_pass;
    } else {
        ++g_fail;
        std::printf("FAIL %s\n", name);
    }
}

static void Memory() {
    std::u16string before;
    int64_t caret = 0;
    {
        // D37: "ಕ", Space, and the app still shows the text from before the Space
        TypingMemory m;
        m.Typed(0, 0, u"", 0, u"ಕ", 1.0);
        m.Boundary(1, 1.1);
        Check("late app: Space is remembered", m.Context(1, 1.15, &before, &caret) && before == u" " && caret == 2);
        Check("app in time: the same", m.Context(2, 1.15, &before, &caret) && before == u" " && caret == 2);
        Check("a moment later the document decides", !m.Context(1, 1.9, &before, &caret) && caret == 1);
        Check("caret moved elsewhere: the document decides", !m.Context(7, 1.15, &before, &caret) && caret == 7);
    }
    {
        TypingMemory m;  // caret after ಜ in the document, then the nukta key, then a vowel key
        m.Typed(5, 5, u"ಅಜ", 0, u"\u0CBC", 1.0);
        Check("consonant from the document + our nukta", m.Context(6, 1.1, &before, &caret) && before == u"ಜ\u0CBC");
    }
    {
        TypingMemory m;  // । . = ॥ in a late app: the replacement goes to the real place
        m.Typed(4, 4, u"", 0, u"।", 1.0);
        Check("danda remembered", m.Context(4, 1.1, &before, &caret) && before == u"।" && caret == 5);
        m.Typed(4, 5, u"।", 1, u"॥", 1.1);
        Check("double danda replaces it", m.Context(5, 1.2, &before, &caret) && before == u"॥" && caret == 5);
    }
    {
        TypingMemory m;  // an app that reports no caret: only the memory is there
        m.Typed(-1, -1, u"", 0, u"ಕ", 1.0);
        Check("no caret: memory", m.Context(-1, 9.0, &before, &caret) && before == u"ಕ" && caret == -1);
        m.Boundary(-1, 9.1);
        Check("no caret: Space", m.Context(-1, 9.2, &before, &caret) && before == u" ");
        m.Typed(-1, -1, u" ", 0, u"ಕ", 9.3);
        m.Typed(-1, -1, u" ಕ", 0, u"್", 9.4);
        m.Backspace();
        Check("no caret: Backspace", m.Context(-1, 9.5, &before, &caret) && before == u" ಕ");
        m.Clear();
        Check("cleared", m.Context(-1, 9.6, &before, &caret) && before.empty());
    }
    {
        TypingMemory m;
        m.Typed(3, 3, u"", 0, u"ಕ", 1.0);
        m.Backspace();
        Check("after Backspace the document decides", !m.Context(3, 1.1, &before, &caret));
    }
    {
        // a spreadsheet cell: the first letter opens a new text box, which gets the next key
        TypingMemory m;
        m.Typed(-1, -1, u"", 0, u"ಕ", 1.0);
        m.FocusChanged(true, 1.02);
        Check("cell, no caret: the first letter is known", m.Context(-1, 5.0, &before, &caret) && before == u"ಕ");
        TypingMemory c;
        c.Typed(9, 9, u"xy", 0, u"ಕ", 1.0);
        c.FocusChanged(true, 1.01);
        c.FocusChanged(true, 1.02);  // one text box ends, the other starts
        Check("cell, caret late: the first letter only", c.Context(0, 1.1, &before, &caret) && before == u"ಕ" && caret == 1);
        Check("cell, caret in time", c.Context(1, 1.1, &before, &caret) && before == u"ಕ" && caret == 1);
        Check("cell, slow typing: the document decides", !c.Context(1, 3.0, &before, &caret) && caret == 1);
        c.FocusChanged(true, 1.03);
        c.Typed(1, 1, u"ಕ", 0, u"ಾ", 1.2);
        c.FocusChanged(true, 1.3);  // a click on the next cell
        Check("the next cell: the first vowel is standalone", c.Context(-1, 1.4, &before, &caret) && before.empty());
        c.Typed(-1, -1, u"", 0, u"ಕ", 2.0);
        c.FocusChanged(true, 2.1);
        c.Clear();  // an arrow key to the next cell
        Check("an arrow key: the same", c.Context(-1, 2.2, &before, &caret) && before.empty());
        c.Typed(9, 9, u"", 0, u"ಕ", 3.0);
        c.FocusChanged(true, 3.1);
        Check("cell, but it gives no text", c.Unreadable(1) == u"ಕ" && c.Unreadable(4).empty());
    }
    {
        TypingMemory m;
        m.Typed(-1, -1, u"", 0, u"ಕ", 1.0);
        m.FocusChanged(false, 1.02);
        Check("another app: nothing is known", m.Context(-1, 1.1, &before, &caret) && before.empty());
        m.Typed(-1, -1, u"", 0, u"ಕ", 2.0);
        m.FocusChanged(true, 3.6);
        Check("another text box later: nothing is known", m.Context(-1, 3.7, &before, &caret) && before.empty());
        m.Typed(-1, -1, u"", 0, u"ಕ", 4.0);  // the first letter there
        m.FocusChanged(true, 5.2);
        Check("a cell that opens slowly", m.Context(-1, 5.3, &before, &caret) && before == u"ಕ");
        m.Boundary(-1, 5.4);  // Tab or Return: the next cell
        m.FocusChanged(true, 5.45);
        Check("after Tab to the next field: nothing is known", m.Context(-1, 5.5, &before, &caret) && before.empty());
    }
}

int main() {
    Memory();
    const std::vector<std::string> ids = {"KN", "SA", "HI", "MR", "KOK", "TE", "TA", "ML", "PA", "GU", "BN", "AS", "OR"};
    Slots s = DefaultSlots(13);
    Check("page 1", SlotsToString(s.lang[0], ids) == "KN,SA,HI,MR,KOK,TE,TA,ML,PA,EN");
    Check("page 2", SlotsToString(s.lang[1], ids) == "GU,BN,AS,OR,-,-,-,-,-,EN");
    SlotsFromString("TA,-,EN,XX", ids, s.lang[0]);
    Check("shortcuts from text", SlotsToString(s.lang[0], ids) == "TA,-,EN,-,-,-,-,-,-,-");
    SlotsFromString("", ids, s.lang[0]);
    Check("empty text changes nothing", s.lang[0][0] == 6);

    Check("US a", UsEnglishChar(0x1E, false, false) == u'a');
    Check("US Shift+a", UsEnglishChar(0x1E, true, false) == u'A');
    Check("US Caps a", UsEnglishChar(0x1E, false, true) == u'A');
    Check("US Caps 1", UsEnglishChar(0x02, false, true) == u'1');
    Check("US Shift+1", UsEnglishChar(0x02, true, false) == u'!');
    Check("US Shift+'", UsEnglishChar(0x28, true, false) == u'"');
    Check("US backslash", UsEnglishChar(0x2B, false, false) == u'\\' && UsEnglishChar(0x2B, true, false) == u'|');
    Check("US /", UsEnglishChar(0x35, false, false) == u'/' && UsEnglishChar(0x35, true, false) == u'?');
    Check("US Space, none", UsEnglishChar(0x39, true, false) == u' ' && UsEnglishChar(0x1C, false, false) == 0);

    bool crlf = false;
    Check("CR LF", ToLf(u"a\r\nb\r\nc", &crlf) == u"a\nb\nc" && crlf);
    Check("LF and CR", ToLf(u"a\nb\rc", &crlf) == u"a\nb\nc" && !crlf);
    const std::u16string t = u"ಒಂದು\nಎರಡು\n";
    LineCol lc = LineColAt(t, 6);
    Check("line and column", lc.line == 2 && lc.col == 2);
    size_t pos = 0;
    long lines = 0;
    Check("line 2 starts at 5", LineStart(t, 2, &pos, &lines) && pos == 5);
    Check("no line 9", !LineStart(t, 9, &pos, &lines) && lines == 3);
    Counts c = CountText(u"ಕನ್ನಡ ನುಡಿ\nab");
    Check("word count", c.words == 3 && c.chars == 12 && c.nonSpace == 11 && c.lines == 2);
    Check("whole word", IsWholeWord(u"ಕ ಕಾ", 0, 1) && !IsWholeWord(u"ಕ ಕಾ", 2, 1) && IsWholeWord(u"कम।", 0, 2));
    Check("old font and digits", OldFontOf("MR") == 1 && OldFontOf("TE") == -1 && DigitZero("KN") == 0x0CE6);
    std::printf("editor_core_test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
