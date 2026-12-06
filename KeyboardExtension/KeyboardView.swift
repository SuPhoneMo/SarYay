// KeyboardView.swift
// Draws the key grid and reports taps. Layout is done by hand so rows line up like the iPhone keyboard.
//
// Speed notes:
//  • Letters fire on touch-down (no wait for the finger to lift).
//  • Switching shift/pages reuses the same buttons and only changes their labels.
//  • Key shadows use a precomputed path, so iOS doesn't recalculate them on every frame.

import UIKit
import AudioToolbox

enum KeyColors {
    static let letter = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
    static let function = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1) }
    static let pressed = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.55, alpha: 1) : UIColor(red: 0.80, green: 0.82, blue: 0.85, alpha: 1) }
    static let text = UIColor.label
    static let shadow = UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(white: 0.55, alpha: 1) }
}

enum ShiftState { case off, on, locked }

final class KeyButton: UIButton {
    var key: Key

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)
        layer.cornerRadius = 8
        layer.shadowColor = KeyColors.shadow.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowOpacity = 0.35
        layer.shadowRadius = 0
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.5
        setTitleColor(KeyColors.text, for: .normal)
        tintColor = KeyColors.text
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Normal colour; pressed keys get a soft darker shade like iPhone (no flicker).
    var baseColor: UIColor = KeyColors.letter { didSet { backgroundColor = baseColor } }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            backgroundColor = isHighlighted && !isCharacter ? KeyColors.pressed : baseColor
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 8).cgPath
    }

    var isCharacter: Bool { if case .char = key.kind { return true } else { return false } }
}

final class KeyboardView: UIView {
    var onKey: ((KeyKind) -> Void)?
    /// Finger dragged down over the keys → close the keyboard. Passes the key that already fired on touch-down.
    var onDragDown: ((KeyKind?) -> Void)?
    /// Space bar trackpad: hold space and slide → move the cursor (steps: + right, − left).
    var onCursorMove: ((Int) -> Void)?
    var onUndoSpace: (() -> Void)?
    /// Slide-to-type (English letters): finger slides across keys → a word.
    var swipeEnabled = false
    var onSwipeBegan: ((KeyKind?) -> Void)?          // undo the letter typed when the finger landed
    var onSwipeWord: (([Character]) -> Void)?
    private var swipeKeys: [ObjectIdentifier: [Character]] = [:]
    private var swiping: Set<ObjectIdentifier> = []
    private var trailPoints: [CGPoint] = []
    private lazy var trail: CAShapeLayer = {
        let l = CAShapeLayer()
        l.strokeColor = UIColor.systemBlue.withAlphaComponent(0.45).cgColor
        l.fillColor = nil
        l.lineWidth = 7
        l.lineCap = .round
        l.lineJoin = .round
        layer.addSublayer(l)
        return l
    }()
    private var cursorTouches: [ObjectIdentifier: CGFloat] = [:]     // touch → last x used
    private let tick = UISelectionFeedbackGenerator()
    var feedbackAllowed = false
    private var starts: [ObjectIdentifier: CGPoint] = [:]
    private var firedOnDown: [ObjectIdentifier: KeyKind] = [:]

    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private let popup = KeyPopup()
    private var popupHide: DispatchWorkItem?

    private var rows: [[Key]] = []
    private var buttons: [[KeyButton]] = []
    private var unitsPerRow: CGFloat = 10
    private var shift: ShiftState = .off
    private var deleteTimer: Timer?

    private let sideMargin: CGFloat = 3
    private let keyGap: CGFloat = 6
    private let rowGap: CGFloat = 11

    func configure(rows newRows: [[Key]], unitsPerRow: CGFloat, shift: ShiftState) {
        self.shift = shift
        let sameShape = newRows.count == rows.count
            && zip(newRows, rows).allSatisfy { new, old in
                new.count == old.count && zip(new, old).allSatisfy { $0.width == $1.width }
            }
        rows = newRows
        if sameShape && self.unitsPerRow == unitsPerRow {
            // Fast path: same layout, only labels change (shift, caps).
            for (r, row) in newRows.enumerated() {
                for (k, key) in row.enumerated() { style(buttons[r][k], as: key) }
            }
            return
        }
        self.unitsPerRow = unitsPerRow
        buttons.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        buttons = newRows.map { row in row.map(makeButton) }
        setNeedsLayout()
    }

    // MARK: Buttons

    private func makeButton(_ key: Key) -> KeyButton {
        let button = KeyButton(key: key)
        style(button, as: key)
        // Keys are drawn only; KeyboardView itself handles every finger (see Touches below).
        button.isUserInteractionEnabled = false
        addSubview(button)
        return button
    }

    private func style(_ button: KeyButton, as key: Key) {
        button.key = key
        let isCharacter = button.isCharacter
        button.baseColor = (isCharacter || key.kind == .space) ? KeyColors.letter : KeyColors.function
        button.titleLabel?.font = isCharacter ? .systemFont(ofSize: 23) : .systemFont(ofSize: 16)

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        button.setImage(nil, for: .normal)
        button.setTitle(nil, for: .normal)
        switch key.kind {
        case .shift:
            let name = shift == .locked ? "capslock.fill" : (shift == .on ? "shift.fill" : "shift")
            button.setImage(UIImage(systemName: name, withConfiguration: symbolConfig), for: .normal)
            if shift != .off { button.baseColor = KeyColors.letter }
        case .delete:
            button.setImage(UIImage(systemName: "delete.left", withConfiguration: symbolConfig), for: .normal)
        case .returnKey:
            button.setImage(UIImage(systemName: "return", withConfiguration: symbolConfig), for: .normal)
        case .emoji:
            button.setImage(UIImage(systemName: "face.smiling", withConfiguration: symbolConfig), for: .normal)
        default:
            button.setTitle(key.label, for: .normal)
        }
    }

    private func firesOnTouchDown(_ kind: KeyKind) -> Bool {
        switch kind {
        // Like iPhone: letters, space, delete, shift and 123/ABC react the instant your finger lands.
        // (Return and 😊 wait for lift, so a brush past them doesn't send or switch.)
        case .char, .delete, .space, .shift, .toNumbers, .toLetters, .toSymbols: return true
        default: return false
        }
    }

    // MARK: Touches — one surface for all fingers, like Apple's keyboard
    // • taps in the gaps go to the nearest key (no "missed" keys)
    // • two thumbs at once work (each finger tracked on its own)
    // • letters, space and delete fire the moment the finger lands

    private var active: [ObjectIdentifier: KeyButton] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        // iOS doesn't send taps on fully transparent parts of a keyboard to the keyboard.
        // A nearly invisible colour makes the gaps between keys tappable (→ nearest key), like iPhone.
        backgroundColor = UIColor(white: 0.5, alpha: 0.012)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func nearestKey(to point: CGPoint) -> KeyButton? {
        guard !buttons.isEmpty else { return nil }
        // the row whose vertical band (key + half the gap above/below) holds the finger
        let rowIndex = buttons.indices.min { a, b in
            abs((buttons[a].first?.frame.midY ?? 0) - point.y) < abs((buttons[b].first?.frame.midY ?? 0) - point.y)
        } ?? 0
        let row = buttons[rowIndex]
        if let hit = row.first(where: { $0.frame.insetBy(dx: -keyGap / 2, dy: 0).minX <= point.x
                                       && point.x <= $0.frame.insetBy(dx: -keyGap / 2, dy: 0).maxX }) {
            return hit
        }
        return row.min { abs($0.frame.midX - point.x) < abs($1.frame.midX - point.x) }
    }

    /// Taps slightly above the top row or at the very edges still count (lighter, easier taps).
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: UIEdgeInsets(top: -14, left: 0, bottom: 0, right: 0)).contains(point)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let button = nearestKey(to: touch.location(in: self)) else { continue }
            active[ObjectIdentifier(touch)] = button
            starts[ObjectIdentifier(touch)] = touch.location(in: self)
            if swipeEnabled, button.isCharacter, let c = button.key.label.lowercased().first, c.isLetter {
                swipeKeys[ObjectIdentifier(touch)] = [c]
            }
            button.isHighlighted = true
            let kind = button.key.kind
            tapFeedback(kind)
            if button.isCharacter { showPopup(over: button) }
            guard firesOnTouchDown(kind) else { continue }
            onKey?(kind)
            firedOnDown[ObjectIdentifier(touch)] = kind
            if kind == .delete {
                // Hold delete to keep deleting.
                deleteTimer?.invalidate()
                deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                    self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { _ in
                        self?.onKey?(.delete)
                    }
                }
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let start = starts[id], let button = active[id] else { continue }
            let p = touch.location(in: self)
            let dy = p.y - start.y, dx = abs(p.x - start.x), rawDx = p.x - start.x

            // Slide-to-type: the finger leaves the first letter → follow the path.
            if swipeKeys[id] != nil {
                let straightDown = dy > 40 && dx < 20
                if !straightDown {
                    // Only one finger down (two-thumb typing never turns into a swipe by accident).
                    if !swiping.contains(id), active.count == 1, hypot(p.x - start.x, p.y - start.y) > 30,
                       let k = nearestKey(to: p), k !== button {
                        swiping.insert(id)
                        onSwipeBegan?(firedOnDown.removeValue(forKey: id))
                        button.isHighlighted = false
                        hidePopup()
                        trailPoints = [start]
                    }
                    if swiping.contains(id) {
                        if let k = nearestKey(to: p), let c = k.key.label.lowercased().first, c.isLetter,
                           swipeKeys[id]?.last != c {
                            swipeKeys[id]?.append(c)
                        }
                        trailPoints.append(p)
                        let path = UIBezierPath()
                        path.move(to: trailPoints[0])
                        trailPoints.dropFirst().forEach { path.addLine(to: $0) }
                        trail.opacity = 1
                        trail.path = path.cgPath
                        continue
                    }
                }
            }

            // Space bar: slide sideways → move the cursor, like iPhone's keyboard trackpad.
            if button.key.kind == .space {
                if cursorTouches[id] == nil, dx > 10 {
                    cursorTouches[id] = p.x
                    if firedOnDown.removeValue(forKey: id) == .space { onUndoSpace?() }   // it was a slide, not a space
                    button.setTitle("", for: .normal)
                    tick.prepare()
                }
                if let lastX = cursorTouches[id] {
                    let step: CGFloat = 9                              // points per character
                    let steps = Int((p.x - lastX) / step)
                    if steps != 0 {
                        onCursorMove?(steps)
                        cursorTouches[id] = lastX + CGFloat(steps) * step
                        if feedbackAllowed { tick.selectionChanged() }
                    }
                    continue
                }
            }

            // Close the keyboard: drag down, or a long swipe to the left.
            let draggedDown = dy > 40 && dx < dy
            let swipedLeft = !swipeEnabled && rawDx < -110 && abs(dy) < 45   // English letters: sliding = typing
            if draggedDown || swipedLeft, button.key.kind != .delete {
                active.removeValue(forKey: id); starts.removeValue(forKey: id)
                let fired = firedOnDown.removeValue(forKey: id)
                button.isHighlighted = false
                hidePopup()
                onDragDown?(fired)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            starts.removeValue(forKey: id)
            firedOnDown.removeValue(forKey: id)
            let movedCursor = cursorTouches.removeValue(forKey: id) != nil
            let keys = swipeKeys.removeValue(forKey: id)
            if swiping.remove(id) != nil {
                active.removeValue(forKey: id)
                if let k = nearestKey(to: touch.location(in: self)), let c = k.key.label.lowercased().first,
                   c.isLetter, var keys, keys.last != c {
                    keys.append(c); onSwipeWord?(keys)
                } else if let keys { onSwipeWord?(keys) }
                fadeTrail()
                continue
            }
            guard let button = active.removeValue(forKey: id) else { continue }
            button.isHighlighted = false
            let kind = button.key.kind
            if movedCursor { style(button, as: button.key); continue }   // a cursor slide, not a space
            if kind == .delete { stopRepeat() }
            if button.isCharacter { hidePopup() }
            // other keys (space, shift, 123, return, 😊) fire on lift, if the finger is still on/near them
            if !firesOnTouchDown(kind),
               button.frame.insetBy(dx: -keyGap * 4, dy: -rowGap * 2).contains(touch.location(in: self)) {
                onKey?(kind)
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            starts.removeValue(forKey: id)
            firedOnDown.removeValue(forKey: id)
            cursorTouches.removeValue(forKey: id)
            swipeKeys.removeValue(forKey: id)
            if swiping.remove(id) != nil { fadeTrail() }
            guard let button = active.removeValue(forKey: id) else { continue }
            button.isHighlighted = false
            style(button, as: button.key)
            if button.key.kind == .delete { stopRepeat() }
        }
        hidePopup()
    }

    private func fadeTrail() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = 0.25
        trail.add(fade, forKey: "fade")
        trail.opacity = 0
        trailPoints = []
    }

    // MARK: Tap feedback — small pop-up letter, light tap, soft click (like iPhone)

    private func tapFeedback(_ kind: KeyKind) {
        if KeyboardSettings.keySound {
            // 1104 = letter click, 1155 = delete, 1156 = space/return (Apple's keyboard sounds)
            let sound: UInt32 = kind == .delete ? 1155 : ((kind == .space || kind == .returnKey) ? 1156 : 1104)
            DispatchQueue.global(qos: .userInteractive).async { AudioServicesPlaySystemSound(sound) }
        }
        if feedbackAllowed, KeyboardSettings.keyHaptic {
            haptic.impactOccurred(intensity: 0.6)
            haptic.prepare()
        }
    }

    private func showPopup(over button: KeyButton) {
        popupHide?.cancel()
        popup.show(button.key.label, over: button.frame, in: self)
    }

    private func hidePopup() {
        popupHide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.popup.hide() }
        popupHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)   // stays visible even on quick taps
    }

    private func stopRepeat() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !rows.isEmpty, buttons.count == rows.count else { return }

        let width = bounds.width
        let rowCount = CGFloat(rows.count)
        let topInset: CGFloat = 8, bottomInset: CGFloat = 4
        let rowHeight = (bounds.height - topInset - bottomInset - rowGap * (rowCount - 1)) / rowCount
        let unit = (width - 2 * sideMargin - keyGap * (unitsPerRow - 1)) / unitsPerRow

        func fixedWidth(_ key: Key) -> CGFloat { key.width * unit + max(key.width - 1, 0) * keyGap }

        for (rowIndex, row) in rows.enumerated() {
            let y = topInset + CGFloat(rowIndex) * (rowHeight + rowGap)
            let gaps = keyGap * CGFloat(row.count - 1)
            let fixedTotal = row.filter { $0.width > 0 }.map(fixedWidth).reduce(0, +)
            let flexCount = CGFloat(row.filter { $0.width == 0 }.count)
            let available = width - 2 * sideMargin

            let flexWidth = flexCount > 0 ? max((available - fixedTotal - gaps) / flexCount, unit) : 0
            let rowWidth = fixedTotal + flexWidth * flexCount + gaps
            var x = flexCount > 0 ? sideMargin : (width - rowWidth) / 2   // rows without stretch keys are centered

            for (keyIndex, key) in row.enumerated() {
                let keyWidth = key.width == 0 ? flexWidth : fixedWidth(key)
                buttons[rowIndex][keyIndex].frame = CGRect(x: x, y: y, width: keyWidth, height: rowHeight)
                x += keyWidth + keyGap
            }
        }
    }
}

/// The little enlarged letter that appears above your finger.
final class KeyPopup: UIView {
    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        backgroundColor = KeyColors.letter
        layer.cornerRadius = 10
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)
        label.font = .systemFont(ofSize: 32)
        label.textAlignment = .center
        label.textColor = KeyColors.text
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        addSubview(label)
        isUserInteractionEnabled = false
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ text: String, over key: CGRect, in parent: UIView) {
        if superview !== parent { parent.addSubview(self) }
        parent.bringSubviewToFront(self)
        let width = max(key.width * 1.5, 44), height = key.height * 1.25
        var x = key.midX - width / 2
        x = min(max(x, 2), parent.bounds.width - width - 2)
        frame = CGRect(x: x, y: key.minY - height - 4, width: width, height: height)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 10).cgPath
        label.frame = bounds.insetBy(dx: 4, dy: 2)
        label.text = text
        isHidden = false
        alpha = 1
        transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
        UIView.animate(withDuration: 0.07, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.transform = .identity
        }
    }

    func hide() {
        UIView.animate(withDuration: 0.06, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction],
                       animations: { self.alpha = 0 }, completion: { done in if done && self.alpha == 0 { self.isHidden = true } })
    }
}
