import AppKit
import ImageIO
import SwiftUI
import TFTDomain

public actor DiskImageCache {
    public static let shared = DiskImageCache()

    // NSCache is documented thread-safe for concurrent reads/writes across actors and MainActor UI init.
    private nonisolated(unsafe) static let syncMemCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 900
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

    private static func safeCacheFileName(for url: URL) -> String {
        let stripped = url.absoluteString
            .replacingOccurrences(of: "https://cdn.metatft.com/file/metatft/", with: "")
            .replacingOccurrences(of: "https://cdn.metatft.com/cdn-cgi/image/", with: "resized_")
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
        return String(stripped.map { ch in
            switch ch {
            case "/", ":", ",", "=", "?", "&": return "_"
            default: return ch
            }
        })
    }

    static func pixelBucket(for pointSize: CGFloat) -> Int {
        if pointSize <= 32 { return 64 }
        if pointSize <= 64 { return 128 }
        return 640
    }

    private static func cacheKey(for url: URL, maxPixelSize: Int) -> String {
        "\(url.absoluteString)#\(maxPixelSize)"
    }

    private static func decodeDownsampledImage(from data: Data, maxPixelSize: Int) -> NSImage? {
        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts as CFDictionary) else {
            return NSImage(data: data)
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(32, maxPixelSize)
        ]
        guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return NSImage(data: data)
        }
        return NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
    }

    public static func cachedImageSync(for url: URL, maxPixelSize: Int = 128) -> NSImage? {
        syncMemCache.object(forKey: cacheKey(for: url, maxPixelSize: maxPixelSize) as NSString)
    }

    public func image(for url: URL, maxPixelSize: Int = 128) async -> NSImage? {
        let bucket = maxPixelSize
        let key = Self.cacheKey(for: url, maxPixelSize: bucket)
        if let hit = Self.syncMemCache.object(forKey: key as NSString) {
            return hit
        }

        let diskURL = Self.cacheDirectory.appendingPathComponent(Self.safeCacheFileName(for: url))
        if FileManager.default.fileExists(atPath: diskURL.path),
           let data = try? Data(contentsOf: diskURL),
           let img = Self.decodeDownsampledImage(from: data, maxPixelSize: bucket) {
            Self.syncMemCache.setObject(img, forKey: key as NSString)
            return img
        }

        if let existingTask = inFlight[key] {
            return await existingTask.value
        }

        let task = Task<NSImage?, Never> { [session] in
            guard let (data, resp) = try? await session.data(from: url),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let img = Self.decodeDownsampledImage(from: data, maxPixelSize: bucket) else {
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
            let bucket = DiskImageCache.pixelBucket(for: size)
            _loadedImage = State(initialValue: DiskImageCache.cachedImageSync(for: url, maxPixelSize: bucket))
        } else {
            _loadedImage = State(initialValue: nil)
        }
    }

    public var body: some View {
        ZStack {
            if let img = loadedImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.medium)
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
            let bucket = DiskImageCache.pixelBucket(for: size)
            loadedImage = await DiskImageCache.shared.image(for: url, maxPixelSize: bucket)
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
    public var isThreeStar: Bool = false
    public var roleSubLabel: String? = nil

    public init(
        unit: UnitRecord,
        itemNamesVI: [String] = [],
        db: MetaDatabase,
        isInShop: Bool = false,
        highlightLabel: String = "MUA",
        avatarSize: CGFloat = 46,
        showName: Bool = true,
        isThreeStar: Bool = false,
        roleSubLabel: String? = nil
    ) {
        self.unit = unit
        self.itemNamesVI = itemNamesVI
        self.db = db
        self.isInShop = isInShop
        self.highlightLabel = highlightLabel
        self.avatarSize = avatarSize
        self.showName = showName
        self.isThreeStar = isThreeStar
        self.roleSubLabel = roleSubLabel
    }

    private var tooltipText: String {
        var lines = ["\(unit.nameVI) (\(unit.cost) vàng) • \(unit.traitsVI.joined(separator: ", "))"]
        if let roleSubLabel, !roleSubLabel.isEmpty {
            if roleSubLabel.hasPrefix("→") {
                lines.append("Cầm hộ đồ \(roleSubLabel) (chuyển đồ ở cấp sau)")
            } else {
                lines.append("Tướng giữ nhịp tạm thời (thay ra ở cấp sau)")
            }
        }
        if isThreeStar {
            lines.append("Ưu tiên roll nâng 3★")
        }
        if let un = unit.unlockVI, !un.isEmpty {
            lines.append("Mở khóa: \(un)")
        }
        if !itemNamesVI.isEmpty {
            lines.append("Đồ chuẩn: \(itemNamesVI.joined(separator: ", "))")
        } else if !unit.bestItemsVI.isEmpty {
            lines.append("Đồ hợp: \(unit.bestItemsVI.prefix(3).joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    public var body: some View {
        let shape = HexagonShape()
        let hexH = (avatarSize * 1.12).rounded()
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                CachedRemoteImage(
                    url: MetaDatabase.cdnUnitURL(apiName: unit.apiName),
                    fallbackText: unit.nameVI,
                    fallbackColor: UITheme.costColor(unit.cost),
                    size: hexH,
                    cornerRadius: 0
                )
                .frame(width: avatarSize, height: hexH)
                .clipShape(shape)
                .background(
                    shape.fill(UITheme.cardBg)
                )
                .overlay(
                    shape.inset(by: 1.9)
                        .strokeBorder(UITheme.bgDark.opacity(0.95), lineWidth: 0.8)
                )
                .overlay(
                    shape.strokeBorder(
                        isInShop
                            ? UITheme.emerald
                            : (isThreeStar ? UITheme.champagne : UITheme.costColor(unit.cost).opacity(0.95)),
                        lineWidth: isInShop ? 2.4 : (isThreeStar ? 2.1 : 1.8)
                    )
                )

                if isThreeStar {
                    Text("★★★")
                        .font(.system(size: max(6.5, avatarSize * 0.16), weight: .black))
                        .foregroundColor(UITheme.champagne)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(UITheme.bgDark.opacity(0.94))
                        .overlay(Capsule().strokeBorder(UITheme.champagne.opacity(0.75), lineWidth: 0.6))
                        .clipShape(Capsule())
                        .frame(maxWidth: .infinity, alignment: .center)
                        .offset(y: -5)
                }

                if isInShop {
                    Text(highlightLabel)
                        .font(.system(size: 7.5, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(UITheme.bgDark.opacity(0.95))
                        .foregroundColor(UITheme.emerald)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(UITheme.emerald.opacity(0.85), lineWidth: 0.75))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .offset(x: 4, y: isThreeStar ? 4 : -4)
                } else if unit.isUnlockable {
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: 7, weight: .semibold))
                        .foregroundColor(UITheme.champagne)
                        .padding(2.5)
                        .background(UITheme.bgDark.opacity(0.92))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
                        .clipShape(Circle())
                        .offset(x: 3, y: isThreeStar ? 4 : -2)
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
                                size: max(12, avatarSize * 0.31),
                                cornerRadius: 3
                            )
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(UITheme.bgDark, lineWidth: 0.8))
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
                    .background(UITheme.bgDark.opacity(0.86))
                    .cornerRadius(4)
                    .offset(y: 4)
                }
            }
            .padding(.top, isThreeStar ? 5 : 0)
            .padding(.bottom, itemNamesVI.isEmpty ? 0 : 4)

            if showName {
                VStack(spacing: 0.5) {
                    Text(unit.nameVI)
                        .font(.system(size: 9.5, weight: isInShop ? .heavy : .semibold))
                        .foregroundColor(isInShop ? UITheme.emerald : UITheme.platinum.opacity(0.92))
                        .lineLimit(1)
                        .frame(width: avatarSize + 8)
                    if let sub = roleSubLabel, !sub.isEmpty {
                        Text(sub)
                            .font(.system(size: 7.5, weight: .semibold))
                            .foregroundColor(sub.hasPrefix("→") ? UITheme.amber : .white.opacity(0.46))
                            .lineLimit(1)
                            .frame(width: avatarSize + 10)
                    }
                }
            }
        }
        .help(tooltipText)
    }
}

/// Faded Champion Splash Art Backdrop matching Mobalytics Tier List & Carry Headers.
public struct CachedSplashBannerView: View {
    public let apiName: String
    public var bannerWidth: CGFloat
    public var bannerHeight: CGFloat
    public var bannerOpacity: Double = 0.34
    public var cornerRadius: CGFloat = 10
    public var fadeFromRight: Bool = false

    @State private var loadedImage: NSImage?

    public init(
        apiName: String,
        bannerWidth: CGFloat,
        bannerHeight: CGFloat,
        bannerOpacity: Double = 0.34,
        cornerRadius: CGFloat = 10,
        fadeFromRight: Bool = false
    ) {
        self.apiName = apiName
        self.bannerWidth = bannerWidth
        self.bannerHeight = bannerHeight
        self.bannerOpacity = bannerOpacity
        self.cornerRadius = cornerRadius
        self.fadeFromRight = fadeFromRight
        if let url = MetaDatabase.cdnUnitSplashURL(apiName: apiName, width: max(320, Int(bannerWidth))) {
            _loadedImage = State(initialValue: DiskImageCache.cachedImageSync(for: url, maxPixelSize: 640))
        } else {
            _loadedImage = State(initialValue: nil)
        }
    }

    public var body: some View {
        let url = MetaDatabase.cdnUnitSplashURL(apiName: apiName, width: max(320, Int(bannerWidth)))
        Group {
            if let img = loadedImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFill()
                    .frame(width: bannerWidth, height: bannerHeight, alignment: .top)
                    .clipped()
                    .opacity(bannerOpacity)
                    .mask(
                        LinearGradient(
                            stops: fadeFromRight
                                ? [.init(color: .clear, location: 0.0), .init(color: .white.opacity(0.65), location: 0.55), .init(color: .white, location: 1.0)]
                                : [.init(color: .white, location: 0.0), .init(color: .white.opacity(0.55), location: 0.58), .init(color: .clear, location: 1.0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            } else {
                LinearGradient(
                    colors: [UITheme.appleBlue.opacity(0.14), Color.clear],
                    startPoint: fadeFromRight ? .trailing : .leading,
                    endPoint: fadeFromRight ? .leading : .trailing
                )
                .frame(width: bannerWidth, height: bannerHeight)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .allowsHitTesting(false)
        .task(id: url) {
            guard let url else { return }
            loadedImage = await DiskImageCache.shared.image(for: url, maxPixelSize: 640)
        }
    }
}

/// Official Mobalytics / TFT Tiered Trait Hexagon Badge (Bronze, Silver, Gold, Prismatic, Unique).
public struct TraitHexBadgeView: View {
    public let badge: MetaDatabase.ActiveTraitBadge
    public var showName: Bool = true

    public init(badge: MetaDatabase.ActiveTraitBadge, showName: Bool = true) {
        self.badge = badge
        self.showName = showName
    }

    public var body: some View {
        let hexShape = HexagonShape()
        let tint = UITheme.traitColor(badge.tierStyle)
        HStack(spacing: 4) {
            ZStack {
                hexShape
                    .fill(UITheme.traitGradient(badge.tierStyle))
                    .overlay(hexShape.strokeBorder(Color.white.opacity(0.42), lineWidth: 0.6))
                CachedRemoteImage(
                    url: MetaDatabase.cdnTraitURL(apiName: badge.trait.apiName),
                    fallbackText: String(badge.trait.nameVI.prefix(1)),
                    fallbackColor: tint,
                    size: 11,
                    cornerRadius: 0
                )
            }
            .frame(width: 17, height: 19)

            Text(showName ? "\(badge.count) \(badge.trait.nameVI)" : "\(badge.count)")
                .font(.system(size: showName ? 9.5 : 8.5, weight: .bold))
                .foregroundColor(badge.tierStyle == "gold" || badge.tierStyle == "prismatic" ? Color(red: 1.0, green: 0.94, blue: 0.78) : UITheme.platinum.opacity(0.92))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, 2)
        .padding(.trailing, showName ? 6 : 5)
        .padding(.vertical, 2)
        .background(UITheme.bgDark.opacity(0.88))
        .overlay(
            Capsule()
                .strokeBorder(tint.opacity(0.45), lineWidth: 0.65)
        )
        .clipShape(Capsule())
        .help("\(badge.trait.nameVI) (\(badge.count)/\(badge.trait.breakpoints.map(String.init).joined(separator: "·")))\n\(badge.trait.descVI)")
    }
}
