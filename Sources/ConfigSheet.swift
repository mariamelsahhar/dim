import AppKit
import ScreenSaver

/// The "Options…" window shown from System Settings > Screen Saver.
final class ConfigSheetController: NSObject {
    let window: NSWindow
    private let focusField = NSTextField()
    private let breakField = NSTextField()

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 170),
                          styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        window.title = "dim saver Options"
        let v = window.contentView!

        let heading = NSTextField(labelWithString: "Timer lengths (minutes)")
        heading.font = .boldSystemFont(ofSize: 13)
        heading.frame = NSRect(x: 20, y: 128, width: 280, height: 20)
        v.addSubview(heading)

        addRow(label: "Focus", field: focusField, y: 92, in: v)
        addRow(label: "Break", field: breakField, y: 58, in: v)

        let ok = NSButton(title: "Done", target: self, action: #selector(done))
        ok.keyEquivalent = "\r"
        ok.bezelStyle = .rounded
        ok.frame = NSRect(x: 210, y: 14, width: 90, height: 30)
        v.addSubview(ok)

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        cancel.bezelStyle = .rounded
        cancel.frame = NSRect(x: 115, y: 14, width: 90, height: 30)
        v.addSubview(cancel)
    }

    private func addRow(label: String, field: NSTextField, y: CGFloat, in v: NSView) {
        let l = NSTextField(labelWithString: label)
        l.frame = NSRect(x: 20, y: y + 3, width: 80, height: 20)
        v.addSubview(l)
        let f = NumberFormatter()
        f.minimum = 1
        f.maximum = 600
        f.allowsFloats = false
        field.formatter = f
        field.frame = NSRect(x: 110, y: y, width: 80, height: 24)
        v.addSubview(field)
    }

    func loadValues() {
        let d = DimSaverView.defaults
        focusField.integerValue = d?.integer(forKey: DimSaverView.focusKey) ?? 90
        breakField.integerValue = d?.integer(forKey: DimSaverView.breakKey) ?? 30
    }

    @objc private func done() {
        window.makeFirstResponder(nil)   // commit any field being edited
        if let d = DimSaverView.defaults {
            d.set(max(1, focusField.integerValue), forKey: DimSaverView.focusKey)
            d.set(max(1, breakField.integerValue), forKey: DimSaverView.breakKey)
            d.synchronize()
        }
        close()
    }

    @objc private func cancel() { close() }

    private func close() {
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.close()
        }
    }
}
