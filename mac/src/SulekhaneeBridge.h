#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *langId;       // e.g. "KN", "SA", "HI"
    const char *englishName;  // e.g. "Kannada"
    const char *nativeName;   // e.g. "ಕನ್ನಡ ಸುಲೇಖನೀ"
    const char *bcp47Tag;     // e.g. "kn-IN"
    const char *modeId;       // e.g. "org.computeraccess.inputmethod.Sulekhanee.KN"
} SulekhaneeLanguageInfo;

typedef struct {
    bool handled;
    uint32_t deleteBefore;
    uint16_t textUtf16[32];
    uint32_t textLen;
} SulekhaneeKeyResult;

typedef struct {
    uint8_t sc;
    uint8_t state;  // 0: plain, 1: Shift, 6: Option (AltGr), 7: Shift+Option
    bool vowel;
    char *textUtf8;   // owned by caller via SulekhaneeFreeCustomKeyList
    char *matraUtf8;  // owned by caller via SulekhaneeFreeCustomKeyList
} SulekhaneeCustomKeyItem;

typedef struct SulekhaneeEngineOpaque *SulekhaneeEngineRef;

size_t SulekhaneeLanguageCount(void);
const SulekhaneeLanguageInfo *SulekhaneeLanguageInfoAt(size_t index);
const SulekhaneeLanguageInfo *SulekhaneeLanguageForMode(const char *modeId);
const SulekhaneeLanguageInfo *SulekhaneeLanguageForId(const char *langId);

SulekhaneeEngineRef SulekhaneeEngineCreate(const char *langId);
void SulekhaneeEngineDestroy(SulekhaneeEngineRef engine);
void SulekhaneeEngineReset(SulekhaneeEngineRef engine);
void SulekhaneeEngineReloadCustomKeys(SulekhaneeEngineRef engine, const char *utf8Content);

bool SulekhaneeEngineWouldHandle(SulekhaneeEngineRef engine,
                                 uint16_t macKeyCode,
                                 bool shift,
                                 bool option,
                                 bool capsLock);

SulekhaneeKeyResult SulekhaneeEngineOnKey(SulekhaneeEngineRef engine,
                                          uint16_t macKeyCode,
                                          bool shift,
                                          bool option,
                                          bool capsLock,
                                          const uint16_t *beforeUtf16,
                                          size_t beforeLen);

// The memory of what was typed just before the caret (typing_memory.h). `docCaret` is the
// caret position the app reports, or -1 when it reports none; times are in seconds.
typedef struct SulekhaneeMemoryOpaque *SulekhaneeMemoryRef;

typedef struct {
    bool fromMemory;         // false: read the text before `caret` from the document
    int64_t caret;           // where the caret is, or -1 when nobody knows
    uint16_t beforeUtf16[2];
    uint32_t beforeLen;
} SulekhaneeContext;

SulekhaneeMemoryRef SulekhaneeMemoryCreate(void);
void SulekhaneeMemoryDestroy(SulekhaneeMemoryRef memory);
void SulekhaneeMemoryClear(SulekhaneeMemoryRef memory);
// Another text box gets the keys, or the app ends the input (a spreadsheet cell opens).
void SulekhaneeMemoryFocusChanged(SulekhaneeMemoryRef memory, bool sameApp, double now);
SulekhaneeContext SulekhaneeMemoryContext(SulekhaneeMemoryRef memory, int64_t docCaret, double now);
// For an app that reports the caret but gives no text before it.
SulekhaneeContext SulekhaneeMemoryUnreadable(SulekhaneeMemoryRef memory, int64_t docCaret);
void SulekhaneeMemoryTyped(SulekhaneeMemoryRef memory,
                           int64_t docCaret,
                           int64_t caret,
                           const uint16_t *beforeUtf16,
                           size_t beforeLen,
                           uint32_t deleted,
                           const uint16_t *textUtf16,
                           size_t textLen,
                           double now);
void SulekhaneeMemoryBoundary(SulekhaneeMemoryRef memory, int64_t docCaret, double now);
void SulekhaneeMemoryBackspace(SulekhaneeMemoryRef memory);

// Map a Mac CGKeyCode to Windows scan code (0 if unmapped).
uint8_t SulekhaneeMacKeyCodeToScanCode(uint16_t macKeyCode);

// Custom keys helpers
size_t SulekhaneeEditableKeyCount(void);
uint8_t SulekhaneeEditableKeyScanCode(size_t index);
const char *SulekhaneeEditableKeyName(size_t index);

// Returns newly allocated string (free with SulekhaneeFreeString)
char *SulekhaneeKeyDisplayName(uint8_t sc, uint8_t state);
void SulekhaneeFreeString(char *str);

// Parse custom keys file content; returns count of items in *outItems.
size_t SulekhaneeParseCustomKeys(const char *utf8Content,
                                 SulekhaneeCustomKeyItem **outItems,
                                 char **outErrors);
void SulekhaneeFreeCustomKeyItems(SulekhaneeCustomKeyItem *items, size_t count);

// Format custom keys to UTF-8 file text (free with SulekhaneeFreeString)
char *SulekhaneeFormatCustomKeys(const SulekhaneeCustomKeyItem *items,
                                 size_t count,
                                 const char *languageEnglishName);

#ifdef __cplusplus
}
#endif
