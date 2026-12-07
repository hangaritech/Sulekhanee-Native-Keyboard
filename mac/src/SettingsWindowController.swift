import Cocoa

private struct CustomKeyEntry {
    var sc: UInt8
    var state: UInt8
    var vowel: Bool
    var text: String
    var matra: String
}

final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = SettingsWindowController()

    private var currentLangId: String = "KN"
    private var entries: [CustomKeyEntry] = []
    private var onSaveCallback: (() -> Void)?

    private let langPopup = NSPopUpButton()
    private let tableView = NSTableView()
    private let keyPopup = NSPopUpButton()
    private let modPopup = NSPopUpButton()
    private let vowelCheck = NSButton(checkboxWithTitle: "Vowel (standalone / matra)", target: nil, action: nil)
    private let textField = NSTextField()
    private let matraField = NSTextField()
    private let statusLabel = NSTextField(labelWithString: "")

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Sulekhanee — My Keys"
        win.center()
        super.init(window: win)
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(languageId: String, onSave: @escaping () -> Void) {
        self.onSaveCallback = onSave
        self.currentLangId = languageId
        selectLanguageInPopup(languageId)
        loadEntries()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func setupUI() {
        guard let content = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 12
        root.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])

        // Language row
        let langRow = NSStackView()
        langRow.orientation = .horizontal
        langRow.spacing = 8
        let langLabel = NSTextField(labelWithString: "Language:")
        langPopup.target = self
        langPopup.action = #selector(languageChanged(_:))
        let count = SulekhaneeLanguageCount()
        for i in 0..<count {
            if let info = SulekhaneeLanguageInfoAt(i) {
                let title = "\(String(cString: info.pointee.englishName)) — \(String(cString: info.pointee.nativeName))"
                langPopup.addItem(withTitle: title)
                langPopup.lastItem?.representedObject = String(cString: info.pointee.langId)
            }
        }
        langRow.addArrangedSubview(langLabel)
        langRow.addArrangedSubview(langPopup)
        langRow.addArrangedSubview(NSView())
        root.addArrangedSubview(langRow)

        // Table
        let colKey = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("key"))
        colKey.title = "Key"
        colKey.width = 140
        let colText = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text"))
        colText.title = "Output / Standalone"
        colText.width = 180
        let colMatra = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("matra"))
        colMatra.title = "Matra (after consonant)"
        colMatra.width = 180
        tableView.addTableColumn(colKey)
        tableView.addTableColumn(colText)
        tableView.addTableColumn(colMatra)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.usesAlternatingRowBackgroundColors = true

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 190).isActive = true
        root.addArrangedSubview(scroll)

        // Editor row 1: Key + Modifier + Vowel
        let editRow1 = NSStackView()
        editRow1.orientation = .horizontal
        editRow1.spacing = 8

        let keyCount = SulekhaneeEditableKeyCount()
        for i in 0..<keyCount {
            let name = String(cString: SulekhaneeEditableKeyName(i))
            let sc = SulekhaneeEditableKeyScanCode(i)
            keyPopup.addItem(withTitle: name)
            keyPopup.lastItem?.tag = Int(sc)
        }

        modPopup.addItems(withTitles: ["Plain", "Shift", "Option", "Shift+Option"])
        let modTags: [UInt8] = [0, 1, 6, 7]
        for (idx, item) in modPopup.itemArray.enumerated() {
            item.tag = Int(modTags[idx])
        }

        vowelCheck.target = self
        vowelCheck.action = #selector(vowelToggled(_:))

        editRow1.addArrangedSubview(NSTextField(labelWithString: "Key:"))
        editRow1.addArrangedSubview(keyPopup)
        editRow1.addArrangedSubview(modPopup)
        editRow1.addArrangedSubview(vowelCheck)
        editRow1.addArrangedSubview(NSView())
        root.addArrangedSubview(editRow1)

        // Editor row 2: Output + Matra
        let editRow2 = NSStackView()
        editRow2.orientation = .horizontal
        editRow2.spacing = 8
        textField.placeholderString = "Output (or U+XXXX)"
        matraField.placeholderString = "Matra (or U+XXXX)"
        matraField.isEnabled = false
        editRow2.addArrangedSubview(NSTextField(labelWithString: "Output:"))
        editRow2.addArrangedSubview(textField)
        editRow2.addArrangedSubview(NSTextField(labelWithString: "Matra:"))
        editRow2.addArrangedSubview(matraField)
        root.addArrangedSubview(editRow2)

        // Buttons row
        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        btnRow.spacing = 8

        let addBtn = NSButton(title: "Add / Update", target: self, action: #selector(addOrUpdate(_:)))
        let remBtn = NSButton(title: "Remove Selected", target: self, action: #selector(removeSelected(_:)))
        let saveBtn = NSButton(title: "Save", target: self, action: #selector(saveClicked(_:)))
        saveBtn.keyEquivalent = "\r"

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 11)

        btnRow.addArrangedSubview(addBtn)
        btnRow.addArrangedSubview(remBtn)
        btnRow.addArrangedSubview(statusLabel)
        btnRow.addArrangedSubview(NSView())
        btnRow.addArrangedSubview(saveBtn)
        root.addArrangedSubview(btnRow)

        let creditsLabel = NSTextField(labelWithString: "Developer (Windows): Dr. Narayan Raikar  •  Converted to Mac by: Dr. Gopalakrishna Hangari")
        creditsLabel.textColor = .tertiaryLabelColor
        creditsLabel.font = .systemFont(ofSize: 10.5)
        root.addArrangedSubview(creditsLabel)
    }

    private func selectLanguageInPopup(_ langId: String) {
        for item in langPopup.itemArray {
            if let id = item.representedObject as? String, id == langId {
                langPopup.select(item)
                return
            }
        }
    }

    private func loadEntries() {
        entries.removeAll()
        let url = SulekhaneePaths.customKeysURL(for: currentLangId)
        if let content = try? String(contentsOf: url, encoding: .utf8) {
            var itemsPtr: UnsafeMutablePointer<SulekhaneeCustomKeyItem>?
            var errPtr: UnsafeMutablePointer<CChar>?
            let count = SulekhaneeParseCustomKeys(content, &itemsPtr, &errPtr)
            if let itemsPtr = itemsPtr {
                for i in 0..<count {
                    let it = itemsPtr[i]
                    entries.append(CustomKeyEntry(
                        sc: it.sc,
                        state: it.state,
                        vowel: it.vowel,
                        text: it.textUtf8 != nil ? String(cString: it.textUtf8) : "",
                        matra: it.matraUtf8 != nil ? String(cString: it.matraUtf8) : ""
                    ))
                }
                SulekhaneeFreeCustomKeyItems(itemsPtr, count)
            }
            if let errPtr = errPtr {
                SulekhaneeFreeString(errPtr)
            }
        }
        tableView.reloadData()
        statusLabel.stringValue = "\(entries.count) custom key(s)"
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        if let id = sender.selectedItem?.representedObject as? String {
            currentLangId = id
            loadEntries()
        }
    }

    @objc private func vowelToggled(_ sender: NSButton) {
        matraField.isEnabled = (sender.state == .on)
    }

    @objc private func addOrUpdate(_ sender: Any?) {
        guard let scTag = keyPopup.selectedItem?.tag,
              let stateTag = modPopup.selectedItem?.tag else { return }
        let sc = UInt8(scTag)
        let state = UInt8(stateTag)
        let isVowel = (vowelCheck.state == .on)
        let text = textField.stringValue
        let matra = isVowel ? matraField.stringValue : ""

        if let idx = entries.firstIndex(where: { $0.sc == sc && $0.state == state }) {
            entries[idx] = CustomKeyEntry(sc: sc, state: state, vowel: isVowel, text: text, matra: matra)
        } else {
            entries.append(CustomKeyEntry(sc: sc, state: state, vowel: isVowel, text: text, matra: matra))
        }
        tableView.reloadData()
        statusLabel.stringValue = "Unsaved changes"
    }

    @objc private func removeSelected(_ sender: Any?) {
        let row = tableView.selectedRow
        guard row >= 0 && row < entries.count else { return }
        entries.remove(at: row)
        tableView.reloadData()
        statusLabel.stringValue = "Unsaved changes"
    }

    @objc private func saveClicked(_ sender: Any?) {
        let dir = SulekhaneePaths.appSupportDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = SulekhaneePaths.customKeysURL(for: currentLangId)

        var cItems: [SulekhaneeCustomKeyItem] = []
        var cStrings: [UnsafeMutablePointer<CChar>] = []
        for e in entries {
            let tPtr = strdup(e.text)!
            let mPtr = strdup(e.matra)!
            cStrings.append(tPtr)
            cStrings.append(mPtr)
            cItems.append(SulekhaneeCustomKeyItem(
                sc: e.sc,
                state: e.state,
                vowel: e.vowel,
                textUtf8: tPtr,
                matraUtf8: mPtr
            ))
        }

        let engName = SulekhaneeLanguageForId(currentLangId).map { String(cString: $0.pointee.englishName) } ?? currentLangId
        let formattedPtr = cItems.withUnsafeBufferPointer { buf in
            SulekhaneeFormatCustomKeys(buf.baseAddress, buf.count, engName)
        }
        for ptr in cStrings {
            free(ptr)
        }

        if let formattedPtr = formattedPtr {
            let formatted = String(cString: formattedPtr)
            SulekhaneeFreeString(formattedPtr)
            do {
                try formatted.write(to: url, atomically: true, encoding: .utf8)
                statusLabel.stringValue = "Saved"
                onSaveCallback?()
            } catch {
                statusLabel.stringValue = "Save failed: \(error.localizedDescription)"
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        return entries.count
    }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        guard row >= 0 && row < entries.count else { return nil }
        let e = entries[row]
        switch tableColumn?.identifier.rawValue {
        case "key":
            if let ptr = SulekhaneeKeyDisplayName(e.sc, e.state) {
                let s = String(cString: ptr)
                SulekhaneeFreeString(ptr)
                return s
            }
            return ""
        case "text":
            return e.text.isEmpty ? "(nothing)" : e.text
        case "matra":
            return e.vowel ? e.matra : "—"
        default:
            return nil
        }
    }
}
