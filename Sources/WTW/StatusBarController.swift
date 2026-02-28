import AppKit

protocol StatusBarDelegate: AnyObject {
    func pttDidStart()
    func pttDidEnd()
    func menuWillOpen()
}

/// Custom status bar view with two clickable zones:
/// - Left zone (mic icon): hold for push-to-talk
/// - Right zone (▼ arrow): click to open dropdown menu
class StatusBarController {

    weak var delegate: StatusBarDelegate?

    let statusItem: NSStatusItem
    let menu: NSMenu

    private let containerView: StatusBarContainerView
    private var pttActive = false

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()

        containerView = StatusBarContainerView()
        containerView.frame = NSRect(x: 0, y: 0, width: 40, height: 22)

        // Wire up the custom view
        statusItem.button?.addSubview(containerView)
        statusItem.button?.frame = containerView.frame
        statusItem.length = containerView.frame.width

        containerView.onMicMouseDown = { [weak self] in
            self?.handlePTTStart()
        }
        containerView.onMicMouseUp = { [weak self] in
            self?.handlePTTEnd()
        }
        containerView.onArrowClick = { [weak self] in
            self?.showMenu()
        }
    }

    func updateMicIcon(muted: Bool?, connected: Bool) {
        containerView.updateMicState(muted: muted, connected: connected)
    }

    func setPTTActive(_ active: Bool) {
        containerView.setPTTActive(active)
    }

    // MARK: - Private

    private func handlePTTStart() {
        guard !pttActive else { return }
        pttActive = true
        print("[WTW] PTT start (menu bar)")
        delegate?.pttDidStart()
    }

    private func handlePTTEnd() {
        guard pttActive else { return }
        pttActive = false
        print("[WTW] PTT end (menu bar)")
        delegate?.pttDidEnd()
    }

    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        // Remove menu so next left-click doesn't trigger it
        statusItem.menu = nil
    }
}

// MARK: - Custom View

class StatusBarContainerView: NSView {

    var onMicMouseDown: (() -> Void)?
    var onMicMouseUp: (() -> Void)?
    var onArrowClick: (() -> Void)?

    private let micImageView = NSImageView()
    private let arrowImageView = NSImageView()
    private let iconSize: CGFloat = 22
    private let arrowSize: CGFloat = 10

    private var baseIcon: NSImage?
    private var micMuted: Bool? = nil   // nil = no meeting
    private var isConnected = false
    private var isMouseDownOnMic = false
    private var pttActive = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        // Load walkie-talkie PNG from bundle or alongside executable
        baseIcon = loadIcon()

        micImageView.imageScaling = .scaleProportionallyDown
        addSubview(micImageView)

        // Arrow (SF Symbol chevron)
        if let arrowImage = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Menu") {
            arrowImage.isTemplate = true
            arrowImageView.image = arrowImage
        }
        arrowImageView.imageScaling = .scaleProportionallyDown
        addSubview(arrowImageView)

        updateAppearance()
    }

    private func loadIcon() -> NSImage? {
        // Try bundle Resources first (.app bundle)
        if let resourcePath = Bundle.main.resourcePath {
            let bundlePath = (resourcePath as NSString).appendingPathComponent("walkie-talkie.png")
            if let img = NSImage(contentsOfFile: bundlePath) { return img }
        }
        // Fallback: look next to the executable (dev builds)
        let execDir = (CommandLine.arguments[0] as NSString).deletingLastPathComponent
        let devPath = (execDir as NSString).appendingPathComponent("walkie-talkie.png")
        if let img = NSImage(contentsOfFile: devPath) { return img }
        // Last resort: try the source directory
        let srcPath = (execDir as NSString).appendingPathComponent("../../Sources/WTW/walkie-talkie.png")
        return NSImage(contentsOfFile: srcPath)
    }

    func updateMicState(muted: Bool?, connected: Bool) {
        micMuted = muted
        isConnected = connected
        updateAppearance()
    }

    func setPTTActive(_ active: Bool) {
        pttActive = active
        updateAppearance()
    }

    private func updateAppearance() {
        guard let icon = baseIcon else { return }

        if !isConnected {
            toolTip = "Waiting for browser…"
            let template = icon.copy() as! NSImage
            template.isTemplate = true
            micImageView.image = template
            micImageView.alphaValue = 0.5
        } else if pttActive {
            toolTip = "Talking..."
            micImageView.image = tintedIcon(icon, color: .systemGreen)
            micImageView.alphaValue = 1.0
        } else if let muted = micMuted {
            toolTip = muted ? "Muted — click and hold to talk" : "Unmuted"
            micImageView.image = tintedIcon(icon, color: muted ? .systemRed : .systemGreen)
            micImageView.alphaValue = 1.0
        } else {
            toolTip = "No active meeting"
            let template = icon.copy() as! NSImage
            template.isTemplate = true
            micImageView.image = template
            micImageView.alphaValue = 0.5
        }
    }

    /// Renders the icon into a Retina-resolution bitmap with a specific color baked in.
    private func tintedIcon(_ source: NSImage, color: NSColor) -> NSImage {
        let scale: CGFloat = 2 // Retina
        let pointSize = NSSize(width: iconSize, height: iconSize)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(iconSize * scale),
            pixelsHigh: Int(iconSize * scale),
            bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        rep.size = pointSize

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(origin: .zero, size: pointSize))
        color.set()
        NSRect(origin: .zero, size: pointSize).fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: pointSize)
        image.addRepresentation(rep)
        image.isTemplate = false
        return image
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        let iconY = (h - iconSize) / 2
        let arrowY = (h - arrowSize) / 2

        micImageView.frame = NSRect(x: 2, y: iconY, width: iconSize, height: iconSize)
        arrowImageView.frame = NSRect(x: iconSize + 4, y: arrowY, width: arrowSize + 4, height: arrowSize)
    }

    // MARK: - Mouse handling

    private func isInArrowZone(_ point: NSPoint) -> Bool {
        return point.x >= iconSize + 4
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        if isInArrowZone(point) {
            // Highlight arrow briefly then show menu
            onArrowClick?()
        } else {
            // PTT: mouse down on mic = start talking
            isMouseDownOnMic = true
            onMicMouseDown?()
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isMouseDownOnMic {
            isMouseDownOnMic = false
            onMicMouseUp?()
        }
    }
}
