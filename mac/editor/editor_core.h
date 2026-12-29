// The parts of Sulekhanee Editor for macOS that need no macOS headers: language shortcuts,
// line counting, searching, line ends. Pure C++17, tested by mac/tests/editor_core_test.cpp
// on any computer. The converters, encodings and .docx writer are the ones of the Windows
// editor (src/editor).
#pragma once
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace sulekhani::maceditor {

// Option+1 .. Option+9, Option+0 choose languages; Option+Minus goes to the next page (D35).
constexpr int kPages = 2;
constexpr int kSlots = 10;     // slot 0 is Option+1 ... slot 8 Option+9, slot 9 Option+0
constexpr int kNoLanguage = -2;  // a shortcut without a language
constexpr int kEnglish = -1;     // 0.. are the languages in the order of tools/languages.py

struct Slots {
    int lang[kPages][kSlots];
};

// The first nine languages on page 1, the others on page 2, English on Option+0 of both.
inline Slots DefaultSlots(int languageCount) {
    Slots s;
    for (int p = 0; p < kPages; ++p)
        for (int k = 0; k < kSlots; ++k) {
            const int l = p * 9 + k;
            s.lang[p][k] = k == 9 ? kEnglish : (l < languageCount ? l : kNoLanguage);
        }
    return s;
}

// "KN,SA,...,EN" with "-" for no language, one page.
inline std::string SlotsToString(const int (&row)[kSlots], const std::vector<std::string>& ids) {
    std::string t;
    for (int k = 0; k < kSlots; ++k) {
        if (k) t += ',';
        t += row[k] == kNoLanguage ? "-" : row[k] < 0 ? "EN" : ids[static_cast<size_t>(row[k])];
    }
    return t;
}

// Text that is empty changes nothing; unknown names and missing entries are "no language".
inline void SlotsFromString(const std::string& t, const std::vector<std::string>& ids, int (&row)[kSlots]) {
    if (t.empty()) return;
    size_t pos = 0;
    for (int k = 0; k < kSlots; ++k) {
        row[k] = kNoLanguage;
        if (pos == std::string::npos) continue;
        const size_t comma = t.find(',', pos);
        const std::string item = t.substr(pos, comma == std::string::npos ? comma : comma - pos);
        if (item == "EN") row[k] = kEnglish;
        for (size_t i = 0; i < ids.size(); ++i)
            if (ids[i] == item) row[k] = static_cast<int>(i);
        pos = comma == std::string::npos ? comma : comma + 1;
    }
}

// The old font that goes with a language: 0 Nudi / Baraha, 1 Kruti Dev, 2 Bamini, 3 Bijoy; -1 none.
inline int OldFontOf(const std::string& id) {
    if (id == "KN") return 0;
    if (id == "HI" || id == "MR" || id == "SA" || id == "KOK") return 1;
    if (id == "TA") return 2;
    if (id == "BN" || id == "AS") return 3;
    return -1;
}

inline char16_t DigitZero(const std::string& id) {
    if (id == "KN") return 0x0CE6;
    if (id == "TE") return 0x0C66;
    if (id == "TA") return 0x0BE6;
    if (id == "ML") return 0x0D66;
    if (id == "PA") return 0x0A66;
    if (id == "GU") return 0x0AE6;
    if (id == "BN" || id == "AS") return 0x09E6;
    if (id == "OR") return 0x0B66;
    return 0x0966;  // Devanagari
}

// US English letters by scan code: the editor's own English, whatever keyboard macOS uses.
inline char16_t UsEnglishChar(unsigned sc, bool shift, bool caps) {
    static const char* const kPlain = "\0\0" "1234567890-=\0\0qwertyuiop[]\0\0asdfghjkl;'`\0\\zxcvbnm,./";
    static const char* const kShift = "\0\0" "!@#$%^&*()_+\0\0QWERTYUIOP{}\0\0ASDFGHJKL:\"~\0|ZXCVBNM<>?";
    if (sc == 0x39) return u' ';
    if (sc >= 0x36) return 0;
    const char c = kPlain[sc];
    const bool letter = c >= 'a' && c <= 'z';
    return static_cast<char16_t>((letter ? shift != caps : shift) ? kShift[sc] : c);
}

// Inside the editor every line ends with LF. True when most lines of the file ended with CR LF
// (a file from Windows), so that it is saved the same way.
inline std::u16string ToLf(std::u16string_view t, bool* wasCrLf) {
    std::u16string out;
    out.reserve(t.size());
    size_t crlf = 0, other = 0;
    for (size_t i = 0; i < t.size(); ++i) {
        if (t[i] == u'\r') {
            if (i + 1 < t.size() && t[i + 1] == u'\n') {
                ++i;
                ++crlf;
            } else {
                ++other;
            }
            out += u'\n';
        } else {
            if (t[i] == u'\n') ++other;
            out += t[i];
        }
    }
    if (wasCrLf) *wasCrLf = crlf > other;
    return out;
}

struct LineCol {
    long line, col;
};
inline LineCol LineColAt(std::u16string_view t, size_t pos) {
    LineCol r{1, 1};
    if (pos > t.size()) pos = t.size();
    for (size_t i = 0; i < pos; ++i) {
        if (t[i] == u'\n') {
            ++r.line;
            r.col = 1;
        } else {
            ++r.col;
        }
    }
    return r;
}

// Start of a line (1 = the first); false when there are fewer lines, *lines then says how many.
inline bool LineStart(std::u16string_view t, long line, size_t* pos, long* lines) {
    long l = 1;
    size_t i = 0;
    for (; i < t.size() && l < line; ++i)
        if (t[i] == u'\n') ++l;
    *pos = i;
    *lines = l;
    return line >= 1 && l == line;
}

struct Counts {
    long words = 0, chars = 0, nonSpace = 0, lines = 0;
};
inline Counts CountText(std::u16string_view t) {
    Counts c;
    c.lines = t.empty() ? 0 : 1;
    bool inWord = false;
    for (char16_t ch : t) {
        const bool space = ch == u' ' || ch == u'\t' || ch == u'\n' || ch == 0x00A0 || ch == 0x3000;
        if (ch == u'\n') ++c.lines;
        else ++c.chars;
        if (!space) ++c.nonSpace;
        if (!space && !inWord) ++c.words;
        inWord = !space;
    }
    return c;
}

// Part of a word: letters, digits, Indic signs, joiners (for "Match whole word").
inline bool IsWordChar(char16_t c) {
    if (c < 0x80) return (c >= u'0' && c <= u'9') || (c >= u'A' && c <= u'Z') || (c >= u'a' && c <= u'z') || c == u'_';
    if (c == 0x0964 || c == 0x0965 || c == 0x0970) return false;  // danda, double danda, abbreviation sign
    if (c == 0x200C || c == 0x200D) return true;
    return c >= 0xC0 && !(c >= 0x2000 && c <= 0x2BFF) && !(c >= 0x3000 && c <= 0x3020);
}
inline bool IsWholeWord(std::u16string_view t, size_t pos, size_t len) {
    return (pos == 0 || !IsWordChar(t[pos - 1])) && (pos + len >= t.size() || !IsWordChar(t[pos + len]));
}

}  // namespace sulekhani::maceditor
