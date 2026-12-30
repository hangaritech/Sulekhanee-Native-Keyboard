#include "SulekhaneeBridge.h"

#include <Carbon/Carbon.h>

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "customkeys.h"
#include "engine.h"
#include "layout.h"
#include "typing_memory.h"

#include "tables_as.h"
#include "tables_bn.h"
#include "tables_gu.h"
#include "tables_hi.h"
#include "tables_kn.h"
#include "tables_kok.h"
#include "tables_ml.h"
#include "tables_mr.h"
#include "tables_or.h"
#include "tables_pa.h"
#include "tables_sa.h"
#include "tables_ta.h"
#include "tables_te.h"

using namespace sulekhani;

namespace {

struct LangEntry {
    SulekhaneeLanguageInfo info;
    const LayoutDef *layout;
};

const LangEntry kLanguages[] = {
    {{"KN",  "Kannada",   "ಕನ್ನಡ ಸುಲೇಖನೀ",   "kn-IN",  "org.computeraccess.inputmethod.Sulekhanee.KN"},  &t_kn::kLayout},
    {{"SA",  "Sanskrit",  "संस्कृतं सुलेखनी",  "sa-IN",  "org.computeraccess.inputmethod.Sulekhanee.SA"},  &t_sa::kLayout},
    {{"HI",  "Hindi",     "हिन्दी सुलेखनी",    "hi-IN",  "org.computeraccess.inputmethod.Sulekhanee.HI"},  &t_hi::kLayout},
    {{"MR",  "Marathi",   "मराठी सुलेखनी",     "mr-IN",  "org.computeraccess.inputmethod.Sulekhanee.MR"},  &t_mr::kLayout},
    {{"KOK", "Konkani",   "कोंकणी सुलेखनी",    "kok-IN", "org.computeraccess.inputmethod.Sulekhanee.KOK"}, &t_kok::kLayout},
    {{"TE",  "Telugu",    "తెలుగు సులేఖనీ",    "te-IN",  "org.computeraccess.inputmethod.Sulekhanee.TE"},  &t_te::kLayout},
    {{"TA",  "Tamil",     "தமிழ் சுலேகனீ",     "ta-IN",  "org.computeraccess.inputmethod.Sulekhanee.TA"},  &t_ta::kLayout},
    {{"ML",  "Malayalam", "മലയാളം സുലേഖനീ",    "ml-IN",  "org.computeraccess.inputmethod.Sulekhanee.ML"},  &t_ml::kLayout},
    {{"PA",  "Punjabi",   "ਪੰਜਾਬੀ ਸੁਲੇਖਨੀ",    "pa-IN",  "org.computeraccess.inputmethod.Sulekhanee.PA"},  &t_pa::kLayout},
    {{"GU",  "Gujarati",  "ગુજરાતી સુલેખની",   "gu-IN",  "org.computeraccess.inputmethod.Sulekhanee.GU"},  &t_gu::kLayout},
    {{"BN",  "Bengali",   "বাংলা সুলেখনী",     "bn-IN",  "org.computeraccess.inputmethod.Sulekhanee.BN"},  &t_bn::kLayout},
    {{"AS",  "Assamese",  "অসমীয়া সুলেখনী",   "as-IN",  "org.computeraccess.inputmethod.Sulekhanee.AS"},  &t_as::kLayout},
    {{"OR",  "Odia",      "ଓଡ଼ିଆ ସୁଲେଖନୀ",      "or-IN",  "org.computeraccess.inputmethod.Sulekhanee.OR"},  &t_or::kLayout},
};

constexpr size_t kLangCount = sizeof(kLanguages) / sizeof(kLanguages[0]);

struct MacKeyMap {
    uint16_t macKeyCode;
    uint8_t sc;
    uint8_t vk;
};

// Maps physical Mac ANSI / ISO / Space / KeypadDecimal keycodes to the
// Windows scan codes and virtual keys used by the Sulekhanee layout tables.
const MacKeyMap kMacKeyMap[] = {
    {kVK_ANSI_Grave,        0x29, 0xC0},
    {kVK_ANSI_1,            0x02, 0x31},
    {kVK_ANSI_2,            0x03, 0x32},
    {kVK_ANSI_3,            0x04, 0x33},
    {kVK_ANSI_4,            0x05, 0x34},
    {kVK_ANSI_5,            0x06, 0x35},
    {kVK_ANSI_6,            0x07, 0x36},
    {kVK_ANSI_7,            0x08, 0x37},
    {kVK_ANSI_8,            0x09, 0x38},
    {kVK_ANSI_9,            0x0A, 0x39},
    {kVK_ANSI_0,            0x0B, 0x30},
    {kVK_ANSI_Minus,        0x0C, 0xBD},
    {kVK_ANSI_Equal,        0x0D, 0xBB},

    {kVK_ANSI_Q,            0x10, 0x51},
    {kVK_ANSI_W,            0x11, 0x57},
    {kVK_ANSI_E,            0x12, 0x45},
    {kVK_ANSI_R,            0x13, 0x52},
    {kVK_ANSI_T,            0x14, 0x54},
    {kVK_ANSI_Y,            0x15, 0x59},
    {kVK_ANSI_U,            0x16, 0x55},
    {kVK_ANSI_I,            0x17, 0x49},
    {kVK_ANSI_O,            0x18, 0x4F},
    {kVK_ANSI_P,            0x19, 0x50},
    {kVK_ANSI_LeftBracket,  0x1A, 0xDB},
    {kVK_ANSI_RightBracket, 0x1B, 0xDD},
    {kVK_ANSI_Backslash,    0x2B, 0xDC},

    {kVK_ANSI_A,            0x1E, 0x41},
    {kVK_ANSI_S,            0x1F, 0x53},
    {kVK_ANSI_D,            0x20, 0x44},
    {kVK_ANSI_F,            0x21, 0x46},
    {kVK_ANSI_G,            0x22, 0x47},
    {kVK_ANSI_H,            0x23, 0x48},
    {kVK_ANSI_J,            0x24, 0x4A},
    {kVK_ANSI_K,            0x25, 0x4B},
    {kVK_ANSI_L,            0x26, 0x4C},
    {kVK_ANSI_Semicolon,    0x27, 0xBA},
    {kVK_ANSI_Quote,        0x28, 0xDE},

    {kVK_ANSI_Z,            0x2C, 0x5A},
    {kVK_ANSI_X,            0x2D, 0x58},
    {kVK_ANSI_C,            0x2E, 0x43},
    {kVK_ANSI_V,            0x2F, 0x56},
    {kVK_ANSI_B,            0x30, 0x42},
    {kVK_ANSI_N,            0x31, 0x4E},
    {kVK_ANSI_M,            0x32, 0x4D},
    {kVK_ANSI_Comma,        0x33, 0xBC},
    {kVK_ANSI_Period,       0x34, 0xBE},
    {kVK_ANSI_Slash,        0x35, 0xBF},

    {kVK_Space,             0x39, 0x20},
    {kVK_ANSI_KeypadDecimal,0x53, 0x6E},
};

bool MapMacKey(uint16_t macKeyCode, bool shift, bool option, bool capsLock, KeyInput *out) {
    for (const auto &m : kMacKeyMap) {
        if (m.macKeyCode == macKeyCode) {
            out->sc = m.sc;
            out->vk = m.vk;
            out->extended = false;
            // On macOS, Option (⌥) serves as the AltGr (Ctrl+Alt) layer.
            out->shift = (shift ? kShift : 0u) | (option ? (kCtrl | kAlt) : 0u);
            out->capsLock = capsLock;
            return true;
        }
    }
    return false;
}

const LangEntry *FindLangById(const char *langId) {
    if (!langId) return nullptr;
    for (size_t i = 0; i < kLangCount; ++i) {
        if (std::strcmp(kLanguages[i].info.langId, langId) == 0) {
            return &kLanguages[i];
        }
    }
    return nullptr;
}

char *DupCStr(const std::string &s) {
    char *p = static_cast<char *>(std::malloc(s.size() + 1));
    if (p) {
        std::memcpy(p, s.data(), s.size());
        p[s.size()] = '\0';
    }
    return p;
}

}  // namespace

struct SulekhaneeEngineOpaque {
    Engine engine;
    explicit SulekhaneeEngineOpaque(const LayoutDef &layout) : engine(layout) {}
};

size_t SulekhaneeLanguageCount(void) {
    return kLangCount;
}

const SulekhaneeLanguageInfo *SulekhaneeLanguageInfoAt(size_t index) {
    if (index >= kLangCount) return nullptr;
    return &kLanguages[index].info;
}

const SulekhaneeLanguageInfo *SulekhaneeLanguageForMode(const char *modeId) {
    if (!modeId) return nullptr;
    std::string mode(modeId);
    for (size_t i = 0; i < kLangCount; ++i) {
        if (mode == kLanguages[i].info.modeId) {
            return &kLanguages[i].info;
        }
        std::string suffix = std::string(".") + kLanguages[i].info.langId;
        if (mode.size() >= suffix.size() &&
            mode.compare(mode.size() - suffix.size(), suffix.size(), suffix) == 0) {
            return &kLanguages[i].info;
        }
    }
    return nullptr;
}

const SulekhaneeLanguageInfo *SulekhaneeLanguageForId(const char *langId) {
    const LangEntry *entry = FindLangById(langId);
    return entry ? &entry->info : nullptr;
}

SulekhaneeEngineRef SulekhaneeEngineCreate(const char *langId) {
    const LangEntry *entry = FindLangById(langId);
    if (!entry) entry = &kLanguages[0];
    return new SulekhaneeEngineOpaque(*entry->layout);
}

void SulekhaneeEngineDestroy(SulekhaneeEngineRef engine) {
    delete engine;
}

void SulekhaneeEngineReset(SulekhaneeEngineRef engine) {
    if (engine) engine->engine.Reset();
}

void SulekhaneeEngineReloadCustomKeys(SulekhaneeEngineRef engine, const char *utf8Content) {
    if (!engine) return;
    if (!utf8Content || !utf8Content[0]) {
        engine->engine.SetCustomKeys({});
        return;
    }
    std::vector<std::string> errors;
    auto keys = ParseCustomKeys(utf8Content, &errors);
    engine->engine.SetCustomKeys(std::move(keys));
}

bool SulekhaneeEngineWouldHandle(SulekhaneeEngineRef engine,
                                 uint16_t macKeyCode,
                                 bool shift,
                                 bool option,
                                 bool capsLock) {
    if (!engine) return false;
    KeyInput key;
    if (!MapMacKey(macKeyCode, shift, option, capsLock, &key)) return false;
    return engine->engine.WouldHandle(key);
}

SulekhaneeKeyResult SulekhaneeEngineOnKey(SulekhaneeEngineRef engine,
                                          uint16_t macKeyCode,
                                          bool shift,
                                          bool option,
                                          bool capsLock,
                                          const uint16_t *beforeUtf16,
                                          size_t beforeLen) {
    SulekhaneeKeyResult result{};
    if (!engine) return result;

    KeyInput key;
    if (!MapMacKey(macKeyCode, shift, option, capsLock, &key)) return result;

    std::u16string before;
    if (beforeUtf16 && beforeLen > 0) {
        before.assign(reinterpret_cast<const char16_t *>(beforeUtf16), beforeLen);
    }

    KeyResult r = engine->engine.OnKey(key, before);
    result.handled = r.handled;
    result.deleteBefore = static_cast<uint32_t>(r.deleteBefore);
    size_t copyLen = std::min<size_t>(r.text.size(), 31);
    for (size_t i = 0; i < copyLen; ++i) {
        result.textUtf16[i] = static_cast<uint16_t>(r.text[i]);
    }
    result.textUtf16[copyLen] = 0;
    result.textLen = static_cast<uint32_t>(copyLen);
    return result;
}

struct SulekhaneeMemoryOpaque {
    sulekhani::mac::TypingMemory memory;
};

SulekhaneeMemoryRef SulekhaneeMemoryCreate(void) {
    return new SulekhaneeMemoryOpaque;
}

void SulekhaneeMemoryDestroy(SulekhaneeMemoryRef memory) {
    delete memory;
}

void SulekhaneeMemoryClear(SulekhaneeMemoryRef memory) {
    if (memory) memory->memory.Clear();
}

void SulekhaneeMemoryFocusChanged(SulekhaneeMemoryRef memory, bool sameApp, double now) {
    if (memory) memory->memory.FocusChanged(sameApp, now);
}

static void SetBefore(SulekhaneeContext *c, const std::u16string &before) {
    c->beforeLen = static_cast<uint32_t>(before.size());
    for (size_t i = 0; i < before.size(); ++i) c->beforeUtf16[i] = static_cast<uint16_t>(before[i]);
}

SulekhaneeContext SulekhaneeMemoryContext(SulekhaneeMemoryRef memory, int64_t docCaret, double now) {
    SulekhaneeContext c{};
    c.caret = docCaret;
    if (!memory) return c;
    std::u16string before;
    c.fromMemory = memory->memory.Context(docCaret, now, &before, &c.caret);
    SetBefore(&c, before);
    return c;
}

SulekhaneeContext SulekhaneeMemoryUnreadable(SulekhaneeMemoryRef memory, int64_t docCaret) {
    SulekhaneeContext c{};
    c.caret = docCaret;
    if (!memory) return c;
    const std::u16string before = memory->memory.Unreadable(docCaret);
    c.fromMemory = !before.empty();
    SetBefore(&c, before);
    return c;
}

static std::u16string ToU16(const uint16_t *s, size_t n) {
    return s && n ? std::u16string(reinterpret_cast<const char16_t *>(s), n) : std::u16string();
}

void SulekhaneeMemoryTyped(SulekhaneeMemoryRef memory,
                           int64_t docCaret,
                           int64_t caret,
                           const uint16_t *beforeUtf16,
                           size_t beforeLen,
                           uint32_t deleted,
                           const uint16_t *textUtf16,
                           size_t textLen,
                           double now) {
    if (!memory) return;
    memory->memory.Typed(docCaret, caret, ToU16(beforeUtf16, beforeLen), deleted, ToU16(textUtf16, textLen), now);
}

void SulekhaneeMemoryBoundary(SulekhaneeMemoryRef memory, int64_t docCaret, double now) {
    if (memory) memory->memory.Boundary(docCaret, now);
}

void SulekhaneeMemoryBackspace(SulekhaneeMemoryRef memory) {
    if (memory) memory->memory.Backspace();
}

uint8_t SulekhaneeMacKeyCodeToScanCode(uint16_t macKeyCode) {
    for (const auto &m : kMacKeyMap) {
        if (m.macKeyCode == macKeyCode) return m.sc;
    }
    return 0;
}

size_t SulekhaneeEditableKeyCount(void) {
    return kEditableKeyCount;
}

uint8_t SulekhaneeEditableKeyScanCode(size_t index) {
    if (index >= kEditableKeyCount) return 0;
    return kEditableKeys[index].sc;
}

const char *SulekhaneeEditableKeyName(size_t index) {
    if (index >= kEditableKeyCount) return "";
    return kEditableKeys[index].name;
}

char *SulekhaneeKeyDisplayName(uint8_t sc, uint8_t state) {
    std::string name = KeyName(sc, state);
    // Present Option instead of AltGr on macOS while keeping file format compatible.
    size_t pos = name.find("AltGr+");
    if (pos != std::string::npos) {
        name.replace(pos, 6, "Option+");
    }
    return DupCStr(name);
}

void SulekhaneeFreeString(char *str) {
    std::free(str);
}

size_t SulekhaneeParseCustomKeys(const char *utf8Content,
                                 SulekhaneeCustomKeyItem **outItems,
                                 char **outErrors) {
    if (outItems) *outItems = nullptr;
    if (outErrors) *outErrors = nullptr;
    if (!utf8Content) return 0;

    std::vector<std::string> errors;
    std::vector<CustomKey> parsed = ParseCustomKeys(utf8Content, &errors);

    if (outErrors && !errors.empty()) {
        std::string joined;
        for (size_t i = 0; i < errors.size(); ++i) {
            if (i > 0) joined += '\n';
            joined += errors[i];
        }
        *outErrors = DupCStr(joined);
    }

    if (parsed.empty() || !outItems) return 0;

    SulekhaneeCustomKeyItem *items = static_cast<SulekhaneeCustomKeyItem *>(
        std::calloc(parsed.size(), sizeof(SulekhaneeCustomKeyItem)));
    for (size_t i = 0; i < parsed.size(); ++i) {
        items[i].sc = parsed[i].sc;
        items[i].state = parsed[i].state;
        items[i].vowel = parsed[i].vowel;
        items[i].textUtf8 = DupCStr(ToUtf8(parsed[i].text));
        items[i].matraUtf8 = DupCStr(ToUtf8(parsed[i].matra));
    }
    *outItems = items;
    return parsed.size();
}

void SulekhaneeFreeCustomKeyItems(SulekhaneeCustomKeyItem *items, size_t count) {
    if (!items) return;
    for (size_t i = 0; i < count; ++i) {
        std::free(items[i].textUtf8);
        std::free(items[i].matraUtf8);
    }
    std::free(items);
}

char *SulekhaneeFormatCustomKeys(const SulekhaneeCustomKeyItem *items,
                                 size_t count,
                                 const char *languageEnglishName) {
    std::vector<CustomKey> keys;
    keys.reserve(count);
    for (size_t i = 0; i < count; ++i) {
        CustomKey ck;
        ck.sc = items[i].sc;
        ck.state = items[i].state;
        ck.vowel = items[i].vowel;
        ck.text = items[i].textUtf8 ? FromUtf8(items[i].textUtf8) : std::u16string();
        ck.matra = items[i].matraUtf8 ? FromUtf8(items[i].matraUtf8) : std::u16string();
        keys.push_back(std::move(ck));
    }
    std::string formatted = FormatCustomKeys(keys, languageEnglishName ? languageEnglishName : "");
    return DupCStr(formatted);
}
