import Cocoa
import InputMethodKit
import Carbon

@objc(SulekhaneeInputController)
final class SulekhaneeInputController: IMKInputController {
    private var currentLangId: String = "KN"
    private var engines: [String: SulekhaneeEngineRef] = [:]
    private var recentUtf16: [UInt16] = []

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
                recentUtf16.removeAll()
            }
        }
        super.setValue(value, forTag: tag, client: sender)
    }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        let eng = activeEngine()
        SulekhaneeEngineReset(eng)
        reloadCustomKeys(for: currentLangId, into: eng)
        recentUtf16.removeAll()
    }

    override func deactivateServer(_ sender: Any!) {
        SulekhaneeEngineReset(activeEngine())
        recentUtf16.removeAll()
        super.deactivateServer(sender)
    }

    override func commitComposition(_ sender: Any!) {
        SulekhaneeEngineReset(activeEngine())
        recentUtf16.removeAll()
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
        recentUtf16.removeAll()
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
            recentUtf16.removeAll()
            return false
        }

        let shift = flags.contains(.shift)
        let option = flags.contains(.option)
        let capsLock = flags.contains(.capsLock)
        let keyCode = event.keyCode
        let engine = activeEngine()

        if !SulekhaneeEngineWouldHandle(engine, keyCode, shift, option, capsLock) {
            if keyCode == UInt16(kVK_Delete) {
                if !recentUtf16.isEmpty {
                    recentUtf16.removeLast()
                }
                SulekhaneeEngineReset(engine)
            } else {
                SulekhaneeEngineReset(engine)
                recentUtf16.removeAll()
            }
            return false
        }

        let client = sender as? IMKTextInput
        var beforeUtf16: [UInt16] = []
        var selRange = NSRange(location: NSNotFound, length: 0)

        if let client = client {
            selRange = client.selectedRange()
            if selRange.location != NSNotFound && selRange.location > 0 {
                let start = max(0, selRange.location - 2)
                let len = selRange.location - start
                if let attr = client.attributedSubstring(from: NSRange(location: start, length: len)) {
                    beforeUtf16 = Array(attr.string.utf16)
                }
            }
        }

        if beforeUtf16.isEmpty && !recentUtf16.isEmpty && selRange.location == NSNotFound {
            beforeUtf16 = Array(recentUtf16.suffix(2))
        }

        let result: SulekhaneeKeyResult = beforeUtf16.withUnsafeBufferPointer { buf in
            SulekhaneeEngineOnKey(
                engine,
                keyCode,
                shift,
                option,
                capsLock,
                buf.baseAddress,
                buf.count
            )
        }

        guard result.handled else {
            return false
        }

        let outCount = Int(result.textLen)
        var outArray = [UInt16]()
        outArray.reserveCapacity(outCount)
        withUnsafePointer(to: result.textUtf16) { tuplePtr in
            tuplePtr.withMemoryRebound(to: UInt16.self, capacity: 32) { ptr in
                for i in 0..<outCount {
                    outArray.append(ptr[i])
                }
            }
        }
        let outString = String(utf16CodeUnits: outArray, count: outCount)

        if let client = client {
            if result.deleteBefore > 0 {
                let delCount = Int(result.deleteBefore)
                if selRange.location != NSNotFound && selRange.location >= delCount {
                    let replaceRange = NSRange(location: selRange.location - delCount, length: delCount)
                    client.insertText(outString, replacementRange: replaceRange)
                } else {
                    client.insertText(outString, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                }
            } else if !outString.isEmpty {
                client.insertText(outString, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
        }

        let del = min(Int(result.deleteBefore), recentUtf16.count)
        if del > 0 {
            recentUtf16.removeLast(del)
        }
        recentUtf16.append(contentsOf: outArray)
        if recentUtf16.count > 8 {
            recentUtf16.removeFirst(recentUtf16.count - 8)
        }

        return true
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
