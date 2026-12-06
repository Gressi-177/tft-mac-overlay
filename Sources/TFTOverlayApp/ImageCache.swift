import AppKit
import SwiftUI
import TFTDomain

public actor DiskImageCache {
    public static let shared = DiskImageCache()

    // NSCache is documented thread-safe for concurrent reads/writes across actors and MainActor UI init.
    private nonisolated(unsafe) static let syncMemCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 600
        return c
    }()

    private static var cacheDirectory: URL {
        let dir = MetaDatabase.appSupportDirectory.appendingPathComponent("img_cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private let session: URLSession
    private var inFlight: [String: Task<NSImage?, Never>] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: cfg)
    }

    public static func cachedImageSync(for url: URL) -> NSImage? {
        let key = url.absoluteString
        if let mem = syncMemCache.object(forKey: key as NSString) {
            return mem
        }
        let safeFile = key
            .replacingOccurrences(of: "https://cdn.metatft.com/file/metatft/", with: "")
            .replacingOccurrences(of: "/", with: "_")
        let diskURL = cacheDirectory.appendingPathComponent(safeFile)
        if FileManager.default.fileExists(atPath: diskURL.path),
           let data = try? Data(contentsOf: diskURL),
           let img = NSImage(data: data) {
            syncMemCache.setObject(img, forKey: key as NSString)
            return img
        }
        return nil
    }

    public func image(for url: URL) async -> NSImage? {
        if let hit = Self.cachedImageSync(for: url) {
            return hit
        }

        let key = url.absoluteString
        let safeFile = key
            .replacingOccurrences(of: "https://cdn.metatft.com/file/metatft/", with: "")
            .replacingOccurrences(of: "/", with: "_")
        let diskURL = Self.cacheDirectory.appendingPathComponent(safeFile)

        if let existingTask = inFlight[key] {
            return await existingTask.value
        }

        let task = Task<NSImage?, Never> { [session] in
            guard let (data, resp) = try? await session.data(from: url),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let img = NSImage(data: data) else {
                return nil
            }
            try? data.write(to: diskURL, options: .atomic)
            return img
        }
        inFlight[key] = task
        let fetched = await task.value
        inFlight[key] = nil
        if let fetched {
            Self.syncMemCache.setObject(fetched, forKey: key as NSString)
        }
        return fetched
    }
}

public struct CachedRemoteImage: View {
    public let url: URL?
    public let fallbackText: String
    public let fallbackColor: Color
    public let size: CGFloat
    public let cornerRadius: CGFloat

    @State private var loadedImage: NSImage?

    public init(
        url: URL?,
        fallbackText: String,
        fallbackColor: Color = .gray,
        size: CGFloat,
        cornerRadius: CGFloat = 6
    ) {
        self.url = url
        self.fallbackText = fallbackText
        self.fallbackColor = fallbackColor
        self.size = size
        self.cornerRadius = cornerRadius
        if let url {
            _loadedImage = State(initialValue: DiskImageCache.cachedImageSync(for: url))
        } else {
            _loadedImage = State(initialValue: nil)
        }
    }

    public var body: some View {
        ZStack {
            if let img = loadedImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                fallbackColor.opacity(0.25)
                Text(String(fallbackText.prefix(2)).uppercased())
                    .font(.system(size: max(9, size * 0.34), weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .task(id: url) {
            guard let url else { return }
            loadedImage = await DiskImageCache.shared.image(for: url)
        }
    }
}

/// Visual TFT Champion Tile: Portrait + Cost Frame + Optional 3 Item Icons below + Live Shop Glow!
public struct VisualUnitTile: View {
    public let unit: UnitRecord
    public let itemNamesVI: [String]
    public let db: MetaDatabase
    public var isInShop: Bool = false
    public var highlightLabel: String = "MUA"
    public var avatarSize: CGFloat = 46
    public var showName: Bool = true

    public init(
        unit: UnitRecord,
        itemNamesVI: [String] = [],
        db: MetaDatabase,
        isInShop: Bool = false,
        highlightLabel: String = "MUA",
        avatarSize: CGFloat = 46,
        showName: Bool = true
    ) {
        self.unit = unit
        self.itemNamesVI = itemNamesVI
        self.db = db
        self.isInShop = isInShop
        self.highlightLabel = highlightLabel
        self.avatarSize = avatarSize
        self.showName = showName
    }

    private var tooltipText: String {
        var lines = ["\(unit.nameVI) (\(unit.cost) vàng) • \(unit.traitsVI.joined(separator: ", "))"]
        if let un = unit.unlockVI, !un.isEmpty {
            lines.append("🔓 Mở khóa: \(un)")
        }
        if !itemNamesVI.isEmpty {
            lines.append("⚔️ Đồ chuẩn: \(itemNamesVI.joined(separator: ", "))")
        } else if !unit.bestItemsVI.isEmpty {
            lines.append("⚔️ Đồ hợp: \(unit.bestItemsVI.prefix(3).joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    public var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                CachedRemoteImage(
                    url: MetaDatabase.cdnUnitURL(apiName: unit.apiName),
                    fallbackText: unit.nameVI,
                    fallbackColor: UITheme.costColor(unit.cost),
                    size: avatarSize,
                    cornerRadius: 8
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isInShop ? Color(red: 0.20, green: 1.0, blue: 0.55) : UITheme.costColor(unit.cost),
                            lineWidth: isInShop ? 2.8 : 2.0
                        )
                )
                .shadow(color: isInShop ? Color.green.opacity(0.65) : .clear, radius: 5)

                if isInShop {
                    Text(highlightLabel)
                        .font(.system(size: 8, weight: .black))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(Color(red: 0.20, green: 0.95, blue: 0.55))
                        .foregroundColor(.black)
                        .cornerRadius(4)
                        .offset(x: 3, y: -4)
                } else if unit.isUnlockable {
                    Text("🔓")
                        .font(.system(size: 9))
                        .padding(2)
                        .background(Color.black.opacity(0.75))
                        .clipShape(Circle())
                        .offset(x: 3, y: -3)
                }
            }
            .overlay(alignment: .bottom) {
                if !itemNamesVI.isEmpty {
                    HStack(spacing: 1.5) {
                        ForEach(Array(itemNamesVI.prefix(3).enumerated()), id: \.offset) { _, itName in
                            CachedRemoteImage(
                                url: db.itemIconURL(forNameVI: itName),
                                fallbackText: itName,
                                fallbackColor: .yellow,
                                size: max(13, avatarSize * 0.33),
                                cornerRadius: 3
                            )
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.85), lineWidth: 0.8))
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
                    .background(Color.black.opacity(0.75))
                    .cornerRadius(4)
                    .offset(y: 5)
                }
            }
            .padding(.bottom, itemNamesVI.isEmpty ? 0 : 4)

            if showName {
                Text(unit.nameVI)
                    .font(.system(size: 10, weight: isInShop ? .heavy : .semibold))
                    .foregroundColor(isInShop ? Color(red: 0.30, green: 1.0, blue: 0.60) : .white.opacity(0.92))
                    .lineLimit(1)
                    .frame(width: avatarSize + 10)
            }
        }
        .help(tooltipText)
    }
}
