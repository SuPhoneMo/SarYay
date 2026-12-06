// ClipboardPanel.swift
// The 📋 panel inside the keyboard: tap to paste, swipe left to delete, Edit to delete or reorder.
// (Changing an item's text happens in the BurmeseAI app — a keyboard can't type into itself.)

import UIKit

final class ClipboardPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    var onPaste: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let store = ClipboardStore.shared
    private var items: [String] = []

    private let table = UITableView(frame: .zero, style: .plain)
    private let titleLabel = UILabel()
    private let editButton = UIButton(type: .system)
    private let backButton = UIButton(type: .system)
    private let emptyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.13, alpha: 1) : UIColor(white: 0.95, alpha: 1) }
        layer.cornerRadius = 12
        clipsToBounds = true

        backButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        backButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)

        titleLabel.text = "Clipboard"
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .tintColor
        titleLabel.textAlignment = .center

        editButton.setTitle("Edit", for: .normal)
        editButton.titleLabel?.font = .systemFont(ofSize: 17)
        editButton.addAction(UIAction { [weak self] _ in self?.toggleEditing() }, for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [backButton, titleLabel, editButton])
        header.distribution = .equalCentering
        header.alignment = .center
        header.isLayoutMarginsRelativeArrangement = true
        header.layoutMargins = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)

        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 52
        table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")

        emptyLabel.text = "Copy text anywhere, then open this keyboard — it saves here."
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [header, table])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 44),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 20),
            emptyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func reload() {
        items = store.items
        emptyLabel.isHidden = !items.isEmpty
        table.reloadData()
    }

    private func toggleEditing() {
        table.setEditing(!table.isEditing, animated: true)
        editButton.setTitle(table.isEditing ? "Done" : "Edit", for: .normal)
    }

    // MARK: Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = items[indexPath.row]
        content.textProperties.numberOfLines = 3
        content.textProperties.font = .systemFont(ofSize: 17)
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !tableView.isEditing else { return }
        onPaste?(items[indexPath.row])
    }

    // Swipe left → Delete
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            self?.deleteRow(at: indexPath)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }

    // Edit mode: red ⊖ delete + drag handles to reorder
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete { deleteRow(at: indexPath) }
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { true }

    func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        store.move(from: source.row, to: destination.row)
        items = store.items
    }

    private func deleteRow(at indexPath: IndexPath) {
        store.remove(at: indexPath.row)
        items = store.items
        table.deleteRows(at: [indexPath], with: .automatic)
        emptyLabel.isHidden = !items.isEmpty
    }
}
