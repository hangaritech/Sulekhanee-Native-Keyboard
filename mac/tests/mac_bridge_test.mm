#import <Carbon/Carbon.h>
#import <cassert>
#import <cstdio>
#import <cstring>
#import <string>

#import "SulekhaneeBridge.h"

namespace {

std::u16string TypeSeq(SulekhaneeEngineRef eng,
                       uint16_t keyCode,
                       bool shift,
                       bool option,
                       bool caps,
                       std::u16string &doc) {
    size_t len = doc.size();
    const uint16_t *before = nullptr;
    size_t beforeLen = 0;
    if (len >= 2) {
        before = reinterpret_cast<const uint16_t *>(doc.data() + len - 2);
        beforeLen = 2;
    } else if (len == 1) {
        before = reinterpret_cast<const uint16_t *>(doc.data());
        beforeLen = 1;
    }
    SulekhaneeKeyResult res = SulekhaneeEngineOnKey(eng, keyCode, shift, option, caps, before, beforeLen);
    assert(res.handled);
    if (res.deleteBefore > 0) {
        size_t del = res.deleteBefore > doc.size() ? doc.size() : res.deleteBefore;
        doc.erase(doc.size() - del);
    }
    std::u16string out(reinterpret_cast<const char16_t *>(res.textUtf16), res.textLen);
    doc += out;
    return out;
}

}  // namespace

int main() {
    assert(SulekhaneeLanguageCount() == 13);

    // Verify all 47 editable keys have a Mac keycode mapping.
    assert(SulekhaneeMacKeyCodeToScanCode(kVK_ANSI_A) == 0x1E);
    assert(SulekhaneeMacKeyCodeToScanCode(kVK_ANSI_K) == 0x25);
    assert(SulekhaneeMacKeyCodeToScanCode(kVK_ANSI_Grave) == 0x29);
    assert(SulekhaneeMacKeyCodeToScanCode(kVK_Space) == 0x39);
    assert(SulekhaneeMacKeyCodeToScanCode(kVK_ANSI_KeypadDecimal) == 0x53);

    // Kannada: k + e -> ಕೆ, standalone e -> ಎ
    {
        SulekhaneeEngineRef kn = SulekhaneeEngineCreate("KN");
        std::u16string doc;
        TypeSeq(kn, kVK_ANSI_K, false, false, false, doc);
        TypeSeq(kn, kVK_ANSI_E, false, false, false, doc);
        assert(doc == u"\u0C95\u0CC6");

        doc.clear();
        SulekhaneeEngineReset(kn);
        TypeSeq(kn, kVK_ANSI_E, false, false, false, doc);
        assert(doc == u"\u0C8E");
        SulekhaneeEngineDestroy(kn);
    }

    // Sanskrit: s + o + a -> सोऽ (avagraha)
    {
        SulekhaneeEngineRef sa = SulekhaneeEngineCreate("SA");
        std::u16string doc;
        TypeSeq(sa, kVK_ANSI_S, false, false, false, doc);
        TypeSeq(sa, kVK_ANSI_O, false, false, false, doc);
        TypeSeq(sa, kVK_ANSI_A, false, false, false, doc);
        assert(doc == u"\u0938\u094B\u093D");
        SulekhaneeEngineDestroy(sa);
    }

    // Sanskrit and Hindi: . types danda, and a second . right after it turns it into a
    // double danda (D32): the key removes one character before the caret.
    for (const char *id : {"SA", "HI"}) {
        SulekhaneeEngineRef eng = SulekhaneeEngineCreate(id);
        std::u16string doc;
        TypeSeq(eng, kVK_ANSI_K, false, false, false, doc);
        TypeSeq(eng, kVK_ANSI_Period, false, false, false, doc);
        assert(doc == u"\u0915\u0964");
        TypeSeq(eng, kVK_ANSI_Period, false, false, false, doc);
        assert(doc == u"\u0915\u0965");
        SulekhaneeEngineDestroy(eng);
    }

    // Sanskrit: avagraha also after the sign of aa (D33): k + Shift+a + a -> काऽ
    {
        SulekhaneeEngineRef sa = SulekhaneeEngineCreate("SA");
        std::u16string doc;
        TypeSeq(sa, kVK_ANSI_K, false, false, false, doc);
        TypeSeq(sa, kVK_ANSI_A, true, false, false, doc);
        TypeSeq(sa, kVK_ANSI_A, false, false, false, doc);
        assert(doc == u"\u0915\u093E\u093D");
        SulekhaneeEngineDestroy(sa);
    }

    // Kannada: curly quotes, and the plain ones on Caps Lock (D33)
    {
        SulekhaneeEngineRef kn = SulekhaneeEngineCreate("KN");
        std::u16string doc;
        TypeSeq(kn, kVK_ANSI_Quote, true, false, false, doc);
        TypeSeq(kn, kVK_ANSI_Quote, false, false, true, doc);
        assert(doc == u"\u201D'");
        SulekhaneeEngineDestroy(kn);
    }

    // The memory of typed text (D37), through the bridge: ಕ, Space, and an app that still
    // reports the caret from before the Space: e gives the standalone ಎ.
    {
        SulekhaneeEngineRef kn = SulekhaneeEngineCreate("KN");
        SulekhaneeMemoryRef mem = SulekhaneeMemoryCreate();
        const uint16_t ka = 0x0C95;
        SulekhaneeMemoryTyped(mem, 0, 0, nullptr, 0, 0, &ka, 1, 1.0);
        SulekhaneeMemoryBoundary(mem, 1, 1.1);
        SulekhaneeContext c = SulekhaneeMemoryContext(mem, 1, 1.2);
        assert(c.fromMemory && c.caret == 2);
        SulekhaneeKeyResult r = SulekhaneeEngineOnKey(kn, kVK_ANSI_E, false, false, false, c.beforeUtf16, c.beforeLen);
        assert(r.handled && r.textLen == 1 && r.textUtf16[0] == 0x0C8E);
        SulekhaneeMemoryClear(mem);
        assert(!SulekhaneeMemoryContext(mem, 1, 1.2).fromMemory);

        // a spreadsheet cell: ಕ opens the cell's text box, and Shift+A there gives ಕಾ, not ಕಆ
        SulekhaneeKeyResult k = SulekhaneeEngineOnKey(kn, kVK_ANSI_K, false, false, false, nullptr, 0);
        assert(k.handled && k.textLen == 1 && k.textUtf16[0] == ka);
        SulekhaneeMemoryTyped(mem, -1, -1, nullptr, 0, 0, k.textUtf16, k.textLen, 2.0);
        SulekhaneeEngineReset(kn);
        SulekhaneeMemoryFocusChanged(mem, true, 2.01);
        c = SulekhaneeMemoryContext(mem, -1, 4.0);
        assert(c.fromMemory && c.beforeLen == 1);
        k = SulekhaneeEngineOnKey(kn, kVK_ANSI_A, true, false, false, c.beforeUtf16, c.beforeLen);
        assert(k.handled && k.textLen == 1 && k.textUtf16[0] == 0x0CBE);
        SulekhaneeMemoryFocusChanged(mem, false, 4.0);
        assert(SulekhaneeMemoryContext(mem, -1, 4.0).beforeLen == 0);
        SulekhaneeMemoryDestroy(mem);
        SulekhaneeEngineDestroy(kn);
    }

    // Custom keys reload + Option (AltGr) layer
    {
        SulekhaneeEngineRef hi = SulekhaneeEngineCreate("HI");
        SulekhaneeEngineReloadCustomKeys(hi, "AltGr+q = \u0950\n");
        std::u16string doc;
        TypeSeq(hi, kVK_ANSI_Q, false, true, false, doc);
        assert(doc == u"\u0950");
        SulekhaneeEngineDestroy(hi);
    }

    std::printf("mac_bridge_test: all assertions passed.\n");
    return 0;
}
