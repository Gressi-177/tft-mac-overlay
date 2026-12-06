import Foundation
import CryptoKit

public struct LicenseStatus: Codable, Equatable, Sendable {
    public let licenseKey: String
    public let planId: String
    public let planName: String
    public let isValid: Bool
    public let expiresAt: String?
    public let maxDevices: Int
    public let activeDevices: Int
    public let serverURL: String
    public let activatedAt: Date

    public init(
        licenseKey: String,
        planId: String,
        planName: String,
        isValid: Bool,
        expiresAt: String?,
        maxDevices: Int,
        activeDevices: Int,
        serverURL: String,
        activatedAt: Date = Date()
    ) {
        self.licenseKey = licenseKey
        self.planId = planId
        self.planName = planName
        self.isValid = isValid
        self.expiresAt = expiresAt
        self.maxDevices = maxDevices
        self.activeDevices = activeDevices
        self.serverURL = serverURL
        self.activatedAt = activatedAt
    }
}

private struct ActivateClientRequest: Encodable {
    let licenseKey: String
    let hardwareId: String
    let deviceName: String
    let macosVersion: String
    let appVersion: String
}

private struct ActivateClientResponse: Decodable {
    let valid: Bool?
    let licenseKey: String?
    let planId: String?
    let planName: String?
    let expiresAt: String?
    let maxDevices: Int?
    let activeDevices: Int?
    let error: String?
    let otaHudLayouts: [String: HUDCalibrationProfile]?
}

public enum CloudLicenseError: LocalizedError, Sendable {
    case invalidKeyFormat
    case invalidServerURL
    case serverRejected(String)
    case networkFailure

    public var errorDescription: String? {
        switch self {
        case .invalidKeyFormat:
            return "Mã bản quyền phải có dạng TFTP-XXXX-XXXX-XXXX-XXXX."
        case .invalidServerURL:
            return "Địa chỉ máy chủ không hợp lệ."
        case let .serverRejected(msg):
            return msg
        case .networkFailure:
            return "Không thể kết nối tới máy chủ bản quyền."
        }
    }
}

public actor CloudLicenseClient {
    public static let shared = CloudLicenseClient()

    private init() {}

    public static var licenseFileURL: URL {
        MetaDatabase.appSupportDirectory.appendingPathComponent("license_v2.json")
    }

    public static func isValidKeyFormat(_ raw: String) -> Bool {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let pattern = #"^TFTP-[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$"#
        return clean.range(of: pattern, options: .regularExpression) != nil
    }

    public static func loadSaved(from url: URL = licenseFileURL) -> LicenseStatus? {
        let status: LicenseStatus?
        if url == licenseFileURL {
            status = TFTLocalDatabase.shared.loadCodableValue(LicenseStatus.self, forKey: "license_status")
        } else if let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode(LicenseStatus.self, from: data) {
            status = decoded
        } else {
            status = nil
        }
        guard let validStatus = status, validStatus.isValid else {
            return nil
        }
        if let exp = validStatus.expiresAt,
           let expDate = ISO8601DateFormatter().date(from: exp),
           expDate <= Date() {
            return nil
        }
        return validStatus
    }

    public static func save(_ status: LicenseStatus, to url: URL = licenseFileURL) throws {
        if url == licenseFileURL {
            try TFTLocalDatabase.shared.saveCodableValue(status, forKey: "license_status")
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(status)
        try data.write(to: url, options: .atomic)
    }

    public static func clearSaved(at url: URL = licenseFileURL) {
        if url == licenseFileURL {
            TFTLocalDatabase.shared.removeValue(forKey: "license_status")
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public static func anonymizedHardwareId() -> String {
        let host = ProcessInfo.processInfo.hostName
        let user = NSUserName()
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let raw = "tftoverlay-mac::\(host)::\(user)::\(os)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined().prefix(32).lowercased()
    }

    /// Refreshes local Pro license against Web Server while honoring a 7-day offline grace period.
    public func verifySavedLicense(from url: URL = licenseFileURL) async -> LicenseStatus? {
        guard let saved = Self.loadSaved(from: url) else { return nil }
        let cleanBase = saved.serverURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let endpoint = URL(string: "\(cleanBase)/api/v1/client/verify") else {
            return Date().timeIntervalSince(saved.activatedAt) <= 7 * 86_400 ? saved : nil
        }

        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osStr = "\(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"
        let devName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(
            ActivateClientRequest(
                licenseKey: saved.licenseKey,
                hardwareId: Self.anonymizedHardwareId(),
                deviceName: devName,
                macosVersion: osStr,
                appVersion: "3.3.0"
            )
        )

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse {
                if http.statusCode == 403 || http.statusCode == 404 {
                    Self.clearSaved(at: url)
                    return nil
                }
                if (200...299).contains(http.statusCode),
                   let decoded = try? JSONDecoder().decode(ActivateClientResponse.self, from: data) {
                    if decoded.valid != true {
                        Self.clearSaved(at: url)
                        return nil
                    }
                    let refreshed = LicenseStatus(
                        licenseKey: decoded.licenseKey ?? saved.licenseKey,
                        planId: decoded.planId ?? saved.planId,
                        planName: decoded.planName ?? saved.planName,
                        isValid: true,
                        expiresAt: decoded.expiresAt ?? saved.expiresAt,
                        maxDevices: decoded.maxDevices ?? saved.maxDevices,
                        activeDevices: decoded.activeDevices ?? saved.activeDevices,
                        serverURL: cleanBase,
                        activatedAt: Date()
                    )
                    try? Self.save(refreshed, to: url)
                    return refreshed
                }
            }
        } catch {
            // Network unavailable: honor 7-day offline grace period
        }

        return Date().timeIntervalSince(saved.activatedAt) <= 7 * 86_400 ? saved : nil
    }

    public func activate(licenseKey: String, serverBaseURL: String) async throws -> LicenseStatus {
        let cleanKey = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard Self.isValidKeyFormat(cleanKey) else {
            throw CloudLicenseError.invalidKeyFormat
        }
        let cleanBase = serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let endpoint = URL(string: "\(cleanBase)/api/v1/client/activate") else {
            throw CloudLicenseError.invalidServerURL
        }

        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osStr = "\(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"
        let devName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            ActivateClientRequest(
                licenseKey: cleanKey,
                hardwareId: Self.anonymizedHardwareId(),
                deviceName: devName,
                macosVersion: osStr,
                appVersion: "3.3.0"
            )
        )

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw CloudLicenseError.networkFailure
        }

        let decoded = try? JSONDecoder().decode(ActivateClientResponse.self, from: data)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw CloudLicenseError.serverRejected(decoded?.error ?? "Máy chủ từ chối mã bản quyền (HTTP \(http.statusCode)).")
        }

        guard let decoded, decoded.valid == true else {
            throw CloudLicenseError.serverRejected(decoded?.error ?? "Kích hoạt không thành công.")
        }

        if let ota = decoded.otaHudLayouts, !ota.isEmpty {
            HUDCalibrationStore.saveOTALayouts(ota)
        }

        let status = LicenseStatus(
            licenseKey: decoded.licenseKey ?? cleanKey,
            planId: decoded.planId ?? "pro_season",
            planName: decoded.planName ?? "TFTOverlay Pro",
            isValid: true,
            expiresAt: decoded.expiresAt,
            maxDevices: decoded.maxDevices ?? 2,
            activeDevices: decoded.activeDevices ?? 1,
            serverURL: cleanBase
        )
        try Self.save(status)
        return status
    }
}

// MARK: - Daily Free Pro Taste-Test Quota (3 Match Sessions / Day)

public struct DailyProTrialState: Codable, Equatable, Sendable {
    public static let dailyFreeSessionsLimit = 3
    public static let sessionDurationSeconds: TimeInterval = 40 * 60 // 40 minutes = 1 TFT match

    public var dayKey: String
    public var sessionsUsed: Int
    public var unlockedUntil: Date?

    public init(dayKey: String, sessionsUsed: Int = 0, unlockedUntil: Date? = nil) {
        self.dayKey = dayKey
        self.sessionsUsed = sessionsUsed
        self.unlockedUntil = unlockedUntil
    }
}

public enum ProTrialQuotaStore {
    public static var defaultFileURL: URL {
        MetaDatabase.appSupportDirectory.appendingPathComponent("pro_trial_quota_v3.json")
    }

    public static func dayKey(for date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    public static func load(from url: URL = defaultFileURL, now: Date = Date()) -> DailyProTrialState {
        let today = dayKey(for: now)
        let decoded: DailyProTrialState?
        if url == defaultFileURL {
            decoded = TFTLocalDatabase.shared.loadCodableValue(DailyProTrialState.self, forKey: "pro_trial_quota")
        } else if let data = try? Data(contentsOf: url),
                  let fileDecoded = try? JSONDecoder().decode(DailyProTrialState.self, from: data) {
            decoded = fileDecoded
        } else {
            decoded = nil
        }

        if let decoded {
            if decoded.dayKey == today {
                return decoded
            }
            // Midnight passed: reset daily counter, preserve active match window if still running
            let carriedUnlock = (decoded.unlockedUntil ?? .distantPast) > now ? decoded.unlockedUntil : nil
            let fresh = DailyProTrialState(dayKey: today, sessionsUsed: 0, unlockedUntil: carriedUnlock)
            try? save(fresh, to: url)
            return fresh
        }
        return DailyProTrialState(dayKey: today, sessionsUsed: 0, unlockedUntil: nil)
    }

    public static func save(_ state: DailyProTrialState, to url: URL = defaultFileURL) throws {
        if url == defaultFileURL {
            try TFTLocalDatabase.shared.saveCodableValue(state, forKey: "pro_trial_quota")
            return
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(state)
        try data.write(to: url, options: .atomic)
    }

    public static func remainingSessions(state: DailyProTrialState, now: Date = Date()) -> Int {
        guard state.dayKey == dayKey(for: now) else {
            return DailyProTrialState.dailyFreeSessionsLimit
        }
        return max(0, DailyProTrialState.dailyFreeSessionsLimit - state.sessionsUsed)
    }

    public static func isSessionActive(_ state: DailyProTrialState, now: Date = Date()) -> Bool {
        (state.unlockedUntil ?? .distantPast) > now
    }

    @discardableResult
    public static func startFreeMatchSession(at url: URL = defaultFileURL, now: Date = Date()) -> DailyProTrialState? {
        var cur = load(from: url, now: now)
        if isSessionActive(cur, now: now) {
            return cur
        }
        guard cur.sessionsUsed < DailyProTrialState.dailyFreeSessionsLimit else {
            return nil
        }
        cur.sessionsUsed += 1
        cur.unlockedUntil = now.addingTimeInterval(DailyProTrialState.sessionDurationSeconds)
        try? save(cur, to: url)
        return cur
    }
}
