import AppKit
import SwiftUI
import TFTDomain

@MainActor
public final class QuickCommandPalettePanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        becomesKeyOnlyIfNeeded = false
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }
}

@MainActor
public final class QuickCommandPaletteController {
    private let store: OverlayStateStore
    private var panel: QuickCommandPalettePanel?
    private var keyMonitor: Any?
    private let paletteModel = QuickPaletteModel()

    public init(store: OverlayStateStore) {
        self.store = store
    }

    public func setVisible(_ visible: Bool) {
        if visible { show() } else { hide() }
    }

    public func show() {
        let width: CGFloat = 580
        let height: CGFloat = 390
        let targetScreen = NSScreen.screens.first(where: { screen in
            if let gf = store.targetGameCocoaFrame {
                return screen.frame.intersects(gf)
            }
            return screen == NSScreen.main
        }) ?? NSScreen.main

        let frame = targetScreen?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1440, height: 900)
        let origin = NSPoint(
            x: frame.midX - width * 0.5,
            y: frame.minY + frame.height * 0.52 - height * 0.5
        )
        let rect = NSRect(origin: origin, size: NSSize(width: width, height: height))

        if panel == nil {
            let p = QuickCommandPalettePanel(contentRect: rect)
            p.contentView = NSHostingView(
                rootView: QuickCommandPaletteView(
                    store: store,
                    model: paletteModel,
                    onClose: { [weak self] in
                        self?.store.isQuickSearchVisible = false
                        self?.hide()
                    }
                )
            )
            panel = p
        }

        paletteModel.resetSelection()
        paletteModel.refreshHits(db: store.db, playbooks: store.playbooks)
        panel?.setFrame(rect, display: true)
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: false)
        installKeyMonitor()
    }

    public func hide() {
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 53: // Esc
                self.store.isQuickSearchVisible = false
                self.hide()
                return nil
            case 125: // Down arrow
                self.paletteModel.moveSelection(1)
                return nil
            case 126: // Up arrow
                self.paletteModel.moveSelection(-1)
                return nil
            case 36, 76: // Return / Enter
                self.paletteModel.triggerPrimaryAction(store: self.store) {
                    self.store.isQuickSearchVisible = false
                    self.hide()
                }
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let mon = keyMonitor {
            NSEvent.removeMonitor(mon)
            keyMonitor = nil
        }
    }
}

@MainActor
final class QuickPaletteModel: ObservableObject {
    @Published var query: String = ""
    @Published var category: QuickSearchCategory = .all
    @Published var selectedIndex: Int = 0
    @Published private(set) var currentHits: [QuickSearchHit] = []

    func resetSelection() {
        selectedIndex = 0
    }

    func refreshHits(db: MetaDatabase, playbooks: [UserPlaybook]) {
        let hits = QuickSearchEngine.search(
            query: query,
            category: category,
            db: db,
            playbooks: playbooks,
            limit: 16
        )
        if currentHits != hits {
            currentHits = hits
        }
        if selectedIndex >= hits.count {
            selectedIndex = 0
        }
    }

    func moveSelection(_ delta: Int) {
        guard !currentHits.isEmpty else { return }
        selectedIndex = max(0, min(currentHits.count - 1, selectedIndex + delta))
    }

    func triggerPrimaryAction(store: OverlayStateStore, close: () -> Void) {
        guard currentHits.indices.contains(selectedIndex) else { return }
        let hit = currentHits[selectedIndex]
        if let playerQ = hit.playerLookupQuery, !playerQ.isEmpty {
            store.lookupPlayerInHub(region: store.detectedRegion, riotId: playerQ)
            store.openHub(section: 8)
            close()
        } else if let compId = hit.compIdToPin {
            store.pinCompByIdOrPlaybook(compId, alsoCopyCode: true)
            close()
        } else if let code = hit.teamCode, !code.isEmpty {
            store.copyRawCode(code, label: hit.title)
            close()
        }
    }
}

private struct QuickCommandPaletteView: View {
    @ObservedObject var store: OverlayStateStore
    @ObservedObject var model: QuickPaletteModel
    let onClose: () -> Void
    @FocusState private var isSearchFocused: Bool

    private let quickCats: [QuickSearchCategory] = [.all, .comp, .cashout, .unit, .artifact, .item, .augment]

    var body: some View {
        let hits = model.currentHits
        let safeIdx = hits.indices.contains(model.selectedIndex) ? model.selectedIndex : 0
        let activeHit = hits.indices.contains(safeIdx) ? hits[safeIdx] : nil

        return VStack(spacing: 0) {
            // Search header
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(UITheme.champagne)
                TextField("Tra đội hình, Nổ Hũ, Đồ Ornn, Tướng Δ hoặc RiotID#VN2...", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .focused($isSearchFocused)
                if !model.query.isEmpty {
                    Button(action: { model.query = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
                Text("ESC")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(UITheme.sidebarBg)
                    .foregroundColor(.white.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(UITheme.sidebarBg)

            // Category pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(quickCats, id: \.self) { cat in
                        let active = model.category == cat
                        Button(action: {
                            model.category = cat
                            model.selectedIndex = 0
                        }) {
                            Text(cat.labelVI)
                                .font(.system(size: 10, weight: active ? .bold : .medium))
                                .padding(.horizontal, 8).padding(.vertical, 3.5)
                                .background(active ? UITheme.champagne : UITheme.cardBg)
                                .foregroundColor(active ? UITheme.bgDark : .white.opacity(0.75))
                                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .background(UITheme.bgDark)

            Rectangle().fill(UITheme.cardBorder).frame(height: 1)

            // Two-column Instant Results & Details
            HStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { idx, hit in
                            let selected = idx == safeIdx
                            Button(action: {
                                model.selectedIndex = idx
                                if hit.compIdToPin != nil {
                                    model.triggerPrimaryAction(store: store, close: onClose)
                                }
                            }) {
                                HStack(spacing: 8) {
                                    Text(hit.badge)
                                        .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                        .padding(.horizontal, 5).padding(.vertical, 2.5)
                                        .background(badgeColor(hit.category).opacity(0.20))
                                        .foregroundColor(badgeColor(hit.category))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(hit.title)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text(hit.subtitle)
                                            .font(.system(size: 9.5))
                                            .foregroundColor(.white.opacity(0.55))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(selected ? UITheme.appleBlue.opacity(0.26) : Color.clear)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(selected ? UITheme.appleBlue.opacity(0.65) : Color.clear, lineWidth: 0.7))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        if hits.isEmpty {
                            Text("Không tìm thấy kết quả — thử từ khóa như \"tim\", \"baron\", \"ornn\", \"jhin\".")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.55))
                                .padding(14)
                        }
                    }
                    .padding(7)
                }
                .frame(width: 268)

                Rectangle().fill(UITheme.cardBorder).frame(width: 1)

                ScrollView {
                    if let activeHit {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                if let uApi = activeHit.unitApi {
                                    CachedRemoteImage(url: MetaDatabase.cdnUnitURL(apiName: uApi), fallbackText: activeHit.title, size: 32, cornerRadius: 6)
                                } else if let itApi = activeHit.itemApi {
                                    CachedRemoteImage(url: MetaDatabase.cdnItemURL(apiName: itApi), fallbackText: activeHit.title, size: 32, cornerRadius: 6)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(activeHit.title)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                    Text(activeHit.subtitle)
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.62))
                                }
                                Spacer()
                            }

                            Divider().overlay(UITheme.cardBorder)

                            ForEach(activeHit.detailLines, id: \.self) { line in
                                Text(UITheme.cleanText(line))
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.88))
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if activeHit.compIdToPin != nil {
                                Button(action: {
                                    model.triggerPrimaryAction(store: store, close: onClose)
                                }) {
                                    Label("Ghim bài này lên Overlay & Chép mã (Enter)", systemImage: "pin.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(UITheme.champagne)
                                        .foregroundColor(UITheme.bgDark)
                                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 4)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UITheme.bgDark)

            // Footer hint
            HStack {
                Text("↑↓ Di chuyển · Enter Ghim bài · Gõ \"tim\", \"bling\", \"8bit\", \"mo khoa\" tra cực nhanh")
                    .font(.system(size: 9.5))
                    .foregroundColor(.white.opacity(0.5))
                Spacer()
                Text("⌥K")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(UITheme.champagne)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(UITheme.sidebarBg)
        }
        .frame(width: 580, height: 390)
        .macGlassSurface(material: .hudWindow, cornerRadius: 12, borderColor: UITheme.champagne.opacity(0.45))
        .onAppear {
            isSearchFocused = true
            model.refreshHits(db: store.db, playbooks: store.playbooks)
        }
        .onChange(of: model.query) { _, _ in
            model.refreshHits(db: store.db, playbooks: store.playbooks)
        }
        .onChange(of: model.category) { _, _ in
            model.refreshHits(db: store.db, playbooks: store.playbooks)
        }
    }

    private func badgeColor(_ cat: QuickSearchCategory) -> Color {
        switch cat {
        case .comp: return UITheme.champagne
        case .cashout: return UITheme.emerald
        case .unit: return UITheme.appleBlue
        case .artifact: return UITheme.indigo
        case .item: return UITheme.amber
        case .augment: return UITheme.accentCyan
        case .encounter, .all: return UITheme.platinum
        }
    }
}
