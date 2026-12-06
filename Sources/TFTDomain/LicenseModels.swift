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
        guard let data = try? Data(contentsOf: url),
              let status = try? JSONDecoder().decode(LicenseStatus.self, from: data),
              status.isValid else {
            return nil
        }
        if let exp = status.expiresAt,
           let expDate = ISO8601DateFormatter().date(from: exp),
           expDate <= Date() {
            return nil
        }
        return status
    }

    public static func save(_ status: LicenseStatus, to url: URL = licenseFileURL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(status)
        try data.write(to: url, options: .atomic)
    }

    public static func clearSaved(at url: URL = licenseFileURL) {
        try? FileManager.default.removeItem(at: url)
    }

    public static func anonymizedHardwareId() -> String {
        let host = ProcessInfo.processInfo.hostName
        let user = NSUserName()
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let raw = "tftoverlay-mac::\(host)::\(user)::\(os)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined().prefix(32).lowercased()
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
                appVersion: "2.0.0"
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
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let otaData = try? encoder.encode(ota) {
                try? otaData.write(to: HUDCalibrationStore.otaLayoutFileURL, options: .atomic)
            }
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
