import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var store: ClipStore
    @Environment(\.openWindow) private var openWindow
    @AppStorage("settings.appearanceMode") private var appearanceModeRaw = AppearanceMode.system.rawValue
    @State private var isDropTargeted = false
    @State private var showClearConfirmation = false
    @State private var activeSheet: ActiveSheet?

    private let columns = [
        GridItem(.adaptive(minimum: 280, maximum: 340), spacing: 18)
    ]

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 320, idealWidth: 350, maxWidth: 380)

            mainContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [Palette.baseTop, Palette.baseBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
        .onDrop(of: [UTType.fileURL.identifier, UTType.image.identifier], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay {
            if isDropTargeted {
                DropOverlay()
                    .padding(22)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if store.canUndoDelete {
                UndoToast(title: store.lastDeletedEntryTitle) {
                    store.restoreLastDeleted()
                }
                .padding(24)
            }
        }
        .alert("Thông báo", isPresented: Binding(get: { !store.lastErrorMessage.isEmpty }, set: { _ in
            store.lastErrorMessage = ""
        })) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(store.lastErrorMessage)
        }
        .confirmationDialog("Xóa toàn bộ dữ liệu đã lưu?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button("Xóa toàn bộ", role: .destructive) {
                store.clearAll()
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Toàn bộ mục đã lưu và ảnh liên quan sẽ bị xóa khỏi máy.")
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                SettingsSheet(store: store, appearanceModeRaw: $appearanceModeRaw)
            case .trash:
                TrashSheet(store: store)
            case .preview(let entry):
                PreviewSheet(entry: entry, store: store)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMainWindow)) { _ in
            openWindow(id: "main")
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil)
                    else { return }
                    Task { @MainActor in
                        store.importImage(from: url)
                    }
                }
                continue
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        store.importImageData(data)
                    }
                }
            }
        }

        return handled
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionCard {
                    Text("Kho lưu cá nhân")
                        .font(.caption.weight(.bold))
                        .kerning(2)
                        .foregroundStyle(Palette.mutedText)
                        .textCase(.uppercase)
                    Text("ClipShelf")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.primaryText)
                    Text("Lưu clipboard, ảnh và ảnh chụp màn hình ngay trên máy.")
                        .foregroundStyle(Palette.mutedText)
                        .lineSpacing(3)
                }

                sectionCard {
                    sectionTitle("Tác vụ")

                    Button("Chụp màn hình") {
                        store.captureInteractiveScreenshot()
                    }
                    .buttonStyle(HeroButtonStyle())

                    Button("Nhập ảnh từ file") {
                        store.chooseImageFile()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                sectionCard {
                    HStack {
                        sectionTitle("Ghi chú nhanh")
                        Spacer()
                        Text("Tự đặt tiêu đề")
                            .font(.caption)
                            .foregroundStyle(Palette.mutedText)
                    }

                    fieldLabel("Tiêu đề")
                    TextField("Nhập tiêu đề ngắn...", text: $store.draftTitle)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(inputBackground)

                    fieldLabel("Nội dung")
                    TextEditor(text: $store.draftText)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 150)
                        .padding(10)
                        .background(inputBackground)

                    Button("Lưu ghi chú") {
                        store.saveDraft()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                sectionCard {
                    sectionTitle("Nơi lưu dữ liệu")
                    Text("~/Library/Application Support/ClipShelfNative")
                        .font(.footnote.monospaced())
                        .foregroundStyle(Palette.mutedText)
                        .textSelection(.enabled)
                }
            }
            .padding(6)
        }
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            topBar

            HStack(spacing: 16) {
                statCard(title: "Tổng mục", value: store.totalCount, tint: Palette.metricBlue)
                statCard(title: "Văn bản", value: store.textCount, tint: Palette.metricOrange)
                statCard(title: "Ảnh", value: store.imageCount, tint: Palette.metricGreen)
                statCard(title: "Ảnh màn hình", value: store.screenshotCount, tint: Palette.metricPurple)
            }

            if store.filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray.fill")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                    Text("Chưa có dữ liệu")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Copy văn bản, copy ảnh hoặc chụp màn hình để app tự lưu vào đây.")
                        .foregroundStyle(Palette.mutedText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(panelBackground)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(store.filteredEntries) { entry in
                            EntryCard(entry: entry, store: store) {
                                activeSheet = .preview(entry)
                            }
                        }
                    }
                    .padding(.bottom, 18)
                }
            }
        }
        .padding(6)
    }

    private var topBar: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Clipboard Timeline")
                    .font(.caption.weight(.bold))
                    .kerning(2)
                    .foregroundStyle(Palette.mutedText)
                    .textCase(.uppercase)
                Text("Kho lưu trữ native macOS")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.primaryText)
                Text("Mọi thứ bạn copy được gom lại thành một timeline gọn.")
                    .foregroundStyle(Palette.mutedText)
            }

            Spacer()

            VStack(spacing: 12) {
                TextField("Tìm theo tiêu đề hoặc nội dung...", text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(width: 340)
                    .background(inputBackground)

                HStack(spacing: 10) {
                    Picker("Bộ lọc", selection: $store.selectedFilter) {
                        ForEach(ClipFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 180)
                    .tint(Palette.primaryText)

                    Button("Xóa toàn bộ") {
                        triggerClearAll()
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button {
                        activeSheet = .trash
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button {
                        activeSheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .background(panelBackground)
    }

    private func statCard(title: String, value: Int, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Circle()
                .fill(tint.opacity(0.9))
                .frame(width: 10, height: 10)
            Text(title)
                .foregroundStyle(Palette.mutedText)
            Text("\(value)")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(panelBackground)
    }

    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(20)
            .background(panelBackground)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Palette.primaryText)
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.mutedText)
            .textCase(.uppercase)
    }

    private var inputBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Palette.input)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
    }

    private var panelBackground: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Palette.panel)
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.10), radius: 10, x: 0, y: 4)
    }

    private func triggerClearAll() {
        if store.confirmBeforeClearing {
            showClearConfirmation = true
        } else {
            store.clearAll()
        }
    }
}

private enum ActiveSheet: Identifiable {
    case settings
    case trash
    case preview(ClipEntry)

    var id: String {
        switch self {
        case .settings:
            return "settings"
        case .trash:
            return "trash"
        case .preview(let entry):
            return "preview-\(entry.id.uuidString)"
        }
    }
}

private struct EntryCard: View {
    let entry: ClipEntry
    @ObservedObject var store: ClipStore
    let onPreview: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.type.label.uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.accent)
                    Text(entry.title)
                        .font(.headline)
                        .foregroundStyle(Palette.primaryText)
                }
                Spacer()
                Text(ContentView.dateTimeFormatter.string(from: entry.createdAt))
                    .font(.caption)
                    .foregroundStyle(Palette.mutedText)
            }

            if let fileName = entry.imageFileName {
                let imageURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                    .appendingPathComponent("ClipShelfNative/Images")
                    .appendingPathComponent(fileName)

                if let image = NSImage(contentsOf: imageURL) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Palette.stroke, lineWidth: 1)
                        )
                        .onTapGesture(perform: onPreview)
                } else {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Palette.input)
                        .frame(height: 180)
                }
            } else {
                Text(entry.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Palette.primaryText)
                    .lineSpacing(4)
                    .onTapGesture(perform: onPreview)
            }

            HStack {
                Button("Chép lại") {
                    store.copy(entry)
                }
                .buttonStyle(SecondaryButtonStyle())

                if entry.imageFileName != nil {
                    Button("Mở file") {
                        store.reveal(entry)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                Spacer()

                Button("Xóa", role: .destructive) {
                    store.delete(entry)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(Palette.card)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.10), radius: 10, x: 0, y: 4)
    }
}

private struct DropOverlay: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(.black.opacity(0.36))

            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Palette.accent, Color.white.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 2, dash: [10, 12])
                )

            VStack(spacing: 14) {
                    Image(systemName: "photo.stack.fill")
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(Palette.accent)
                Text("Thả ảnh ở bất kỳ đâu")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.primaryText)
                Text("ClipShelf sẽ tự nhận và lưu ảnh ngay khi bạn thả vào cửa sổ.")
                    .foregroundStyle(Palette.mutedText)
            }
            .padding(30)
        }
    }
}

private struct SettingsSheet: View {
    @ObservedObject var store: ClipStore
    @Binding var appearanceModeRaw: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cài đặt")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.primaryText)
                        Text("Những cấu hình cơ bản của ClipShelf.")
                            .foregroundStyle(Palette.mutedText)
                    }

                    Spacer()

                    Button("Đóng") {
                        dismiss()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                settingsGroup("Giao diện") {
                    Picker("Giao diện", selection: $appearanceModeRaw) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                settingsGroup("Hành vi") {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("Tự lưu clipboard", isOn: $store.clipboardMonitoringEnabled)
                        Toggle("Tự bắt screenshot", isOn: $store.screenshotMonitoringEnabled)
                        Toggle("Mở cùng macOS", isOn: Binding(
                            get: { store.launchAtLoginEnabled },
                            set: { store.setLaunchAtLogin($0) }
                        ))
                        Toggle("Xác nhận trước khi xóa toàn bộ", isOn: $store.confirmBeforeClearing)
                    }
                    .toggleStyle(.switch)
                    .foregroundStyle(Palette.primaryText)
                }

                settingsGroup("Thư mục screenshot") {
                    Text(store.screenshotFolderPath.isEmpty ? "Desktop (mặc định)" : store.screenshotFolderPath)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Palette.mutedText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Button("Chọn thư mục") {
                            store.chooseScreenshotFolder()
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Button("Dùng Desktop") {
                            store.resetScreenshotFolderToDesktop()
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
            .padding(24)
        }
        .frame(width: 540, height: 440)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Palette.panel)
                .ignoresSafeArea()
        )
    }

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.primaryText)
            content()
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Palette.stroke, lineWidth: 1)
                )
        )
    }
}

private struct PreviewSheet: View {
    let entry: ClipEntry
    @ObservedObject var store: ClipStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.primaryText)
                    if let sourceAppName = entry.sourceAppName {
                        Text("Nguồn: \(sourceAppName)")
                            .foregroundStyle(Palette.mutedText)
                    }
                }
                Spacer()
                Button("Đóng") {
                    dismiss()
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            if let fileName = entry.imageFileName {
                let imageURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                    .appendingPathComponent("ClipShelfNative/Images")
                    .appendingPathComponent(fileName)
                if let image = NSImage(contentsOf: imageURL) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 520)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                }
            } else {
                ScrollView {
                    Text(entry.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Palette.primaryText)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Button("Chép lại") {
                    store.copy(entry)
                }
                .buttonStyle(SecondaryButtonStyle())

                if entry.imageFileName != nil {
                    Button("Mở file") {
                        store.reveal(entry)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .padding(24)
        .frame(minWidth: 640, minHeight: 480)
        .background(Palette.panel.ignoresSafeArea())
    }
}

private struct TrashSheet: View {
    @ObservedObject var store: ClipStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Thùng rác")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.primaryText)
                Spacer()
                Button("Dọn sạch") {
                    store.emptyTrash()
                }
                .buttonStyle(SecondaryButtonStyle())
                Button("Đóng") {
                    dismiss()
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            if store.trashEntries.isEmpty {
                VStack(spacing: 8) {
                    Text("Thùng rác trống")
                        .foregroundStyle(Palette.primaryText)
                    Text("Các mục xóa sẽ xuất hiện ở đây để bạn khôi phục.")
                        .foregroundStyle(Palette.mutedText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(store.trashEntries) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title)
                                        .foregroundStyle(Palette.primaryText)
                                    Text(entry.deletedAt.map { ContentView.dateTimeFormatter.string(from: $0) } ?? "")
                                        .font(.caption)
                                        .foregroundStyle(Palette.mutedText)
                                }
                                Spacer()
                                Button("Khôi phục") {
                                    store.restoreFromTrash(entry)
                                }
                                .buttonStyle(SecondaryButtonStyle())
                                Button("Xóa hẳn") {
                                    store.permanentlyDelete(entry)
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Palette.card)
                            )
                        }
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 560, height: 420)
        .background(Palette.panel.ignoresSafeArea())
    }
}

private struct UndoToast: View {
    let title: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Đã chuyển vào thùng rác")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.mutedText)
                Text(title)
                    .foregroundStyle(Palette.primaryText)
            }
            Button("Hoàn tác", action: action)
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.card)
                .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)
        )
    }
}

private enum Palette {
    static let baseTop = adaptive(light: .init(red: 0.94, green: 0.95, blue: 0.98, alpha: 1), dark: .init(red: 0.05, green: 0.06, blue: 0.10, alpha: 1))
    static let baseBottom = adaptive(light: .init(red: 0.90, green: 0.92, blue: 0.97, alpha: 1), dark: .init(red: 0.10, green: 0.11, blue: 0.16, alpha: 1))
    static let panel = adaptive(light: .init(red: 0.98, green: 0.985, blue: 0.995, alpha: 0.96), dark: .init(red: 0.10, green: 0.12, blue: 0.18, alpha: 0.88))
    static let card = adaptive(light: .init(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98), dark: .init(red: 0.12, green: 0.14, blue: 0.21, alpha: 0.92))
    static let input = adaptive(light: .init(red: 0.94, green: 0.95, blue: 0.98, alpha: 1), dark: .init(red: 0.14, green: 0.16, blue: 0.24, alpha: 1))
    static let stroke = adaptive(light: .init(white: 0.0, alpha: 0.08), dark: .init(white: 1.0, alpha: 0.10))
    static let accent = adaptive(light: .init(red: 0.92, green: 0.43, blue: 0.22, alpha: 1), dark: .init(red: 0.97, green: 0.57, blue: 0.34, alpha: 1))
    static let primaryText = adaptive(light: .init(red: 0.13, green: 0.16, blue: 0.22, alpha: 1), dark: .init(white: 1.0, alpha: 0.96))
    static let mutedText = adaptive(light: .init(red: 0.38, green: 0.42, blue: 0.50, alpha: 1), dark: .init(white: 1.0, alpha: 0.62))
    static let metricBlue = adaptive(light: .init(red: 0.20, green: 0.46, blue: 0.94, alpha: 1), dark: .init(red: 0.37, green: 0.63, blue: 1.00, alpha: 1))
    static let metricOrange = adaptive(light: .init(red: 0.88, green: 0.47, blue: 0.18, alpha: 1), dark: .init(red: 0.98, green: 0.57, blue: 0.30, alpha: 1))
    static let metricGreen = adaptive(light: .init(red: 0.12, green: 0.62, blue: 0.42, alpha: 1), dark: .init(red: 0.33, green: 0.84, blue: 0.62, alpha: 1))
    static let metricPurple = adaptive(light: .init(red: 0.49, green: 0.34, blue: 0.90, alpha: 1), dark: .init(red: 0.69, green: 0.53, blue: 1.00, alpha: 1))

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Tự động"
        case .light: "Sáng"
        case .dark: "Tối"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private struct HeroButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .foregroundStyle(.black.opacity(0.86))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Palette.accent.opacity(configuration.isPressed ? 0.86 : 1),
                                Color(red: 1.0, green: 0.75, blue: 0.52).opacity(configuration.isPressed ? 0.86 : 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}

private struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Palette.primaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.input.opacity(configuration.isPressed ? 0.78 : 1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Palette.stroke, lineWidth: 1)
                    )
            )
    }
}

private extension ContentView {
    static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "HH:mm dd/MM/yyyy"
        return formatter
    }()
}
