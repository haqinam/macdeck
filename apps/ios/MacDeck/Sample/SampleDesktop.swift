import UIKit

enum SampleApp: String, CaseIterable {
    case files, notes, music, terminal

    var name: String { rawValue.capitalized }

    private var look: (symbol: String, top: UIColor, bottom: UIColor) {
        switch self {
        case .files: ("folder.fill", UIColor(rgb: 0x5AC8FA), UIColor(rgb: 0x1D6FE0))
        case .notes: ("pencil.and.scribble", UIColor(rgb: 0xFFD75E), UIColor(rgb: 0xF29B1D))
        case .music: ("waveform", UIColor(rgb: 0xFF7EB3), UIColor(rgb: 0xC13BCB))
        case .terminal: ("chevron.right", UIColor(rgb: 0x4A4F5C), UIColor(rgb: 0x16181D))
        }
    }

    func icon(side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            draw(in: CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 0.06, dy: side * 0.06), context.cgContext)
        }
    }

    func draw(in frame: CGRect, _ context: CGContext) {
        context.saveGState()
        UIBezierPath(roundedRect: frame, cornerRadius: frame.width * 0.23).addClip()
        context.fillGradient([look.top, look.bottom], in: frame)
        context.restoreGState()
        SampleDesktop.symbol(look.symbol, size: frame.width * 0.46, weight: .semibold, color: .white, center: CGPoint(x: frame.midX, y: frame.midY))
    }
}

/// Draws the sample's screen and keeps what is on it. Used on the sample's queue only.
final class SampleDesktop {
    static let size = CGSize(width: 1512, height: 982)
    static let scale: CGFloat = 2
    private static let bar: CGFloat = 34, title: CGFloat = 44

    private struct Window {
        let app: SampleApp
        var frame: CGRect
        var isHidden = false
    }

    private struct Song { let title: String, artist: String, seconds: Int, colors: [Int] }

    private static let songs = [
        Song(title: "Blue Hour", artist: "The Hinges", seconds: 214, colors: [0x2F6FD0, 0x8A4FB0, 0xE08A5C]),
        Song(title: "Paper Boats", artist: "Marlow & June", seconds: 187, colors: [0x0FA3A3, 0x2F6FD0, 0x1B2A6B]),
        Song(title: "Slow Light", artist: "Northwindow", seconds: 241, colors: [0xF2994A, 0xD0609A, 0x5B2A86])
    ]

    var isDark = true
    var volume = 60
    var brightness = 80
    var showsOverview = false
    private(set) var note = "Weekend trip\n\n• Book the cabin\n• Send Maya the photos\n• Finish the slides on the train\n\nTap here and type. This is a sample, so go ahead."
    private var log = "Last login: today on ttys001\nsample@mac ~ % "
    private var typed = ""
    private var noteScroll: CGFloat = 0
    private var song = 0
    private var played = 64
    private var isPlaying = true
    private var level: (symbol: String, value: Int, until: Date)?
    private var wallpapers: [Bool: UIImage] = [:]
    /// Back to front.
    private var windows = [
        Window(app: .files, frame: CGRect(x: 96, y: 92, width: 700, height: 440)),
        Window(app: .music, frame: CGRect(x: 1010, y: 96, width: 400, height: 540)),
        Window(app: .notes, frame: CGRect(x: 380, y: 250, width: 720, height: 520))
    ]
    private var closed: [SampleApp: CGRect] = [.terminal: CGRect(x: 300, y: 190, width: 800, height: 500)]

    // MARK: - Windows

    var front: SampleApp? { windows.last { !$0.isHidden }?.app }
    func isRunning(_ app: SampleApp) -> Bool { windows.contains { $0.app == app } }
    func isHidden(_ app: SampleApp) -> Bool { windows.first { $0.app == app }?.isHidden ?? false }

    func open(_ app: SampleApp) {
        showsOverview = false
        if let index = windows.firstIndex(where: { $0.app == app }) {
            var window = windows.remove(at: index)
            window.isHidden = false
            windows.append(window)
        } else {
            windows.append(Window(app: app, frame: closed[app] ?? CGRect(x: 300, y: 190, width: 800, height: 500)))
        }
    }

    func hide(_ app: SampleApp) {
        if let index = windows.firstIndex(where: { $0.app == app }) { windows[index].isHidden = true }
    }

    func hideAll() {
        let hides = windows.contains { !$0.isHidden }
        for index in windows.indices { windows[index].isHidden = hides }
    }

    func quit(_ app: SampleApp) {
        guard let index = windows.firstIndex(where: { $0.app == app }) else { return }
        closed[app] = windows.remove(at: index).frame
    }

    func switchApp(forward: Bool) {
        let apps = SampleApp.allCases.filter(isRunning)
        guard !apps.isEmpty else { return }
        let index = front.flatMap(apps.firstIndex) ?? 0
        open(apps[(index + (forward ? 1 : apps.count - 1)) % apps.count])
    }

    private static let workspace = CGRect(x: 12, y: bar + 12, width: size.width - 24, height: size.height - bar - 122)

    func tile(_ layout: String) {
        guard let front, let index = windows.firstIndex(where: { $0.app == front }) else { return }
        let area = Self.workspace, gap: CGFloat = 6
        switch layout {
        case "left": windows[index].frame = CGRect(x: area.minX, y: area.minY, width: area.width / 2 - gap, height: area.height)
        case "right": windows[index].frame = CGRect(x: area.midX + gap, y: area.minY, width: area.width / 2 - gap, height: area.height)
        case "top": windows[index].frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height / 2 - gap)
        case "bottom": windows[index].frame = CGRect(x: area.minX, y: area.midY + gap, width: area.width, height: area.height / 2 - gap)
        case "maximize", "fullscreen": windows[index].frame = area
        case "center": windows[index].frame = CGRect(x: area.midX - 410, y: area.midY - 270, width: 820, height: 540)
        case "minimize": hide(front)
        case "close": quit(front)
        default: break
        }
    }

    // MARK: - Pointer

    /// Where a drag began, if it was on a title bar.
    func press(at point: CGPoint) -> CGPoint? {
        guard !showsOverview, let window = windows.last(where: { !$0.isHidden && $0.frame.contains(point) }) else { return nil }
        open(window.app)
        return point.y < window.frame.minY + Self.title && point.x > window.frame.minX + 84 ? point : nil
    }

    func dragFront(by delta: CGVector) {
        guard let front, let index = windows.firstIndex(where: { $0.app == front }) else { return }
        windows[index].frame.origin.x += delta.dx
        windows[index].frame.origin.y = max(windows[index].frame.origin.y + delta.dy, Self.bar)
    }

    /// Returns whether the click landed where text can be typed.
    func click(at point: CGPoint, isDouble: Bool) -> Bool {
        if let app = zip(SampleApp.allCases, dockFrames).first(where: { $1.contains(point) })?.0 {
            open(app)
            return false
        }
        if showsOverview {
            if let app = overview.last(where: { $0.frame.contains(point) })?.app { open(app) } else { showsOverview = false }
            return false
        }
        guard let window = windows.last(where: { !$0.isHidden && $0.frame.contains(point) }) else { return false }
        open(window.app)
        let inside = CGPoint(x: point.x - window.frame.minX, y: point.y - window.frame.minY)
        if inside.y < Self.title {
            if isDouble { tile("maximize") }
            switch inside.x {
            case 10..<32: quit(window.app)
            case 32..<53: hide(window.app)
            case 53..<76: tile("maximize")
            default: break
            }
            return false
        }
        if window.app == .music { clickMusic(inside, in: window.frame.size) }
        return window.app == .notes || window.app == .terminal
    }

    private func clickMusic(_ point: CGPoint, in size: CGSize) {
        guard point.y > size.height - 90 else { return }
        media(point.x < size.width * 0.4 ? "prev" : point.x > size.width * 0.6 ? "next" : "play_pause")
    }

    func scroll(by amount: CGFloat, at point: CGPoint) {
        guard let window = windows.last(where: { !$0.isHidden && $0.frame.contains(point) }), window.app == .notes else { return }
        noteScroll = min(max(noteScroll - amount, 0), 400)
    }

    // MARK: - Keyboard

    func type(_ text: String, run: (String) -> String) {
        switch front {
        case .notes: note += text
        case .terminal:
            for character in text {
                if character == "\n" {
                    let output = typed == "clear" ? "" : run(typed)
                    log = typed == "clear" ? "" : log + typed + "\n" + (output.isEmpty ? "" : output + "\n")
                    log += "sample@mac ~ % "
                    typed = ""
                } else {
                    typed.append(character)
                }
            }
        case .music: if text == " " { media("play_pause") }
        default: break
        }
    }

    func erase() {
        if front == .notes { _ = note.popLast() } else if front == .terminal { _ = typed.popLast() }
    }

    // MARK: - Sound and light

    func media(_ action: String) {
        switch action {
        case "next": song = (song + 1) % Self.songs.count
        case "prev": song = (song + Self.songs.count - 1) % Self.songs.count
        default:
            isPlaying.toggle()
            return
        }
        played = 0
        isPlaying = true
    }

    /// The menu bar's clock. Tests set it to match the pictures' status bar.
    private static var now: Date {
        #if DEBUG
        if let time = ProcessInfo.processInfo.environment["MACDECK_SAMPLE_TIME"].flatMap(TimeInterval.init) { return Date(timeIntervalSince1970: time) }
        #endif
        return .now
    }

    func showLevel(_ symbol: String, _ value: Int) { level = (symbol, value, Date.now + 1.5) }

    /// Called every second. Returns whether the picture changed.
    func tick() -> Bool {
        if isPlaying {
            played += 1
            if played >= Self.songs[song].seconds { media("next") }
        }
        let levelIsOver = level.map { $0.until < .now } ?? false
        if levelIsOver { level = nil }
        return levelIsOver || (isPlaying && windows.contains { $0.app == .music && !$0.isHidden })
    }

    // MARK: - Drawing

    func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: Self.size, format: format).jpegData(withCompressionQuality: 0.88) { draw($0.cgContext) }
    }

    private var paper: UIColor { isDark ? UIColor(rgb: 0x1F2028) : UIColor(rgb: 0xFBFBFD) }
    private var ink: UIColor { isDark ? UIColor(rgb: 0xF2F2F6) : UIColor(rgb: 0x1C1C22) }
    private var faint: UIColor { ink.withAlphaComponent(0.55) }

    private func draw(_ context: CGContext) {
        let wallpaper = wallpapers[isDark] ?? Self.wallpaper(isDark: isDark)
        wallpapers[isDark] = wallpaper
        wallpaper.draw(in: CGRect(origin: .zero, size: Self.size))
        if showsOverview {
            UIColor.black.withAlphaComponent(0.3).setFill()
            context.fill(CGRect(origin: .zero, size: Self.size))
            for item in overview {
                guard let window = windows.first(where: { $0.app == item.app }) else { continue }
                context.saveGState()
                context.translateBy(x: item.frame.minX, y: item.frame.minY)
                context.scaleBy(x: item.frame.width / window.frame.width, y: item.frame.height / window.frame.height)
                context.translateBy(x: -window.frame.minX, y: -window.frame.minY)
                draw(window, isFront: true, context)
                context.restoreGState()
                Self.text(item.app.name, size: 17, weight: .semibold, color: .white, at: CGPoint(x: item.frame.midX, y: item.frame.maxY + 14), centered: true)
            }
        } else {
            for window in windows where !window.isHidden { draw(window, isFront: window.app == front, context) }
        }
        drawMenuBar(context)
        drawDock(context)
        if let level { drawLevel(level.symbol, level.value) }
        if brightness < 60 {
            UIColor.black.withAlphaComponent(CGFloat(60 - brightness) / 85).setFill()
            context.fill(CGRect(origin: .zero, size: Self.size))
        }
    }

    private var overview: [(app: SampleApp, frame: CGRect)] {
        let shown = windows.filter { !$0.isHidden }
        guard !shown.isEmpty else { return [] }
        let columns = shown.count > 2 ? 2 : shown.count, rows = (shown.count + columns - 1) / columns
        let area = CGRect(x: 120, y: 90, width: Self.size.width - 240, height: Self.size.height - 250)
        let cell = CGSize(width: area.width / CGFloat(columns), height: area.height / CGFloat(rows))
        return shown.enumerated().map { index, window in
            let fit = min((cell.width - 50) / window.frame.width, (cell.height - 70) / window.frame.height, 1)
            let size = CGSize(width: window.frame.width * fit, height: window.frame.height * fit)
            let middle = CGPoint(x: area.minX + cell.width * (CGFloat(index % columns) + 0.5), y: area.minY + cell.height * (CGFloat(index / columns) + 0.5))
            return (window.app, CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height))
        }
    }

    private func drawMenuBar(_ context: CGContext) {
        UIColor.black.withAlphaComponent(isDark ? 0.28 : 0.16).setFill()
        context.fill(CGRect(x: 0, y: 0, width: Self.size.width, height: Self.bar))
        Self.symbol("circle.hexagongrid.fill", size: 15, weight: .semibold, color: .white, center: CGPoint(x: 28, y: Self.bar / 2))
        var x: CGFloat = 52
        for (index, item) in [front?.name ?? "Files", "File", "Edit", "View", "Window", "Help"].enumerated() {
            x += Self.text(item, size: 14, weight: index == 0 ? .bold : .medium, color: .white, at: CGPoint(x: x, y: 8)) + 22
        }
        let time = Self.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
        Self.text(time, size: 14, weight: .medium, color: .white, at: CGPoint(x: Self.size.width - 20, y: 8), endsThere: true)
        for (index, name) in ["battery.75percent", "wifi", "speaker.wave.2.fill"].enumerated() {
            Self.symbol(name, size: 15, weight: .medium, color: .white, center: CGPoint(x: Self.size.width - 214 - CGFloat(index) * 36, y: Self.bar / 2))
        }
    }

    private var dockFrames: [CGRect] {
        let side: CGFloat = 62, gap: CGFloat = 14, count = CGFloat(SampleApp.allCases.count)
        let start = (Self.size.width - side * count - gap * (count - 1)) / 2
        return (0..<SampleApp.allCases.count).map { CGRect(x: start + CGFloat($0) * (side + gap), y: Self.size.height - 90, width: side, height: side) }
    }

    private func drawDock(_ context: CGContext) {
        let frames = dockFrames
        let shelf = frames[0].union(frames[frames.count - 1]).insetBy(dx: -13, dy: -11).offsetBy(dx: 0, dy: 3)
        let path = UIBezierPath(roundedRect: shelf, cornerRadius: 26)
        UIColor.white.withAlphaComponent(isDark ? 0.17 : 0.38).setFill()
        path.fill()
        UIColor.white.withAlphaComponent(0.25).setStroke()
        path.stroke()
        for (app, frame) in zip(SampleApp.allCases, frames) {
            app.draw(in: frame, context)
            guard isRunning(app) else { continue }
            UIColor.white.withAlphaComponent(0.9).setFill()
            UIBezierPath(ovalIn: CGRect(x: frame.midX - 2, y: frame.maxY + 5, width: 4, height: 4)).fill()
        }
    }

    private func drawLevel(_ symbol: String, _ value: Int) {
        let frame = CGRect(x: Self.size.width - 300, y: 50, width: 280, height: 58)
        UIColor(white: 0.12, alpha: 0.86).setFill()
        UIBezierPath(roundedRect: frame, cornerRadius: 22).fill()
        Self.symbol(symbol, size: 18, weight: .medium, color: .white, center: CGPoint(x: frame.minX + 32, y: frame.midY))
        let track = CGRect(x: frame.minX + 60, y: frame.midY - 3, width: 196, height: 6)
        UIColor.white.withAlphaComponent(0.25).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: 3).fill()
        UIColor.white.setFill()
        UIBezierPath(roundedRect: CGRect(x: track.minX, y: track.minY, width: track.width * CGFloat(value) / 100, height: 6), cornerRadius: 3).fill()
    }

    private func draw(_ window: Window, isFront: Bool, _ context: CGContext) {
        let frame = window.frame
        let path = UIBezierPath(roundedRect: frame, cornerRadius: 18)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: isFront ? 22 : 10), blur: isFront ? 54 : 26, color: UIColor.black.withAlphaComponent(isFront ? 0.5 : 0.32).cgColor)
        (window.app == .terminal ? UIColor(rgb: 0x101216) : paper).setFill()
        path.fill()
        context.restoreGState()

        context.saveGState()
        path.addClip()
        switch window.app {
        case .files: drawFiles(frame, context)
        case .notes: drawNotes(frame, context)
        case .music: drawMusic(frame, context)
        case .terminal: drawTerminal(frame)
        }
        for (index, color) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            (isFront ? UIColor(rgb: color) : UIColor(white: 0.5, alpha: 0.5)).setFill()
            UIBezierPath(ovalIn: CGRect(x: frame.minX + 16 + CGFloat(index) * 21, y: frame.minY + 16, width: 13, height: 13)).fill()
        }
        context.restoreGState()
        UIColor.white.withAlphaComponent(isDark ? 0.14 : 0.5).setStroke()
        path.stroke()
    }

    private func drawFiles(_ frame: CGRect, _ context: CGContext) {
        let side = CGRect(x: frame.minX, y: frame.minY, width: 170, height: frame.height)
        ink.withAlphaComponent(0.06).setFill()
        context.fill(side)
        for (index, item) in [("house", "Home"), ("menubar.dock.rectangle", "Desktop"), ("doc", "Documents"), ("arrow.down.circle", "Downloads")].enumerated() {
            let y = frame.minY + 66 + CGFloat(index) * 36
            Self.symbol(item.0, size: 15, weight: .medium, color: UIColor(rgb: 0x3B8CFF), center: CGPoint(x: side.minX + 30, y: y + 9))
            Self.text(item.1, size: 15, weight: .regular, color: ink, at: CGPoint(x: side.minX + 50, y: y))
        }
        Self.text("Home", size: 16, weight: .bold, color: ink, at: CGPoint(x: side.maxX + 24, y: frame.minY + 14))
        let names = ["Desktop", "Documents", "Downloads", "Pictures"]
        let columns = max(Int((frame.width - 190) / 124), 1)
        for (index, name) in names.enumerated() {
            let middle = CGPoint(x: side.maxX + 78 + CGFloat(index % columns) * 124, y: frame.minY + 118 + CGFloat(index / columns) * 128)
            Self.symbol("folder.fill", size: 58, weight: .regular, color: UIColor(rgb: 0x4DA8FF), center: middle)
            Self.text(name, size: 14, weight: .medium, color: ink, at: CGPoint(x: middle.x, y: middle.y + 38), centered: true)
        }
    }

    private func drawNotes(_ frame: CGRect, _ context: CGContext) {
        let list = CGRect(x: frame.minX, y: frame.minY, width: 220, height: frame.height)
        ink.withAlphaComponent(0.05).setFill()
        context.fill(list)
        let first = String(note.prefix { $0 != "\n" }.prefix(22))
        for (index, item) in [(first.isEmpty ? "New note" : first, "Now"), ("Slides", "Yesterday"), ("Recipes", "Monday")].enumerated() {
            let row = CGRect(x: list.minX + 12, y: list.minY + 58 + CGFloat(index) * 66, width: 196, height: 58)
            if index == 0 {
                UIColor(rgb: 0xF5B52E).withAlphaComponent(isDark ? 0.32 : 0.42).setFill()
                UIBezierPath(roundedRect: row, cornerRadius: 12).fill()
            }
            Self.text(item.0, size: 15, weight: .semibold, color: ink, at: CGPoint(x: row.minX + 14, y: row.minY + 9))
            Self.text(item.1, size: 13, weight: .regular, color: faint, at: CGPoint(x: row.minX + 14, y: row.minY + 31))
        }
        let page = CGRect(x: list.maxX + 30, y: frame.minY + 58, width: frame.width - 270, height: frame.height - 74)
        context.saveGState()
        context.clip(to: page)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 6
        let text = NSMutableAttributedString(string: note + (front == .notes ? "|" : ""), attributes: [
            .font: UIFont.systemFont(ofSize: 18), .foregroundColor: ink, .paragraphStyle: style
        ])
        text.addAttribute(.font, value: UIFont.systemFont(ofSize: 28, weight: .bold), range: (note as NSString).lineRange(for: NSRange(location: 0, length: 0)))
        if front == .notes { text.addAttribute(.foregroundColor, value: UIColor(rgb: 0xF5B52E), range: NSRange(location: text.length - 1, length: 1)) }
        let height = text.boundingRect(with: CGSize(width: page.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil).height
        // Follows the typing once the page is full, unless it was scrolled back.
        let hidden = max(height - page.height, 0)
        text.draw(with: CGRect(x: page.minX, y: page.minY - max(hidden - noteScroll, 0), width: page.width, height: height + 40), options: .usesLineFragmentOrigin, context: nil)
        context.restoreGState()
    }

    private func drawMusic(_ frame: CGRect, _ context: CGContext) {
        let song = Self.songs[song]
        let colors = song.colors.map { UIColor(rgb: $0) }
        context.fillGradient([colors[2].mixed(with: paper, 0.55), paper], in: frame)
        let side = min(frame.width - 100, frame.height - 250)
        let art = CGRect(x: frame.midX - side / 2, y: frame.minY + 58, width: side, height: side)
        context.saveGState()
        UIBezierPath(roundedRect: art, cornerRadius: 20).addClip()
        context.fillGradient(colors, in: art)
        for ring in 0..<5 {
            UIColor.white.withAlphaComponent(0.10).setFill()
            let radius = side * (0.62 - CGFloat(ring) * 0.11)
            UIBezierPath(ovalIn: CGRect(x: art.maxX - side * 0.3 - radius, y: art.maxY - side * 0.22 - radius, width: radius * 2, height: radius * 2)).fill()
        }
        context.restoreGState()
        Self.text(song.title, size: 22, weight: .bold, color: ink, at: CGPoint(x: frame.midX, y: art.maxY + 20), centered: true)
        Self.text(song.artist, size: 16, weight: .regular, color: faint, at: CGPoint(x: frame.midX, y: art.maxY + 50), centered: true)
        let track = CGRect(x: frame.minX + 40, y: frame.maxY - 100, width: frame.width - 80, height: 5)
        ink.withAlphaComponent(0.18).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: 2.5).fill()
        ink.withAlphaComponent(0.8).setFill()
        UIBezierPath(roundedRect: CGRect(x: track.minX, y: track.minY, width: track.width * CGFloat(played) / CGFloat(song.seconds), height: 5), cornerRadius: 2.5).fill()
        for (index, name) in ["backward.fill", isPlaying ? "pause.fill" : "play.fill", "forward.fill"].enumerated() {
            Self.symbol(name, size: index == 1 ? 32 : 22, weight: .regular, color: ink, center: CGPoint(x: frame.midX + CGFloat(index - 1) * 84, y: frame.maxY - 48))
        }
    }

    private func drawTerminal(_ frame: CGRect) {
        Self.text("sample — zsh", size: 14, weight: .semibold, color: UIColor(white: 0.75, alpha: 1), at: CGPoint(x: frame.midX, y: frame.minY + 14), centered: true)
        let rows = max(Int((frame.height - 70) / 22), 1)
        let lines = (log + typed + (front == .terminal ? "▌" : "")).components(separatedBy: "\n").suffix(rows)
        for (index, line) in lines.enumerated() {
            (line as NSString).draw(at: CGPoint(x: frame.minX + 20, y: frame.minY + 52 + CGFloat(index) * 22), withAttributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 15, weight: .regular), .foregroundColor: UIColor(rgb: 0xB9F5C8)
            ])
        }
    }

    // MARK: - Pieces

    @discardableResult
    static func text(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor, at point: CGPoint, centered: Bool = false, endsThere: Bool = false) -> CGFloat {
        let text = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
        let width = text.size().width
        text.draw(at: CGPoint(x: point.x - (centered ? width / 2 : endsThere ? width : 0), y: point.y))
        return width
    }

    static func symbol(_ name: String, size: CGFloat, weight: UIImage.SymbolWeight, color: UIColor, center: CGPoint) {
        let look = UIImage.SymbolConfiguration(pointSize: size, weight: weight)
        guard let image = UIImage(systemName: name, withConfiguration: look)?.withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        image.draw(at: CGPoint(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2))
    }

    static func glow(isDark: Bool) -> [Int] {
        isDark
            ? [0x1B1F5E, 0x34267E, 0x4A2C8C, 0x5B2F86, 0x6A2F8F, 0xA8437F, 0xD9665F, 0xE58A54]
            : [0x5FA8E8, 0x7FB9EE, 0xA5C9F0, 0xC5D3F0, 0xF0B8A8, 0xF5C7A0, 0xF7D3A5, 0xF9DDB0]
    }

    /// Long, soft hills under a glowing sky.
    static func wallpaper(isDark: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext, area = CGRect(origin: .zero, size: size)
            let sky = isDark ? [0x0E1240, 0x3A2380, 0x9A3D86, 0xF08A5D] : [0x4E9BE6, 0x9CC8F2, 0xF6D9C4, 0xFBC58F]
            context.fillGradient(sky.map { UIColor(rgb: $0) }, in: area)
            let sun = CGPoint(x: size.width * 0.66, y: size.height * 0.6)
            let shine = [UIColor.white.withAlphaComponent(isDark ? 0.55 : 0.85).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shine as CFArray, locations: [0, 1]) {
                context.drawRadialGradient(gradient, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 420, options: [])
            }
            let hills = isDark ? [0x7A3383, 0x552A7C, 0x36206A, 0x1C1650, 0x0C0D33] : [0xE79C8F, 0xB98BB8, 0x7F86C9, 0x4F78BF, 0x2C5C9E]
            for (index, color) in hills.enumerated() {
                let depth = CGFloat(index), base = size.height * (0.60 + depth * 0.082)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: CGFloat(0), through: size.width, by: 6) {
                    let t = x / size.width * .pi
                    let y = base - sin(t * (1.3 + depth * 0.35) + depth * 1.7) * (58 - depth * 5) - sin(t * (3.1 + depth * 0.4) + depth) * 16
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.close()
                context.saveGState()
                path.addClip()
                let hill = UIColor(rgb: color)
                context.fillGradient([hill.mixed(with: .white, isDark ? 0.10 : 0.22), hill], in: CGRect(x: 0, y: base - 80, width: size.width, height: size.height - base + 80))
                context.restoreGState()
            }
        }
    }

    static let arrow: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: CGSize(width: 18, height: 24), format: format).image { _ in
            let path = UIBezierPath()
            let points: [(CGFloat, CGFloat)] = [(2, 2), (2, 18.5), (6, 14.8), (8.7, 21), (11.6, 19.7), (9, 13.8), (14.4, 13.6)]
            for (index, point) in points.enumerated() {
                let place = CGPoint(x: point.0, y: point.1)
                if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
            }
            path.close()
            path.lineJoinStyle = .round
            path.lineWidth = 2.4
            UIColor.white.setStroke()
            path.stroke()
            UIColor.black.setFill()
            path.fill()
        }
    }()
}

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    func mixed(with other: UIColor, _ amount: CGFloat) -> UIColor {
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), b = a
        getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        other.getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        return UIColor(red: a.0 + (b.0 - a.0) * amount, green: a.1 + (b.1 - a.1) * amount, blue: a.2 + (b.2 - a.2) * amount, alpha: 1)
    }
}

private extension CGContext {
    /// Top to bottom.
    func fillGradient(_ colors: [UIColor], in area: CGRect) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
        saveGState()
        clip(to: area)
        drawLinearGradient(gradient, start: CGPoint(x: area.midX, y: area.minY), end: CGPoint(x: area.midX, y: area.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        restoreGState()
    }
}
