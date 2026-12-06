// KeyboardViewController.swift
// Burmese AI Keyboard — iPhone-style English + Burmese layouts, AI writing buttons that replace
// your text directly, live voice typing, a saved clipboard, and word suggestions.
//
// Top bar:  [✨] [📋] [🎤]  | suggestions / AI buttons / voice / status
//
// AI buttons work on SELECTED text. With nothing selected, they work on all the text before
// the cursor that the app shares with the keyboard. Selecting first gives the most exact result.

import UIKit

final class KeyboardViewController: UIInputViewController {

    // MARK: State

    private let defaults = UserDefaults(suiteName: Config.appGroup) ?? .standard
    private var language: Language = .english
    private var page: Page = .letters
    private var shift: ShiftState = .off
    private var shiftIsAuto = false          // turned on by auto-capitalization, not by the user
    private var lastShiftTap = Date.distantPast

    private let ai = AIClient()
    private let suggester = BurmeseSuggester()
    private let english = EnglishAssistant()
    // Suggestions are worked out on a background thread with their own spell checker,
    // so your next tap never waits for them (two-thumb typing stays instant).
    private let englishBG = EnglishAssistant()
    private let suggestQueue = DispatchQueue(label: "burmeseai.suggestions", qos: .userInitiated)
    private var barGeneration = 0
    private var suggestTask: Task<Void, Never>?
    private var aiMode = false
    private var aiBusy = false
    private var barSignature = ""

    /// Last AI change, so it can be undone.
    private var lastChange: (original: String, result: String)?
    /// Last auto-correction, so a backspace right after it restores what was typed.
    private var lastAutocorrect: (original: String, corrected: String, terminator: String)?

    /// Automatic grammar check of selected text.
    private var grammarTask: Task<Void, Never>?
    private var grammarFor = ""                 // the selection the current check is for
    private var grammarFix: String?             // corrected text, if different

    private enum VoiceState { case idle, opening, listening, finishing }
    private var voiceState: VoiceState = .idle
    private var lastVoiceSeq = 0

    // MARK: Views

    private let keyboardView = KeyboardView()
    private let clipboardPanel = ClipboardPanel()
    private let emojiPanel = EmojiPanel()
    private let topBar = UIView()
    private let sparkleButton = UIButton(type: .system)
    private let clipboardButton = UIButton(type: .system)
    private let micButton = UIButton(type: .system)
    private let autocorrectButton = UIButton(type: .system)   // English: turn auto-correction on/off right here
    private var autocorrectWidth: NSLayoutConstraint!
    private let barScroll = UIScrollView()
    private let barStack = UIStackView()

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        // Two keyboards share this code: "Burmese AI – English" and "Burmese AI – မြန်မာ".
        // Each one's Info.plist says which language it is; iPhone's 🌐 switches between them.
        language = Language(rawValue: Bundle.main.object(forInfoDictionaryKey: "BurmeseAILanguage") as? String ?? "") ?? .english
        buildUI()
        reloadKeys()
        english.load(from: self)
        englishBG.load(from: self)
        lastVoiceSeq = VoiceBridge.readResults().map(\.seq).max() ?? 0
        DarwinNotifier.shared.observe(VoiceSignal.result) { [weak self] in self?.voiceResultsArrived() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS holds back taps near the screen edges (checking for system swipes). Apple's keyboard
        // turns this off; doing the same makes Q, P, A, L, 123 and return respond instantly.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        var v: UIView? = view
        while let current = v {
            current.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
            v = current.superview
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // A voice session left over from before (app closed, phone locked…) must not block 🎤.
        if voiceState != .idle && !VoiceBridge.isAppReady {
            voiceState = .idle
            micButton.tintColor = nil
        }
        // Note: the clipboard is NOT read here — reading it makes iOS ask "Allow Paste?".
        // It is read only when you open 📋.
        updateAutoShift()
        if voiceState == .opening, VoiceBridge.isAppReady {
            voiceState = .idle
            setBar([status("✅ Voice ready — tap 🎤 and speak")])
            return
        }
        refreshBar()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        guard !aiBusy else { return }
        if CACurrentMediaTime() - lastKeyTime > 0.05 { updateAutoShift() }   // our own keys already did this
        scheduleBarRefresh()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        guard !aiBusy else { return }
        scheduleBarRefresh()
    }

    /// Suggestions are worked out only when typing pauses (~0.1 s), so keys never wait for them.
    private var barWork: DispatchWorkItem?
    private func scheduleBarRefresh() {
        barWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshBar() }
        barWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    // MARK: Layout

    private func buildUI() {
        let height = view.heightAnchor.constraint(equalToConstant: 270)   // close to iPhone's keyboard + bar
        height.priority = .init(999)
        height.isActive = true

        let symbol = UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        sparkleButton.setImage(UIImage(systemName: "sparkles", withConfiguration: symbol), for: .normal)
        sparkleButton.addAction(UIAction { [weak self] _ in self?.toggleAIMode() }, for: .touchUpInside)
        clipboardButton.setImage(UIImage(systemName: "doc.on.clipboard", withConfiguration: symbol), for: .normal)
        clipboardButton.addAction(UIAction { [weak self] _ in self?.showClipboard(true) }, for: .touchUpInside)
        micButton.setImage(UIImage(systemName: "mic", withConfiguration: symbol), for: .normal)
        micButton.addAction(UIAction { [weak self] _ in self?.tapMic() }, for: .touchUpInside)
        autocorrectButton.addAction(UIAction { [weak self] _ in self?.toggleAutocorrect() }, for: .touchUpInside)
        updateAutocorrectButton()

        barStack.axis = .horizontal
        barStack.spacing = 8
        barStack.alignment = .center
        barScroll.showsHorizontalScrollIndicator = false
        if #available(iOS 26.0, *) {
            // The new iOS design blurs content near scroll-view edges; in a 46-pt bar that blurs everything.
            barScroll.topEdgeEffect.isHidden = true
            barScroll.bottomEdgeEffect.isHidden = true
            barScroll.leftEdgeEffect.isHidden = true
            barScroll.rightEdgeEffect.isHidden = true
        }
        barScroll.addSubview(barStack)

        [sparkleButton, clipboardButton, micButton, autocorrectButton, barScroll].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            topBar.addSubview($0)
        }
        barStack.translatesAutoresizingMaskIntoConstraints = false

        [topBar, keyboardView, emojiPanel, clipboardPanel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        clipboardPanel.isHidden = true
        emojiPanel.isHidden = true
        emojiPanel.onEmoji = { [weak self] emoji in self?.textDocumentProxy.insertText(emoji) }
        emojiPanel.onDelete = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        emojiPanel.onClose = { [weak self] in self?.showEmoji(false) }
        clipboardPanel.onClose = { [weak self] in self?.showClipboard(false) }
        clipboardPanel.onPaste = { [weak self] text in
            self?.textDocumentProxy.insertText(text)
            self?.showClipboard(false)
        }
        keyboardView.onKey = { [weak self] kind in self?.handle(kind) }
        keyboardView.feedbackAllowed = hasFullAccess
        // Drag down over the keys (or swipe down on the top bar) → keyboard goes away
        keyboardView.onDragDown = { [weak self] fired in
            guard let self else { return }
            if case .char = fired { self.textDocumentProxy.deleteBackward() }   // undo the letter the drag started on
            if fired == .space { self.textDocumentProxy.deleteBackward() }
            self.dismissKeyboard()
        }
        SwipeDecoder.shared.loadIfNeeded()
        keyboardView.onSwipeBegan = { [weak self] fired in
            guard let self else { return }
            self.swipeCapital = false
            if case .char(let t) = fired {
                self.swipeCapital = t.first?.isUppercase == true
                self.textDocumentProxy.deleteBackward()        // the letter typed when the finger landed
            }
        }
        keyboardView.onSwipeWord = { [weak self] keys in self?.typeSwipedWord(keys) }
        keyboardView.onUndoSpace = { [weak self] in
            guard let self, (self.textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(" ") else { return }
            self.textDocumentProxy.deleteBackward()
        }
        keyboardView.onCursorMove = { [weak self] steps in
            self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: steps)
        }
        let swipeDown = UISwipeGestureRecognizer(target: self, action: #selector(swipedDown))
        swipeDown.direction = .down
        topBar.addGestureRecognizer(swipeDown)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 46),

            sparkleButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 6),
            sparkleButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            sparkleButton.widthAnchor.constraint(equalToConstant: 40),
            clipboardButton.leadingAnchor.constraint(equalTo: sparkleButton.trailingAnchor),
            clipboardButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            clipboardButton.widthAnchor.constraint(equalToConstant: 40),
            micButton.leadingAnchor.constraint(equalTo: clipboardButton.trailingAnchor),
            micButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            micButton.widthAnchor.constraint(equalToConstant: 40),

            autocorrectButton.leadingAnchor.constraint(equalTo: micButton.trailingAnchor),
            autocorrectButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            barScroll.leadingAnchor.constraint(equalTo: autocorrectButton.trailingAnchor, constant: 4),
            barScroll.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -6),
            barScroll.topAnchor.constraint(equalTo: topBar.topAnchor),
            barScroll.bottomAnchor.constraint(equalTo: topBar.bottomAnchor),

            barStack.leadingAnchor.constraint(equalTo: barScroll.contentLayoutGuide.leadingAnchor),
            barStack.trailingAnchor.constraint(equalTo: barScroll.contentLayoutGuide.trailingAnchor),
            barStack.topAnchor.constraint(equalTo: barScroll.contentLayoutGuide.topAnchor),
            barStack.bottomAnchor.constraint(equalTo: barScroll.contentLayoutGuide.bottomAnchor),
            barStack.heightAnchor.constraint(equalTo: barScroll.frameLayoutGuide.heightAnchor),

            keyboardView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emojiPanel.topAnchor.constraint(equalTo: keyboardView.topAnchor),
            emojiPanel.leadingAnchor.constraint(equalTo: keyboardView.leadingAnchor),
            emojiPanel.trailingAnchor.constraint(equalTo: keyboardView.trailingAnchor),
            emojiPanel.bottomAnchor.constraint(equalTo: keyboardView.bottomAnchor),

            clipboardPanel.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            clipboardPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            clipboardPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            clipboardPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
        ])
    }

    private var onLetters: Bool { page == .letters || page == .shifted }

    private func reloadKeys() {
        if onLetters { page = shift == .off ? .letters : .shifted }
        keyboardView.configure(
            rows: Layouts.rows(language: language, page: page),
            unitsPerRow: Layouts.unitsPerRow(language),
            shift: onLetters ? shift : .off
        )
        keyboardView.swipeEnabled = language == .english && onLetters && KeyboardSettings.swipeTyping
    }

    private func setShift(_ newValue: ShiftState, auto: Bool = false) {
        guard newValue != shift else { return }
        shift = newValue
        shiftIsAuto = auto && newValue == .on
        reloadKeys()
    }

    // MARK: Keys

    private func handle(_ kind: KeyKind) {
        let proxy = textDocumentProxy
        if kind != .delete { lastAutocorrect = nil }
        if case .char = kind {} else { pendingPrefix = [] }

        switch kind {
        case .char(let text):
            if language == .english, isWordEnd(text), autocorrectCurrentWord(terminator: text) {
                // corrected word + this punctuation were inserted together
            } else if language == .burmese {
                insertBurmese(text)
            } else {
                proxy.insertText(text)
            }
            if shift == .on { setShift(.off) }      // shift works for one letter, like iPhone

        case .shift:
            let now = Date()
            if shift == .locked {
                setShift(.off)
            } else if shift == .on, !shiftIsAuto, KeyboardSettings.capsLock, now.timeIntervalSince(lastShiftTap) < 0.35 {
                setShift(.locked)                     // double-tap shift = Caps Lock
            } else {
                setShift(shift == .off ? .on : .off)
            }
            lastShiftTap = now

        case .delete:
            if let fix = lastAutocorrect {
                // Backspace right after an auto-correction brings back what you typed.
                for _ in 0..<(fix.corrected.count + fix.terminator.count) { proxy.deleteBackward() }
                proxy.insertText(fix.original)
                english.learn(fix.original)
                lastAutocorrect = nil
            } else {
                proxy.deleteBackward()
            }

        case .space:
            let before = proxy.documentContextBeforeInput ?? ""
            if language == .english, KeyboardSettings.periodShortcut, before.hasSuffix(" "),
               let previous = before.dropLast().last, previous.isLetter || previous.isNumber {
                proxy.deleteBackward()                // double space = ". "
                proxy.insertText(". ")
            } else if language == .burmese, KeyboardSettings.periodShortcut, before.hasSuffix(" "),
                      let previous = before.dropLast().last, !previous.isWhitespace,
                      !["။", "၊", ".", ","].contains(previous) {
                proxy.deleteBackward()                // double space = "။ " (Burmese full stop)
                proxy.insertText("။ ")
            } else if language == .english, autocorrectCurrentWord(terminator: " ") {
                // corrected
            } else {
                proxy.insertText(" ")
            }
            if page == .numbers || page == .symbols { page = .letters; reloadKeys() }

        case .toNumbers:
            page = .numbers; reloadKeys()
        case .toSymbols:
            page = .symbols; reloadKeys()
        case .toLetters:
            page = .letters; reloadKeys()
        case .returnKey:
            proxy.insertText("\n")
        case .emoji:
            showEmoji(true)
        case .language:
            language = (language == .english) ? .burmese : .english
            defaults.set(language.rawValue, forKey: "keyboard.language")
            page = .letters
            shift = .off
            reloadKeys()
        }

        // A plain letter can't start a sentence → no need to ask the app for the text (saves time per key).
        if case .char(let text) = kind, text.first?.isLetter == true, language == .burmese || shift != .on {
            // nothing to recheck
        } else {
            updateAutoShift()
        }
        lastKeyTime = CACurrentMediaTime()
        scheduleBarRefresh()                         // suggestions update when typing pauses
    }

    private var lastKeyTime: CFTimeInterval = 0

    @objc private func swipedDown() { dismissKeyboard() }

    // MARK: Slide-to-type (English)

    private var swipeCapital = false
    private var lastSwipe: (typed: String, word: String, others: [String])?

    private func styled(_ word: String) -> String {
        if shift == .locked { return word.uppercased() }
        if swipeCapital || shift == .on || shouldCapitalize() { return word.prefix(1).uppercased() + word.dropFirst() }
        return word
    }

    private func typeSwipedWord(_ keys: [Character]) {
        let words = SwipeDecoder.shared.decode(keys: keys)
        guard let best = words.first else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let word = styled(best)
        // Like iPhone: a space goes between swiped words automatically.
        let needsSpace = before.last.map { !$0.isWhitespace && !"([{\"'".contains($0) } ?? false
        let typed = (needsSpace ? " " : "") + word
        textDocumentProxy.insertText(typed)
        lastSwipe = (typed, word, Array(words.dropFirst()))
        if shift == .on { setShift(.off) }
        lastKeyTime = CACurrentMediaTime()
        barSignature = ""
        refreshBar()
    }

    /// Other possible words for the last swipe — tap one to swap it in.
    private func showSwipeChoices(_ swipe: (typed: String, word: String, others: [String])) {
        let chips = swipe.others.prefix(3).map { other -> UIView in
            let replacement = self.styled(other)
            return chip(replacement) { [weak self] in
                guard let self else { return }
                self.deleteScalars(swipe.word.unicodeScalars.count)
                self.textDocumentProxy.insertText(replacement)
                SwipeDecoder.shared.boost(other)
                let space = swipe.typed.hasPrefix(" ") ? " " : ""
                self.lastSwipe = (space + replacement, replacement, [swipe.word.lowercased()] + swipe.others.filter { $0 != other })
                self.barSignature = ""
                self.refreshBar()
            }
        }
        setBar([status("“\(swipe.word)”")] + chips, signature: "swipe:" + swipe.typed + swipe.others.joined())
    }

    // MARK: Auto-correction switch (English) — the "abc" button in the top bar

    private func updateAutocorrectButton() {
        let on = KeyboardSettings.autoCorrection
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        autocorrectButton.setImage(UIImage(systemName: on ? "textformat.abc" : "textformat.abc.dottedunderline",
                                           withConfiguration: config), for: .normal)
        autocorrectButton.tintColor = on ? nil : .secondaryLabel
        autocorrectButton.alpha = on ? 1 : 0.45
        if autocorrectWidth == nil {
            autocorrectWidth = autocorrectButton.widthAnchor.constraint(equalToConstant: 40)
            autocorrectWidth.isActive = true
        }
        autocorrectWidth.constant = language == .english ? 40 : 0
        autocorrectButton.isHidden = language != .english
    }

    private func toggleAutocorrect() {
        KeyboardSettings.autoCorrection.toggle()
        updateAutocorrectButton()
        setBar([status(KeyboardSettings.autoCorrection
                       ? "✅ Auto-Correction on  (backspace right after a fix brings your word back)"
                       : "Auto-Correction off — words stay exactly as you type")])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.barSignature = ""; self?.refreshBar()
        }
    }

    private func isWordEnd(_ text: String) -> Bool {
        [".", ",", "!", "?", ";", ":"].contains(text)
    }

    /// If the word before the cursor is misspelled, replaces it and adds `terminator`. Returns true if it did.
    private func autocorrectCurrentWord(terminator: String) -> Bool {
        guard language == .english, KeyboardSettings.autoCorrection,
              textDocumentProxy.autocorrectionType != .no,
              textDocumentProxy.keyboardType != .emailAddress, textDocumentProxy.keyboardType != .URL else { return false }
        let word = EnglishAssistant.currentWord(in: textDocumentProxy.documentContextBeforeInput ?? "")
        guard let fix = english.autocorrection(for: word) else { return false }
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(fix + terminator)
        lastAutocorrect = (original: word, corrected: fix, terminator: terminator)
        return true
    }

    /// Capital letter at the start of a sentence, like iPhone.
    private func updateAutoShift() {
        guard language == .english, onLetters, shift != .locked else { return }
        let want = shouldCapitalize()
        if want, shift == .off {
            setShift(.on, auto: true)
        } else if !want, shift == .on, shiftIsAuto {
            setShift(.off)
        }
    }

    private func shouldCapitalize() -> Bool {
        guard KeyboardSettings.autoCapitalization else { return false }
        let type = textDocumentProxy.autocapitalizationType ?? .sentences
        if type == .none { return false }
        if type == .allCharacters { return true }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard let last = before.last else { return true }               // empty field
        if last == "\n" { return true }
        guard last == " " else { return false }
        if type == .words { return true }
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        guard let end = trimmed.last else { return true }
        return [".", "!", "?", "\n"].contains(end)
    }

    // MARK: Top bar

    private func toggleAIMode() {
        aiMode.toggle()
        sparkleButton.tintColor = aiMode ? .systemPurple : nil
        refreshBar()
    }

    private func refreshBar() {
        barGeneration += 1          // any newer bar wins over suggestions still being worked out
        if voiceState == .listening || voiceState == .finishing { return showVoiceBar() }
        if VoiceBridge.pendingCount > 0, !retrying, !aiMode { return showRetryBar(nil) }
        if let swipe = lastSwipe, !aiMode {
            if (textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(swipe.typed) { return showSwipeChoices(swipe) }
            lastSwipe = nil
        }
        if let selected = textDocumentProxy.selectedText, wordCount(selected) >= 2, hasFullAccess, Account.aiConsent {
            return showGrammarCheck(for: selected)
        }
        if aiMode {
            showAIButtons()
        } else if language == .burmese {
            showBurmeseSuggestions()
        } else {
            showEnglishSuggestions()
        }
    }

    /// Replaces the bar's contents. With a signature, nothing is rebuilt if it hasn't changed (keeps typing fast).
    private func setBar(_ views: [UIView], signature: String? = nil) {
        if let signature {
            guard signature != barSignature else { return }
            barSignature = signature
        } else {
            barSignature = UUID().uuidString
        }
        barStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach { barStack.addArrangedSubview($0) }
        barScroll.contentOffset = .zero
    }

    private func chip(_ title: String, symbol: String? = nil, tint: UIColor? = nil, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.title = title
        config.cornerStyle = .capsule
        config.baseForegroundColor = tint ?? .label
        if let symbol { config.image = UIImage(systemName: symbol); config.imagePadding = 4 }
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attrs = $0; attrs.font = .systemFont(ofSize: 15, weight: .medium); return attrs
        }
        let button = UIButton(configuration: config)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func status(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 14)
        label.textColor = .secondaryLabel
        return label
    }

    // MARK: English suggestions

    private func showEnglishSuggestions() {
        guard KeyboardSettings.predictive, textDocumentProxy.keyboardType != .numberPad else {
            return setBar([], signature: "en-off")
        }
        let word = EnglishAssistant.currentWord(in: textDocumentProxy.documentContextBeforeInput ?? "")
        let generation = barGeneration
        suggestQueue.async { [weak self] in
            guard let self else { return }
            let items = self.englishBG.suggestions(for: word)
            DispatchQueue.main.async {
                guard generation == self.barGeneration else { return }     // you kept typing: skip stale words
                self.setBar(items.enumerated().map { index, item in
                    self.chip(item) { [weak self] in self?.pickEnglishSuggestion(item, keepTyped: index == 0, word: word) }
                }, signature: "en:" + items.joined(separator: "|"))
            }
        }
    }

    private func pickEnglishSuggestion(_ item: String, keepTyped: Bool, word: String) {
        if keepTyped {
            english.learn(word)                 // "keep what I typed" → stop correcting it
            textDocumentProxy.insertText(" ")
        } else {
            for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(item + " ")
        }
        updateAutoShift()
        refreshBar()
    }

    // MARK: AI writing tools

    private func showAIButtons() {
        guard hasFullAccess else { return setBar([status("Settings › Keyboards › SarYay › Allow Full Access")]) }
        guard Account.aiConsent else { return setBar([status("Turn on AI in the SarYay app › Settings › AI features")], signature: "ai-noconsent") }
        var views: [UIView] = AITask.buttons.map { task in
            chip(task.title, symbol: task.symbol) { [weak self] in self?.runAI(task) }
        }
        if lastChange != nil {
            views.insert(chip("Undo", symbol: "arrow.uturn.backward", tint: .systemOrange) { [weak self] in self?.undoAI() }, at: 0)
        }
        setBar(views, signature: "ai:\(lastChange != nil)")
    }

    private func runAI(_ task: AITask) {
        let proxy = textDocumentProxy
        let selected = proxy.selectedText ?? ""
        let usesSelection = !selected.isEmpty
        let target = usesSelection ? selected : (proxy.documentContextBeforeInput ?? "")

        guard !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return setBar([status("Select text first, or type something")])
        }

        aiBusy = true
        setBar([status("✨ \(task.title)…")])

        Task { @MainActor in
            defer { aiBusy = false }
            do {
                let result = try await ai.run(task, text: target)
                if usesSelection {
                    proxy.insertText(result)            // replaces exactly the selection
                } else {
                    deleteBeforeCursor(target)
                    proxy.insertText(result)
                }
                lastChange = (original: target, result: result)
                barSignature = ""
                showAIButtons()
            } catch {
                setBar([status("⚠️ " + error.localizedDescription),
                        chip("Retry", symbol: "arrow.clockwise") { [weak self] in self?.runAI(task) }])
            }
        }
    }

    private func undoAI() {
        guard let change = lastChange else { return }
        deleteBeforeCursor(change.result)
        textDocumentProxy.insertText(change.original)
        lastChange = nil
        barSignature = ""
        showAIButtons()
    }

    /// Deletes exactly `text` from right before the cursor, and nothing else.
    /// Burmese letters are removed in pieces of different sizes, and apps only show the keyboard
    /// part of the text, so after every delete this checks what really disappeared.
    private func deleteBeforeCursor(_ text: String) {
        let proxy = textDocumentProxy
        var remaining = Array(text.unicodeScalars)
        var safety = remaining.count + 10
        while !remaining.isEmpty, safety > 0 {
            safety -= 1
            let before = Array((proxy.documentContextBeforeInput ?? "").unicodeScalars)
            proxy.deleteBackward()
            let after = Array((proxy.documentContextBeforeInput ?? "").unicodeScalars)

            // `after` should end with `before` minus the k removed code points. Find that k.
            var removed = 0
            if before.count > 0 {
                for k in 1...min(8, before.count) {
                    let kept = before.dropLast(k)
                    let tail = Array(kept.suffix(24))
                    if after.count >= tail.count, Array(after.suffix(tail.count)) == tail {
                        removed = k
                        break
                    }
                }
            }
            if removed == 0 {
                // The app didn't report the change: assume one whole letter went.
                removed = String(String.UnicodeScalarView(remaining)).last?.unicodeScalars.count ?? 1
            }
            remaining.removeLast(min(removed, remaining.count))
        }
    }

    // MARK: Automatic grammar check (when text is selected)
    //
    // Select text → the bar checks it right away and shows the corrected version.
    // Tap it to replace the selection. The other AI buttons are right next to it.

    private func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
            + (BurmeseSuggester.endsInMyanmar(text) || text.unicodeScalars.contains { (0x1000...0x109F).contains($0.value) } ? 1 : 0)
    }

    private func showGrammarCheck(for selected: String) {
        let others: [UIView] = AITask.buttons.map { task in
            chip(task.title, symbol: task.symbol) { [weak self] in self?.runAI(task) }
        }
        if selected == grammarFor, grammarTask == nil {
            // Already checked this selection.
            if let fix = grammarFix {
                let preview = fix.count > 40 ? String(fix.prefix(40)) + "…" : fix
                setBar([chip("✓ " + preview, tint: .systemGreen) { [weak self] in self?.applyGrammarFix() }] + others,
                       signature: "grammar-fix:" + fix)
            } else {
                setBar([status("✓ Grammar looks good")] + others, signature: "grammar-ok:" + selected)
            }
            return
        }
        guard selected != grammarFor else { return }      // check already running for this text

        grammarFor = selected
        grammarFix = nil
        grammarTask?.cancel()
        setBar([status("Checking grammar…")] + others, signature: "grammar-wait:" + selected)
        grammarTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)        // wait until the selection settles
            guard let self, !Task.isCancelled else { return }
            let fixed = try? await self.ai.run(.grammar, text: selected)
            guard !Task.isCancelled, self.grammarFor == selected else { return }
            self.grammarTask = nil
            if let fixed, fixed.trimmingCharacters(in: .whitespacesAndNewlines) != selected.trimmingCharacters(in: .whitespacesAndNewlines) {
                self.grammarFix = fixed
            }
            self.barSignature = ""
            self.refreshBar()
        }
    }

    private func applyGrammarFix() {
        guard let fix = grammarFix, textDocumentProxy.selectedText == grammarFor else { return }
        lastChange = (original: grammarFor, result: fix)
        textDocumentProxy.insertText(fix)          // replaces exactly the selection
        grammarFor = ""
        grammarFix = nil
        barSignature = ""
        refreshBar()
    }

    // MARK: Burmese suggestions

    private func showBurmeseSuggestions() {
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        let local = suggester.suggestions(before: context)
        suggestTask?.cancel()
        guard hasFullAccess else {
            // Without Full Access only the small built-in word list works (and no AI, no voice).
            var views: [UIView] = local.map { item in
                chip(item.display) { [weak self] in
                    self?.textDocumentProxy.insertText(item.insert)
                    self?.suggester.recordUse(of: item.display)
                    self?.refreshBar()
                }
            }
            views.append(status("⚠️ Turn on Allow Full Access for smart words"))
            return setBar(views, signature: "my-noaccess:" + local.map(\.display).joined(separator: "|"))
        }
        showSuggestions(local)
        guard Account.aiConsent, BurmeseSuggester.endsInMyanmar(context) else { return }   // Gemini words only with consent

        suggestTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)   // wait until typing pauses
            guard let self, !Task.isCancelled else { return }
            guard let remote = try? await self.ai.suggest(context: String(context.suffix(120))),
                  !Task.isCancelled,
                  (self.textDocumentProxy.documentContextBeforeInput ?? "") == context,
                  !self.aiMode, self.voiceState == .idle else { return }
            let extra = remote
                .filter { r in !local.contains { $0.insert == r } }
                .map { Suggestion(display: $0, insert: $0) }
            self.showSuggestions(Array((local + extra).prefix(5)))
        }
    }

    private func showSuggestions(_ items: [Suggestion]) {
        guard !aiMode else { return }
        setBar(items.map { item in
            chip(item.display) { [weak self] in
                self?.textDocumentProxy.insertText(item.insert)
                self?.suggester.recordUse(of: item.display)
                self?.refreshBar()
            }
        }, signature: "my:" + items.map(\.display).joined(separator: "|"))
    }

    // MARK: Voice (🎤) — live typing
    //
    // The keyboard can't use the mic, so the Burmese AI Keyboard app listens for it.
    // The first tap opens the app once; after that 🎤 works right here.
    // Tap 🎤 and speak: each phrase is typed when you pause. Tap 🎤 again (or stay quiet) to finish.
    // Language follows the keyboard: English layout → English, Burmese layout → Burmese.

    static let turnOnVoiceHint = "Open the SarYay app › Voice › Turn voice on, then come back and tap 🎤"

    private func tapMic() {
        guard hasFullAccess else { return setBar([status("Allow Full Access to use voice")]) }

        switch voiceState {
        case .listening:
            voiceState = .finishing
            DarwinNotifier.shared.post(VoiceSignal.stop)
            showVoiceBar()
            // Never get stuck on "Writing…": if no answer comes, go back to normal.
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, self.voiceState == .finishing else { return }
                self.voiceState = .idle
                self.micButton.tintColor = nil
                self.setBar([self.status("⚠️ No answer from voice — tap 🎤 to try again")])
            }
        case .finishing, .idle, .opening:
            if language == .burmese, !Account.aiConsent {
                return setBar([status("Burmese voice uses Google Gemini — turn on AI in the SarYay app › Settings")])
            }
            VoiceBridge.setLanguage(language == .burmese ? "my" : "en")
            if VoiceBridge.isAppReady {
                voiceState = .listening
                DarwinNotifier.shared.post(VoiceSignal.start)
                showVoiceBar()
                // Watchdog: if the app stopped (closed, phone call, iOS ended it), reopen it instead of hanging.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, self.voiceState == .listening, !VoiceBridge.isAppReady else { return }
                    self.voiceState = .opening
                    self.micButton.tintColor = nil
                    if KeyboardSettings.quickVoiceStart {
                        self.setBar([self.status("Voice was off — opening the app… then tap ◀ to come back")])
                        self.openContainingApp(VoiceBridge.openAppURL)
                    } else {
                        self.voiceState = .idle
                        self.setBar([self.status(Self.turnOnVoiceHint)])
                    }
                }
            } else if !KeyboardSettings.quickVoiceStart {
                // App Store version: keyboards may not open other apps (guideline 4.4.1) — explain instead.
                setBar([status(Self.turnOnVoiceHint)])
            } else {
                voiceState = .opening
                setBar([status("Opening the app… then tap ◀ to come back")])
                openContainingApp(VoiceBridge.openAppURL)
                // If iOS didn't open the app, say how to do it by hand.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    guard let self, self.voiceState == .opening, !VoiceBridge.isAppReady else { return }
                    self.setBar([self.status(Self.turnOnVoiceHint)])
                }
            }
        }
    }

    private func showVoiceBar() {
        micButton.tintColor = voiceState == .listening ? .systemRed : nil
        switch voiceState {
        case .listening:
            let who = language == .burmese ? "မြန်မာ" : "English"
            setBar([status(language == .burmese ? "🔴 \(who) — speak, it types when you pause" : "🔴 \(who) — speak, then tap Done"),
                    chip("Done", symbol: "checkmark", tint: .systemRed) { [weak self] in self?.tapMic() }],
                   signature: "voice-listening-\(who)")
        case .finishing:
            setBar([status("✨ Writing what you said…")], signature: "voice-finishing")
        default:
            break
        }
    }

    private func voiceResultsArrived() {
        let fresh = VoiceBridge.readResults().filter { $0.seq > lastVoiceSeq }.sorted { $0.seq < $1.seq }
        guard !fresh.isEmpty else { return }
        for result in fresh {
            lastVoiceSeq = result.seq
            if let id = result.phrase {
                if result.partial == true {
                    if id > lastDonePhrase { showLive(phrase: id, text: result.text ?? "") }
                } else if id > lastDonePhrase {
                    showLive(phrase: id, text: result.text ?? "")      // final words for this phrase
                    lastDonePhrase = id
                    livePhrase = nil; liveText = ""
                }
            } else if let text = result.text {
                typeVoice(text)
            }
            if result.final {
                voiceState = .idle
                micButton.tintColor = nil
            }
        }
        if VoiceBridge.pendingCount > 0, voiceState == .idle {
            showRetryBar(fresh.last(where: { $0.error != nil })?.error)
        } else if let error = fresh.last(where: { $0.error != nil })?.error, voiceState == .idle {
            setBar([status("⚠️ " + error)])
        } else {
            barSignature = ""
            refreshBar()
        }
    }

    /// Emoji keyboard replaces the letter keys completely (no keys showing through).
    private func showEmoji(_ on: Bool) {
        if on { emojiPanel.reload() }
        emojiPanel.isHidden = !on
        keyboardView.isHidden = on
    }

    // MARK: Burmese typing in iPhone (visual) order

    /// ေ / ြ typed before their consonant, waiting for it (Apple keyboard style).
    private var pendingPrefix: [Unicode.Scalar] = []

    private static func isConsonant(_ v: Unicode.Scalar) -> Bool {
        (0x1000...0x102A).contains(v.value) || v.value == 0x103F || v.value == 0x104E
    }
    /// Unicode storage order inside a syllable: medials, ေ, upper vowels, lower vowels, ါ/ာ, ံ, ့, ်, း
    private static let markRank: [UInt32: Int] = [
        0x103B: 1, 0x103C: 2, 0x103D: 3, 0x103E: 4, 0x1031: 5,
        0x102D: 6, 0x102E: 6, 0x1032: 6, 0x102F: 7, 0x1030: 7,
        0x102B: 8, 0x102C: 8, 0x1036: 9, 0x1037: 10, 0x103A: 11, 0x1038: 12,
    ]

    /// Lets you type ေ (and ြ) before the letter like the iPhone Burmese keyboard,
    /// but stores correct Unicode (consonant first) so it shows and searches right.
    private func insertBurmese(_ text: String) {
        let proxy = textDocumentProxy
        let typed = Array(text.unicodeScalars)
        guard typed.count == 1, let v = typed.first else {
            pendingPrefix = []; proxy.insertText(text); return
        }
        // Fast path: a plain letter with nothing waiting needs no reordering → type it at once.
        if pendingPrefix.isEmpty, Self.markRank[v.value] == nil, v.value != 0x1031 {
            proxy.insertText(text); return
        }
        let before = Array((proxy.documentContextBeforeInput ?? "").unicodeScalars)

        // 1) Consonant after a waiting ေ / ြ  →  consonant + ြ + ေ
        if Self.isConsonant(v), !pendingPrefix.isEmpty, before.suffix(pendingPrefix.count).elementsEqual(pendingPrefix) {
            let marks = pendingPrefix.sorted { (Self.markRank[$0.value] ?? 0) < (Self.markRank[$1.value] ?? 0) }
            deleteScalars(pendingPrefix.count)
            var out = String.UnicodeScalarView(); out.append(v); out.append(contentsOf: marks)
            proxy.insertText(String(out))
            pendingPrefix = []
            return
        }

        // 2) ေ always waits for the next consonant. ြ joins the letter before it when that letter
        //    has nothing yet or only ေ / medials (ေ ပ ြ ာ → ပြော); otherwise it waits for the next letter.
        var syllableMarks: [Unicode.Scalar] = []
        for c in before.reversed() {
            if Self.markRank[c.value] != nil { syllableMarks.insert(c, at: 0) } else { break }
        }
        let hasLetterBefore = before.count > syllableMarks.count
            && Self.isConsonant(before[before.count - syllableMarks.count - 1])
        let canJoinBefore = hasLetterBefore && syllableMarks.allSatisfy { (Self.markRank[$0.value] ?? 99) <= 5 }
        if v.value == 0x1031 || (v.value == 0x103C && (!pendingPrefix.isEmpty || !canJoinBefore)) {
            if !before.suffix(pendingPrefix.count).elementsEqual(pendingPrefix) { pendingPrefix = [] }
            proxy.insertText(text)
            pendingPrefix.append(v)
            return
        }
        pendingPrefix = []

        // 3) A mark typed after ေ (e.g. ျ in ကျေ) goes back into the right place
        if let rank = Self.markRank[v.value] {
            var tail: [Unicode.Scalar] = []
            for c in before.reversed() {
                if Self.markRank[c.value] != nil { tail.insert(c, at: 0) } else { break }
            }
            let consonantBefore = before.count > tail.count && Self.isConsonant(before[before.count - tail.count - 1])
            if consonantBefore, let lastRank = tail.last.flatMap({ Self.markRank[$0.value] }), rank < lastRank {
                let sorted = (tail + [v]).enumerated().sorted {
                    let a = Self.markRank[$0.element.value]!, b = Self.markRank[$1.element.value]!
                    return a != b ? a < b : $0.offset < $1.offset
                }.map(\.element)
                deleteScalars(tail.count)
                proxy.insertText(String(String.UnicodeScalarView(sorted)))
                return
            }
        }
        proxy.insertText(text)
    }

    /// Deletes exactly `n` Unicode scalars before the cursor (deleteBackward may remove more or less).
    private func deleteScalars(_ n: Int) {
        let proxy = textDocumentProxy
        let original = Array((proxy.documentContextBeforeInput ?? "").unicodeScalars)
        guard n > 0, original.count >= n else { return }
        let keep = Array(original.prefix(original.count - n))
        var remaining = original.count
        for _ in 0..<n {
            if remaining <= keep.count { break }
            proxy.deleteBackward()
            let now = (proxy.documentContextBeforeInput ?? "").unicodeScalars.count
            // some apps update the context late: then count one scalar per delete
            remaining = now < remaining ? now : remaining - 1
        }
        // put back anything deleteBackward removed beyond what we wanted
        let now = Array((proxy.documentContextBeforeInput ?? "").unicodeScalars)
        if now.count < keep.count, now.elementsEqual(keep.prefix(now.count)) {
            proxy.insertText(String(String.UnicodeScalarView(keep[now.count...])))
        }
    }

    // MARK: Voice retry — recordings saved when the internet failed

    private var retrying = false

    private func showRetryBar(_ message: String?) {
        let count = VoiceBridge.pendingCount
        setBar([
            chip("Retry", symbol: "arrow.clockwise", tint: .systemBlue) { [weak self] in self?.retryVoice() },
            status(message.map { "⚠️ " + $0 } ?? "🎤 \(count) saved recording\(count == 1 ? "" : "s") — not typed yet"),
            chip("Delete", symbol: "trash", tint: .systemRed) { [weak self] in
                VoiceBridge.removeAllPending()
                self?.barSignature = ""; self?.refreshBar()
            },
        ], signature: "retry-\(count)-\(message ?? "")")
    }

    /// Sends the saved recordings again (oldest first) and types each one.
    private func retryVoice() {
        guard hasFullAccess, !retrying else { return }
        retrying = true
        setBar([status("✨ Retrying…")], signature: "retrying")
        Task { @MainActor [weak self] in
            guard let self else { return }
            for item in VoiceBridge.pendingRecordings() {
                guard let wav = try? Data(contentsOf: item.url) else { VoiceBridge.removePending(item.url); continue }
                do {
                    let text = try await VoiceBridge.transcribe(wav: wav, language: item.language)
                    if !text.isEmpty { self.typeVoice(text) }
                    VoiceBridge.removePending(item.url)
                } catch {
                    self.retrying = false
                    let code = (error as NSError).code
                    self.showRetryBar(code == 402 || code == 403 ? error.localizedDescription : "Still no internet — try again in a moment")
                    return
                }
            }
            self.retrying = false
            self.barSignature = ""
            self.refreshBar()
        }
    }

    // Live voice text: the current phrase is typed while you speak and corrected as more is heard.
    private var livePhrase: Int?
    private var liveText = ""
    private var lastDonePhrase = 0

    private func showLive(phrase id: Int, text: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if livePhrase != id || (!liveText.isEmpty && !before.hasSuffix(liveText)) {
            livePhrase = id; liveText = ""                  // new phrase, or you moved the cursor
        }
        var wanted = text
        if !text.isEmpty {
            let needsSpace: Bool
            if liveText.isEmpty {
                needsSpace = before.last.map { !$0.isWhitespace } ?? false && !(text.first?.isPunctuation ?? false)
            } else {
                needsSpace = liveText.hasPrefix(" ")
            }
            if needsSpace { wanted = " " + text }
        }
        // change only the part that differs (less flicker)
        let old = Array(liveText.unicodeScalars), new = Array(wanted.unicodeScalars)
        var same = 0
        while same < old.count, same < new.count, old[same] == new[same] { same += 1 }
        deleteScalars(old.count - same)
        if same < new.count { textDocumentProxy.insertText(String(String.UnicodeScalarView(new[same...]))) }
        liveText = wanted
    }

    /// Types one spoken phrase, with a space between phrases.
    private func typeVoice(_ text: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if let last = before.last, !last.isWhitespace,
           let first = text.first, !first.isPunctuation {
            textDocumentProxy.insertText(" ")
        }
        textDocumentProxy.insertText(text)
    }

    /// Opens the app. Apple has no official API for this in keyboards, so this finds the
    /// UIApplication in the responder chain and calls its open-URL method dynamically
    /// (the same workaround other voice keyboards use; compiles with extension-safe API only).
    private func openContainingApp(_ url: URL) {
        typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            // Only UIApplication: UIWindowScene has a method with the same name but different options,
            // and calling that one crashes the keyboard.
            if current is UIApplication, current.responds(to: selector), let method = current.method(for: selector) {
                let open = unsafeBitCast(method, to: OpenURL.self)
                open(current, selector, url as NSURL, NSDictionary(), nil)
                return
            }
            responder = current.next
        }
        setBar([status(Self.turnOnVoiceHint)])
    }

    // MARK: Clipboard

    private func showClipboard(_ show: Bool) {
        if show {
            guard hasFullAccess else { return setBar([status("Allow Full Access to use the clipboard")]) }
            ClipboardStore.shared.captureSystemPasteboard()   // iOS may ask "Allow Paste?" here — that's expected
            clipboardPanel.reload()
        }
        clipboardPanel.isHidden = !show
    }
}
