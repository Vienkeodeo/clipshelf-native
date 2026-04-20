import AppKit
import Combine
import CryptoKit
import Foundation
import ServiceManagement

enum ClipStoreError: LocalizedError {
    case invalidImageData

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Dữ liệu ảnh không đúng định dạng."
        }
    }
}

@MainActor
final class ClipStore: ObservableObject {
    private enum DefaultsKey {
        static let clipboardMonitoringEnabled = "settings.clipboardMonitoringEnabled"
        static let screenshotMonitoringEnabled = "settings.screenshotMonitoringEnabled"
        static let confirmBeforeClearing = "settings.confirmBeforeClearing"
        static let screenshotFolderPath = "settings.screenshotFolderPath"
    }

    @Published private(set) var entries: [ClipEntry] = []
    @Published var searchQuery = ""
    @Published var selectedFilter: ClipFilter = .all
    @Published var draftTitle = ""
    @Published var draftText = ""
    @Published var lastErrorMessage = ""
    @Published var clipboardMonitoringEnabled = true {
        didSet {
            UserDefaults.standard.set(clipboardMonitoringEnabled, forKey: DefaultsKey.clipboardMonitoringEnabled)
        }
    }
    @Published var screenshotMonitoringEnabled = true {
        didSet {
            UserDefaults.standard.set(screenshotMonitoringEnabled, forKey: DefaultsKey.screenshotMonitoringEnabled)
        }
    }
    @Published var confirmBeforeClearing = true {
        didSet {
            UserDefaults.standard.set(confirmBeforeClearing, forKey: DefaultsKey.confirmBeforeClearing)
        }
    }
    @Published var launchAtLoginEnabled = false
    @Published var screenshotFolderPath = "" {
        didSet {
            UserDefaults.standard.set(screenshotFolderPath, forKey: DefaultsKey.screenshotFolderPath)
            if let url = screenshotFolderURL {
                seedKnownScreenshots(in: url)
            }
        }
    }
    @Published private(set) var trashEntries: [ClipEntry] = []
    @Published private(set) var lastDeletedEntryTitle = ""

    private let clipboard = NSPasteboard.general
    private var clipboardChangeCount: Int
    private var timer: Timer?

    private let fileManager = FileManager.default
    private let storageDirectory: URL
    private let imagesDirectory: URL
    private let entriesURL: URL
    private let desktopDirectory: URL
    private var knownScreenshotPaths: Set<String> = []
    private var lastDeletedEntryIDs: [UUID] = []
    private var isInitializing = true

    init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        storageDirectory = appSupport.appendingPathComponent("ClipShelfNative", isDirectory: true)
        imagesDirectory = storageDirectory.appendingPathComponent("Images", isDirectory: true)
        entriesURL = storageDirectory.appendingPathComponent("entries.json")
        desktopDirectory = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        clipboardChangeCount = clipboard.changeCount
        clipboardMonitoringEnabled = UserDefaults.standard.object(forKey: DefaultsKey.clipboardMonitoringEnabled) as? Bool ?? true
        screenshotMonitoringEnabled = UserDefaults.standard.object(forKey: DefaultsKey.screenshotMonitoringEnabled) as? Bool ?? true
        confirmBeforeClearing = UserDefaults.standard.object(forKey: DefaultsKey.confirmBeforeClearing) as? Bool ?? true
        screenshotFolderPath = UserDefaults.standard.string(forKey: DefaultsKey.screenshotFolderPath) ?? ""
        launchAtLoginEnabled = Self.currentLaunchAtLoginState()

        do {
            try prepareStorage()
            try loadEntries()
            seedKnownScreenshots(in: screenshotFolderURL ?? desktopDirectory)
        } catch {
            lastErrorMessage = error.localizedDescription
        }

        startClipboardMonitor()
        isInitializing = false
    }

    var filteredEntries: [ClipEntry] {
        entries.filter { entry in
            guard entry.deletedAt == nil else { return false }
            let matchesFilter = selectedFilter == .all || entry.type == selectedFilter.entryType
            let haystack = "\(entry.title) \(entry.text)".localizedLowercase
            let matchesQuery = searchQuery.isEmpty || haystack.contains(searchQuery.localizedLowercase)
            return matchesFilter && matchesQuery
        }
    }

    var activeEntries: [ClipEntry] {
        entries.filter { $0.deletedAt == nil }
    }

    var totalCount: Int { activeEntries.count }
    var textCount: Int { activeEntries.filter { $0.type == .text }.count }
    var imageCount: Int { activeEntries.filter { $0.type == .image }.count }
    var screenshotCount: Int { activeEntries.filter { $0.type == .screenshot }.count }
    var canUndoDelete: Bool { !lastDeletedEntryIDs.isEmpty }
    var screenshotFolderURL: URL? {
        let trimmed = screenshotFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(fileURLWithPath: trimmed, isDirectory: true)
    }
    var recentEntriesForQuickPaste: [ClipEntry] {
        Array(activeEntries.prefix(8))
    }

    func saveDraft() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        addTextEntry(trimmed, title: draftTitle.trimmingCharacters(in: .whitespacesAndNewlines), source: "manual")
        draftTitle = ""
        draftText = ""
    }

    func clearAll() {
        for entry in entries {
            if let imageURL = imageURL(for: entry) {
                try? fileManager.removeItem(at: imageURL)
            }
        }
        entries.removeAll()
        trashEntries.removeAll()
        lastDeletedEntryIDs.removeAll()
        persistEntries()
    }

    func delete(_ entry: ClipEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].deletedAt = .now
        trashEntries.insert(entries[index], at: 0)
        lastDeletedEntryIDs = [entry.id]
        lastDeletedEntryTitle = entry.title
        persistEntries()
    }

    func restoreLastDeleted() {
        guard !lastDeletedEntryIDs.isEmpty else { return }
        for id in lastDeletedEntryIDs {
            if let index = entries.firstIndex(where: { $0.id == id }) {
                entries[index].deletedAt = nil
            }
        }
        rebuildTrashEntries()
        lastDeletedEntryIDs.removeAll()
        lastDeletedEntryTitle = ""
        persistEntries()
    }

    func restoreFromTrash(_ entry: ClipEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].deletedAt = nil
        rebuildTrashEntries()
        persistEntries()
    }

    func permanentlyDelete(_ entry: ClipEntry) {
        if let imageURL = imageURL(for: entry) {
            try? fileManager.removeItem(at: imageURL)
        }
        entries.removeAll { $0.id == entry.id }
        rebuildTrashEntries()
        persistEntries()
    }

    func emptyTrash() {
        for entry in trashEntries {
            if let imageURL = imageURL(for: entry) {
                try? fileManager.removeItem(at: imageURL)
            }
        }
        entries.removeAll { $0.deletedAt != nil }
        rebuildTrashEntries()
        persistEntries()
    }

    func copy(_ entry: ClipEntry) {
        clipboard.clearContents()

        if let imageURL = imageURL(for: entry), let image = NSImage(contentsOf: imageURL) {
            clipboard.writeObjects([image])
            clipboardChangeCount = clipboard.changeCount
            return
        }

        clipboard.setString(entry.text, forType: .string)
        clipboardChangeCount = clipboard.changeCount
    }

    func quickPaste(_ entry: ClipEntry) {
        copy(entry)

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = [
            "-e",
            "tell application \"System Events\" to keystroke \"v\" using command down"
        ]

        do {
            try task.run()
        } catch {
            lastErrorMessage = "Không thể dán nhanh. Hãy cấp quyền Accessibility cho ClipShelf nếu cần."
        }
    }

    func reveal(_ entry: ClipEntry) {
        guard let imageURL = imageURL(for: entry) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([imageURL])
    }

    func captureInteractiveScreenshot() {
        let tempURL = storageDirectory.appendingPathComponent("capture-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", tempURL.path]

        do {
            try process.run()
            process.waitUntilExit()

            guard fileManager.fileExists(atPath: tempURL.path) else { return }
            let meta = currentSourceMetadata()
            try addImageEntry(from: tempURL, type: .screenshot, title: "Ảnh chụp \(Self.timestampFormatter.string(from: .now))", source: "screencapture", sourceAppName: meta.name, sourceBundleID: meta.bundleID)
            try? fileManager.removeItem(at: tempURL)
        } catch {
            lastErrorMessage = "Không thể chụp màn hình: \(error.localizedDescription)"
        }
    }

    func importImage(from url: URL) {
        do {
            let meta = currentSourceMetadata()
            try addImageEntry(from: url, type: .image, title: url.deletingPathExtension().lastPathComponent, source: "import", sourceAppName: meta.name, sourceBundleID: meta.bundleID)
        } catch {
            lastErrorMessage = "Không thể lưu ảnh: \(error.localizedDescription)"
        }
    }

    func importImageData(_ data: Data, title: String = "Ảnh kéo thả") {
        do {
            let meta = currentSourceMetadata()
            try addImageDataEntry(data, type: .image, title: title, source: "drop-image", sourceAppName: meta.name, sourceBundleID: meta.bundleID)
        } catch {
            lastErrorMessage = "Không thể lưu ảnh kéo thả: \(error.localizedDescription)"
        }
    }

    func chooseImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP, .tiff]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true

        if panel.runModal() == .OK {
            for url in panel.urls {
                importImage(from: url)
            }
        }
    }

    func chooseScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = screenshotFolderURL ?? desktopDirectory

        if panel.runModal() == .OK, let url = panel.url {
            screenshotFolderPath = url.path
        }
    }

    func resetScreenshotFolderToDesktop() {
        screenshotFolderPath = ""
        seedKnownScreenshots(in: desktopDirectory)
    }

    func openMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if let window = NSApp.windows.first(where: { !$0.isMiniaturized }) {
            window.makeKeyAndOrderFront(nil)
            return
        }

        NotificationCenter.default.post(name: .openMainWindow, object: nil)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isInitializing else { return }

        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginEnabled = Self.currentLaunchAtLoginState()
        } catch {
            launchAtLoginEnabled = Self.currentLaunchAtLoginState()
            lastErrorMessage = "Không thể đổi thiết lập mở cùng macOS: \(error.localizedDescription)"
        }
    }

    private func startClipboardMonitor() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollSources()
            }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func pollSources() {
        if clipboardMonitoringEnabled {
            pollClipboard()
        }

        if screenshotMonitoringEnabled {
            pollDesktopScreenshots()
        }
    }

    private func pollClipboard() {
        guard clipboard.changeCount != clipboardChangeCount else { return }
        clipboardChangeCount = clipboard.changeCount

        if let string = clipboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty {
            addTextEntry(string, title: "", source: "clipboard")
            return
        }

        if let image = NSImage(pasteboard: clipboard), let data = image.pngData {
            do {
                let meta = currentSourceMetadata()
                try addImageDataEntry(data, type: .image, title: "Ảnh clipboard \(Self.timestampFormatter.string(from: .now))", source: "clipboard-image", sourceAppName: meta.name, sourceBundleID: meta.bundleID)
            } catch {
                lastErrorMessage = "Không thể lưu ảnh từ clipboard: \(error.localizedDescription)"
            }
        }
    }

    private func seedKnownScreenshots(in directory: URL) {
        knownScreenshotPaths = Set(listScreenshotCandidates(in: directory).map(\.path))
    }

    private func pollDesktopScreenshots() {
        let watchedFolder = screenshotFolderURL ?? desktopDirectory
        let candidates = listScreenshotCandidates(in: watchedFolder)

        for url in candidates {
            let path = url.path
            if knownScreenshotPaths.contains(path) {
                continue
            }

            do {
                let meta = currentSourceMetadata()
                try addImageEntry(
                    from: url,
                    type: .screenshot,
                    title: url.deletingPathExtension().lastPathComponent,
                    source: "desktop-screenshot",
                    sourceAppName: meta.name,
                    sourceBundleID: meta.bundleID
                )
                knownScreenshotPaths.insert(path)
            } catch {
                // Screenshots may be observed before macOS finishes writing the file.
                // Ignore transient or malformed files in the background path.
                if !Self.isTransientScreenshotWriteError(for: url) {
                    knownScreenshotPaths.insert(path)
                }
            }
        }
    }

    private func listScreenshotCandidates(in directory: URL) -> [URL] {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return contents
            .filter { url in
                let fileName = url.deletingPathExtension().lastPathComponent
                let ext = url.pathExtension.lowercased()
                guard ["png", "jpg", "jpeg", "webp"].contains(ext) else { return false }
                return Self.isScreenshotLikeFileName(fileName)
            }
            .sorted { lhs, rhs in
                let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lhsDate < rhsDate
            }
    }

    private func addTextEntry(_ text: String, title: String, source: String) {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }

        let fingerprint = hash("\(source)|text|\(normalized)")
        guard activeEntries.first?.fingerprint != fingerprint else { return }
        let meta = currentSourceMetadata()

        let entry = ClipEntry(
            type: .text,
            title: title.isEmpty ? buildTitle(from: normalized) : title,
            text: normalized,
            fingerprint: fingerprint,
            sourceAppName: meta.name,
            sourceBundleID: meta.bundleID
        )
        entries.insert(entry, at: 0)
        persistEntries()
    }

    private func addImageEntry(from sourceURL: URL, type: ClipEntryType, title: String, source: String, sourceAppName: String? = nil, sourceBundleID: String? = nil) throws {
        let data = try Data(contentsOf: sourceURL)
        try addImageDataEntry(data, type: type, title: title, source: source, sourceAppName: sourceAppName, sourceBundleID: sourceBundleID)
    }

    private func addImageDataEntry(_ data: Data, type: ClipEntryType, title: String, source: String, sourceAppName: String? = nil, sourceBundleID: String? = nil) throws {
        guard NSImage(data: data) != nil else {
            throw ClipStoreError.invalidImageData
        }

        let fingerprint = hash("\(source)|\(type.rawValue)|\(data.base64EncodedString())")
        guard activeEntries.first?.fingerprint != fingerprint else { return }

        let fileName = "\(UUID().uuidString).png"
        let destination = imagesDirectory.appendingPathComponent(fileName)
        try data.write(to: destination, options: .atomic)

        let entry = ClipEntry(
            type: type,
            title: title,
            imageFileName: fileName,
            fingerprint: fingerprint,
            sourceAppName: sourceAppName,
            sourceBundleID: sourceBundleID
        )
        entries.insert(entry, at: 0)
        persistEntries()
    }

    private func imageURL(for entry: ClipEntry) -> URL? {
        guard let imageFileName = entry.imageFileName else { return nil }
        return imagesDirectory.appendingPathComponent(imageFileName)
    }

    private func prepareStorage() throws {
        try fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
    }

    private func loadEntries() throws {
        guard fileManager.fileExists(atPath: entriesURL.path) else {
            entries = []
            return
        }

        let data = try Data(contentsOf: entriesURL)

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = try decoder.decode([ClipEntry].self, from: data)
            rebuildTrashEntries()
        } catch {
            let backupURL = storageDirectory.appendingPathComponent("entries-corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? data.write(to: backupURL, options: .atomic)
            entries = []
            trashEntries = []
            lastErrorMessage = "Dữ liệu cũ không đọc được. App đã tạo bản sao lưu và khởi động với kho trống."
        }
    }

    private func persistEntries() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(entries)
            try data.write(to: entriesURL, options: .atomic)
        } catch {
            lastErrorMessage = "Không thể ghi dữ liệu: \(error.localizedDescription)"
        }
    }

    private func hash(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func buildTitle(from text: String) -> String {
        String(text.split(separator: "\n").first ?? "Ghi chú").prefix(56).description
    }

    static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "HH:mm dd/MM/yyyy"
        return formatter
    }()

    private static func isScreenshotLikeFileName(_ name: String) -> Bool {
        let lowered = name.localizedLowercase
        return lowered.hasPrefix("screenshot")
            || lowered.hasPrefix("screen shot")
            || lowered.hasPrefix("ảnh chụp màn hình")
    }

    private static func isTransientScreenshotWriteError(for url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let modifiedAt = values?.contentModificationDate ?? .distantPast
        let age = Date().timeIntervalSince(modifiedAt)
        let fileSize = values?.fileSize ?? 0
        return age < 6 || fileSize < 128
    }

    private func rebuildTrashEntries() {
        trashEntries = entries
            .filter { $0.deletedAt != nil }
            .sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    private func currentSourceMetadata() -> (name: String?, bundleID: String?) {
        let app = NSWorkspace.shared.frontmostApplication
        return (app?.localizedName, app?.bundleIdentifier)
    }

    private static func currentLaunchAtLoginState() -> Bool {
        SMAppService.mainApp.status == .enabled
    }
}

enum ClipFilter: String, CaseIterable, Identifiable {
    case all
    case text
    case image
    case screenshot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Tất cả"
        case .text: "Văn bản"
        case .image: "Ảnh"
        case .screenshot: "Ảnh màn hình"
        }
    }

    var entryType: ClipEntryType? {
        switch self {
        case .all: nil
        case .text: .text
        case .image: .image
        case .screenshot: .screenshot
        }
    }
}

private extension NSImage {
    var pngData: Data? {
        guard
            let tiffData = tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiffData)
        else {
            return nil
        }

        return bitmap.representation(using: .png, properties: [:])
    }
}

extension Notification.Name {
    static let openMainWindow = Notification.Name("ClipShelfNative.openMainWindow")
}
