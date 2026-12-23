import AppKit

/// Keeps the selected row in the accent colour while the search box has focus.
final class ResultRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

final class ResultCell: NSTableCellView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    init(width: CGFloat, height: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        icon.frame = NSRect(x: 14, y: 8, width: 32, height: 32)
        title.frame = NSRect(x: 58, y: 23, width: width - 76, height: 20)
        detail.frame = NSRect(x: 58, y: 6, width: width - 76, height: 16)
        title.font = .systemFont(ofSize: 15)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingMiddle
        detail.lineBreakMode = .byTruncatingMiddle
        addSubview(icon)
        addSubview(title)
        addSubview(detail)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: Item) {
        icon.image = NSWorkspace.shared.icon(forFile: item.path)
        title.stringValue = item.name
        detail.stringValue = (item.path as NSString).abbreviatingWithTildeInPath
    }
}
