import Cocoa
import InputMethodKit
import Carbon

@objc(SulekhaneeInputController)
final class SulekhaneeInputController: IMKInputController {
    private var currentLangId: String = "KN"
    private var engines: [String: SulekhaneeEngineRef] = [:]
    // What was typed just before the caret, for apps that show it late or not at all (D37).
    // One for all controllers: a spreadsheet cell opens a new text box, and so a new
    // controller, for the first letter typed on it.
    private static let sharedMemory: SulekhaneeMemoryRef = SulekhaneeMemoryCreate()
    private static var typedApp: String?   // the app and the language of the last key
    private static var typedLang: String?
    private var memory: SulekhaneeMemoryRef { return SulekhaneeInputController.sharedMemory }

    // `client`: the text box that gets the keys now, or nil when one only ends its input.
    private func focusChanged(to client: IMKTextInput?) {
        let sameApp = client == nil || client?.bundleIdentifier() == SulekhaneeInputController.typedApp
        SulekhaneeMemoryFocusChanged(memory, sameApp, ProcessInfo.processInfo.systemUptime)
    }

    deinit {
        for (_, ref) in engines {
            SulekhaneeEngineDestroy(ref)
        }
    }

    private func activeEngine() -> SulekhaneeEngineRef {
        if let existing = engines[currentLangId] {
            return existing
        }
        let created = SulekhaneeEngineCreate(currentLangId)!
        reloadCustomKeys(for: currentLangId, into: created)
        engines[currentLangId] = created
        return created
    }

    private func reloadCustomKeys(for langId: String, into engine: SulekhaneeEngineRef) {
        let url = SulekhaneePaths.customKeysURL(for: langId)
        if let content = try? String(contentsOf: url, encoding: .utf8) {
            SulekhaneeEngineReloadCustomKeys(engine, content)
        } else {
            SulekhaneeEngineReloadCustomKeys(engine, "")
        }
    }

    func reloadAllCustomKeys() {
        for (langId, ref) in engines {
            reloadCustomKeys(for: langId, into: ref)
        }
    }

    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag, let modeId = value as? String {
            if let info = SulekhaneeLanguageForMode(modeId) {
                let newId = String(cString: info.pointee.langId)
                if newId != currentLangId {
                    currentLangId = newId
                }
                let eng = activeEngine()
                SulekhaneeEngineReset(eng)
                reloadCustomKeys(for: currentLangId, into: eng)
                // macOS also tells a new text box the language it already has
                if currentLangId != SulekhaneeInputController.typedLang {
                    SulekhaneeMemoryClear(memory)
                }
            }
        }
        super.setValue(value, forTag: tag, client: sender)
    }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        let eng = activeEngine()
        SulekhaneeEngineReset(eng)
        reloadCustomKeys(for: currentLangId, into: eng)
        focusChanged(to: sender as? IMKTextInput)
    }

    override func deactivateServer(_ sender: Any!) {
        SulekhaneeEngineReset(activeEngine())
        focusChanged(to: nil)
        super.deactivateServer(sender)
    }

    override func commitComposition(_ sender: Any!) {
        SulekhaneeEngineReset(activeEngine())
        focusChanged(to: nil)
        super.commitComposition(sender)
    }

    override func mouseDown(
        onCharacterIndex index: Int,
        coordinate point: NSPoint,
        withModifier flags: Int,
        continueTracking keepTracking: UnsafeMutablePointer<ObjCBool>!,
        client sender: Any!
    ) -> Bool {
        SulekhaneeEngineReset(activeEngine())
        SulekhaneeMemoryClear(memory)
        return super.mouseDown(
            onCharacterIndex: index,
            coordinate: point,
            withModifier: flags,
            continueTracking: keepTracking,
            client: sender
        )
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event = event, event.type == .keyDown else {
            return false
        }

        let flags = event.modifierFlags
        // Never intercept Command or Control shortcuts.
        if flags.contains(.command) || flags.contains(.control) {
            SulekhaneeEngineReset(activeEngine())
            SulekhaneeMemoryClear(memory)
            return false
        }

        let shift = flags.contains(.shift)
        let option = flags.contains(.option)
        let capsLock = flags.contains(.capsLock)
        let keyCode = event.keyCode
        let engine = activeEngine()

        let client = sender as? IMKTextInput
        let now = event.timestamp

        if !SulekhaneeEngineWouldHandle(engine, keyCode, shift, option, capsLock) {
            SulekhaneeEngineReset(engine)
            let selection = client?.selectedRange() ?? NSRange(location: NSNotFound, length: 0)
            switch Int(keyCode) {
            case kVK_Delete where !option && (selection.location == NSNotFound || selection.length == 0):
                SulekhaneeMemoryBackspace(memory)
            case kVK_Space, kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
                // A known word boundary: a vowel key right after it writes the standalone
                // vowel, also in apps that still show the text from before this key (D37).
                SulekhaneeMemoryBoundary(memory, docCaret(selection), now)
            default:
                SulekhaneeMemoryClear(memory)
            }
            return false
        }

        let selection = client?.selectedRange() ?? NSRange(location: NSNotFound, length: 0)
        let context = SulekhaneeMemoryContext(memory, docCaret(selection), now)
        var beforeUtf16: [UInt16] = []
        if context.fromMemory {
            beforeUtf16 = Array([context.beforeUtf16.0, context.beforeUtf16.1].prefix(Int(context.beforeLen)))
        } else if let client = client, context.caret > 0 {
            let start = max(0, Int(context.caret) - 2)
            let range = NSRange(location: start, length: Int(context.caret) - start)
            if let attr = client.attributedSubstring(from: range) {
                beforeUtf16 = Array(attr.string.utf16)
            }
            if beforeUtf16.isEmpty {  // a caret position without text: what we typed there
                let typed = SulekhaneeMemoryUnreadable(memory, context.caret)
                beforeUtf16 = Array([typed.beforeUtf16.0, typed.beforeUtf16.1].prefix(Int(typed.beforeLen)))
            }
        }

        var result = SulekhaneeEngineOnKey(
            engine, keyCode, shift, option, capsLock, beforeUtf16, beforeUtf16.count
        )
        if result.handled && result.deleteBefore > 0 && context.caret < Int64(result.deleteBefore) {
            // This app does not say where the caret is, so nothing before it can be
            // replaced (danda to double danda, D32): decide without that text.
            beforeUtf16 = []
            result = SulekhaneeEngineOnKey(engine, keyCode, shift, option, capsLock, nil, 0)
        }

        guard result.handled else {
            return false
        }

        let outArray: [UInt16] = withUnsafeBytes(of: result.textUtf16) { raw in
            Array(raw.bindMemory(to: UInt16.self).prefix(Int(result.textLen)))
        }
        let outString = String(utf16CodeUnits: outArray, count: outArray.count)

        // Remembered first: the text may open a new text box (a spreadsheet cell) at once.
        SulekhaneeMemoryTyped(
            memory, docCaret(selection), context.caret,
            beforeUtf16, beforeUtf16.count,
            result.deleteBefore,
            outArray, outArray.count,
            now
        )
        SulekhaneeInputController.typedApp = client?.bundleIdentifier()
        SulekhaneeInputController.typedLang = currentLangId

        if let client = client {
            if result.deleteBefore > 0 {
                let deleted = Int(result.deleteBefore)
                client.insertText(
                    outString,
                    replacementRange: NSRange(location: Int(context.caret) - deleted, length: deleted)
                )
            } else if !outString.isEmpty {
                client.insertText(outString, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
        }
        return true
    }

    // The caret position the app reports, or -1 when it reports none.
    private func docCaret(_ selection: NSRange) -> Int64 {
        return selection.location == NSNotFound ? -1 : Int64(selection.location)
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu(title: "Sulekhanee")
        if let info = SulekhaneeLanguageForId(currentLangId) {
            let name = "\(String(cString: info.pointee.nativeName)) (\(String(cString: info.pointee.englishName)))"
            let header = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(title: "My Keys (Edit Layout)…", action: #selector(openMyKeys(_:)), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let chartsItem = NSMenuItem(title: "Keyboard Charts…", action: #selector(openKeyboardCharts(_:)), keyEquivalent: "")
        chartsItem.target = self
        menu.addItem(chartsItem)

        let manualItem = NSMenuItem(title: "User Manual…", action: #selector(openUserManual(_:)), keyEquivalent: "")
        manualItem.target = self
        menu.addItem(manualItem)

        return menu
    }

    @objc private func openMyKeys(_ sender: Any?) {
        SettingsWindowController.shared.show(languageId: currentLangId) { [weak self] in
            self?.reloadAllCustomKeys()
        }
    }

    @objc private func openKeyboardCharts(_ sender: Any?) {
        if let url = Bundle.main.url(forResource: "KEYBOARDS", withExtension: "html", subdirectory: "docs") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openUserManual(_ sender: Any?) {
        if let url = Bundle.main.url(forResource: "USER_MANUAL", withExtension: "html", subdirectory: "docs") {
            NSWorkspace.shared.open(url)
        }
    }
}
