// What the keyboard itself wrote just before the caret (the Mac side of D32 and D37).
//
// The vowel rule needs the text before the caret. It is read from the document, but two
// kinds of apps cannot be asked right after a key:
//  - Chrome, Edge, Electron apps and others update their text a moment later, so the
//    document can still show what stood there before the last key (D37: a vowel typed
//    right after Space came out as a matra);
//  - some apps give no text and no caret position at all.
// So the last few characters are remembered here. The memory is used instead of the
// document only shortly after our own key, and only while the caret is where that key
// left it (or still where it was before the key, in an app that is late).
//
// Pure C++17 without macOS headers, so it is tested on any computer.
#pragma once
#include <cstdint>
#include <string>

namespace sulekhani::mac {

class TypingMemory {
public:
    static constexpr double kLagSeconds = 0.5;

    void Clear() {
        recent_.clear();
        armed_ = false;
    }

    // The caret as the app reports it (-1: the app does not say). True: use *before (at
    // most two characters) and *caret from the memory. False: *caret is the app's, and the
    // text before it has to be read from the document.
    bool Context(int64_t docCaret, double now, std::u16string* before, int64_t* caret) const {
        *before = recent_.size() > 2 ? recent_.substr(recent_.size() - 2) : recent_;
        if (docCaret < 0) {
            *caret = -1;
            return true;
        }
        if (armed_ && now >= at_ && now - at_ < kLagSeconds && (docCaret == expected_ || docCaret == read_)) {
            *caret = expected_;
            return true;
        }
        *caret = docCaret;
        before->clear();
        return false;
    }

    // Our key wrote `text` at `caret` after removing `deleted` characters. `before` is the
    // text before the caret that the key was decided with.
    void Typed(int64_t docCaret, int64_t caret, const std::u16string& before, unsigned deleted,
               const std::u16string& text, double now) {
        if (recent_.size() < before.size() || recent_.compare(recent_.size() - before.size(), before.size(), before) != 0)
            recent_ = before;
        recent_.erase(recent_.size() - (deleted < recent_.size() ? deleted : recent_.size()));
        recent_ += text;
        if (recent_.size() > 8) recent_.erase(0, recent_.size() - 8);
        Arm(docCaret, caret < 0 ? -1 : caret - static_cast<int64_t>(deleted) + static_cast<int64_t>(text.size()), now);
    }

    // Space, Return or Tab goes to the app: a known word boundary (D37).
    void Boundary(int64_t docCaret, double now) {
        int64_t caret = docCaret;
        std::u16string unused;
        Context(docCaret, now, &unused, &caret);
        recent_ = u" ";
        Arm(docCaret, caret < 0 ? -1 : caret + 1, now);
    }

    // Backspace goes to the app. How much it removes is the app's decision, so the next key
    // reads the document; an app that shows no text gets one character less.
    void Backspace() {
        if (!recent_.empty()) recent_.pop_back();
        armed_ = false;
    }

private:
    void Arm(int64_t read, int64_t expected, double now) {
        read_ = read;
        expected_ = expected;
        at_ = now;
        armed_ = read >= 0;
    }

    std::u16string recent_;
    int64_t read_ = -1;      // the caret the app reported when the last key came
    int64_t expected_ = -1;  // where that key leaves it
    double at_ = 0;
    bool armed_ = false;
};

}  // namespace sulekhani::mac
