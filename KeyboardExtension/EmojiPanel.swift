// EmojiPanel.swift
// The 😊 emoji keyboard: Recent + categories like iPhone, a category bar, ABC to go back, and delete.

import UIKit

final class EmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onEmoji: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onClose: (() -> Void)?

    private struct Category {
        let symbol: String
        var emojis: [String]
    }

    private let defaults = UserDefaults(suiteName: Config.appGroup) ?? .standard
    private let recentKey = "emoji.recent"
    private var categories: [Category] = []
    private var categoryButtons: [UIButton] = []

    private let collection: UICollectionView
    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: 6, bottom: 8, right: 6)
        layout.headerReferenceSize = CGSize(width: 100, height: 22)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        categories = Self.buildCategories()
        categories.insert(Category(symbol: "clock", emojis: recent()), at: 0)

        backgroundColor = .clear
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.showsVerticalScrollIndicator = false
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        collection.register(HeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "header")
        if #available(iOS 26.0, *) {
            collection.topEdgeEffect.isHidden = true
            collection.bottomEdgeEffect.isHidden = true
        }

        // Bottom bar: ABC | category icons | ⌫
        let abc = UIButton(type: .system)
        abc.setTitle("ABC", for: .normal)
        abc.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        abc.tintColor = .label
        abc.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)

        let delete = UIButton(type: .system)
        delete.setImage(UIImage(systemName: "delete.left"), for: .normal)
        delete.tintColor = .label
        delete.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchDown)

        let iconStack = UIStackView()
        iconStack.distribution = .fillEqually
        for (index, category) in categories.enumerated() {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: category.symbol), for: .normal)
            button.tintColor = .secondaryLabel
            button.addAction(UIAction { [weak self] _ in self?.jump(to: index) }, for: .touchUpInside)
            categoryButtons.append(button)
            iconStack.addArrangedSubview(button)
        }

        let bottomBar = UIStackView(arrangedSubviews: [abc, iconStack, delete])
        bottomBar.spacing = 4
        abc.widthAnchor.constraint(equalToConstant: 48).isActive = true
        delete.widthAnchor.constraint(equalToConstant: 44).isActive = true

        [collection, bottomBar].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; addSubview($0) }
        NSLayoutConstraint.activate([
            collection.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            bottomBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            bottomBar.heightAnchor.constraint(equalToConstant: 38),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Call before showing, so Recent is up to date.
    func reload() {
        categories[0].emojis = recent()
        collection.reloadData()
    }

    private func jump(to section: Int) {
        guard collection.numberOfSections > section, collection.numberOfItems(inSection: section) > 0 else { return }
        collection.scrollToItem(at: IndexPath(item: 0, section: section), at: .top, animated: false)
        collection.contentOffset.y -= 22   // show the section title too
    }

    private func recent() -> [String] { defaults.stringArray(forKey: recentKey) ?? [] }

    private func remember(_ emoji: String) {
        var list = recent().filter { $0 != emoji }
        list.insert(emoji, at: 0)
        defaults.set(Array(list.prefix(32)), forKey: recentKey)
    }

    // MARK: Data

    private static func range(_ from: UInt32, _ to: UInt32, skip: Set<UInt32> = []) -> [String] {
        (from...to).compactMap { value in
            guard !skip.contains(value), let scalar = Unicode.Scalar(value), scalar.properties.isEmojiPresentation else { return nil }
            return String(scalar)
        }
    }

    private static func buildCategories() -> [Category] {
        [
            Category(symbol: "face.smiling", emojis:
                range(0x1F600, 0x1F64F) + range(0x1F910, 0x1F92F) + range(0x1F970, 0x1F97A)),
            Category(symbol: "hand.wave", emojis:
                range(0x1F446, 0x1F450) + range(0x1F918, 0x1F91F) + range(0x1F930, 0x1F93A)
                + ["❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "🤎", "💔", "❣️", "💕", "💞", "💓", "💗", "💖", "💘", "💝"]),
            Category(symbol: "pawprint", emojis:
                range(0x1F400, 0x1F43C) + range(0x1F980, 0x1F9AE) + range(0x1F331, 0x1F344)),
            Category(symbol: "fork.knife", emojis:
                range(0x1F345, 0x1F37F) + range(0x1F950, 0x1F96F) + range(0x1F9C0, 0x1F9CB)),
            Category(symbol: "soccerball", emojis:
                range(0x1F380, 0x1F393) + range(0x1F3A0, 0x1F3CA) + range(0x1F3CF, 0x1F3D3) + ["⚽", "⚾", "⛳", "⛸️"]),
            Category(symbol: "car", emojis:
                range(0x1F680, 0x1F6C5) + range(0x1F3D4, 0x1F3F0)),
            Category(symbol: "lightbulb", emojis:
                range(0x1F4A1, 0x1F4FC) + range(0x1F50A, 0x1F53D)),
            Category(symbol: "number", emojis:
                ["✅", "❌", "⭕", "❗", "❓", "⚠️", "✨", "⭐", "🔥", "💯", "🎉", "💤", "💢", "💬", "💭", "🆗", "🆕", "🔔", "♻️", "✔️", "➕", "➖", "➗", "✖️"]
                + range(0x1F534, 0x1F53D) + range(0x1F7E0, 0x1F7EB)),
        ]
    }

    // MARK: Collection view

    func numberOfSections(in collectionView: UICollectionView) -> Int { categories.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        categories[section].emojis.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath) as! EmojiCell
        cell.label.text = categories[indexPath.section].emojis[indexPath.item]
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header", for: indexPath) as! HeaderView
        let titles = ["Recent", "Smileys", "People & Hearts", "Animals & Nature", "Food", "Activity", "Travel", "Objects", "Symbols"]
        header.label.text = indexPath.section < titles.count ? titles[indexPath.section].uppercased() : ""
        return header
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        categories[section].emojis.isEmpty ? .zero : CGSize(width: collectionView.bounds.width, height: 22)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let side = floor((collectionView.bounds.width - 12) / 8)
        return CGSize(width: side, height: side)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let emoji = categories[indexPath.section].emojis[indexPath.item]
        onEmoji?(emoji)
        remember(emoji)
    }
}

private final class EmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 32)
        label.textAlignment = .center
        label.frame = contentView.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
}

private final class HeaderView: UICollectionReusableView {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabel
        label.frame = bounds.insetBy(dx: 10, dy: 0)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
}
