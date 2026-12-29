import SwiftUI
import Foundation
import Security
import CryptoKit
import UIKit
import UserNotifications

struct ProductConfig: Identifiable, Hashable {
    let id: String
    let name: String
    let packageID: String
    let registryPath: String
    let price: String

    static let nextLock = ProductConfig(
        id: "nextlock",
        name: "NextLock",
        packageID: "com.nextsolution.lockglyphtime",
        registryPath: "licenses/nextlock.json",
        price: "$1.99"
    )

    static let moduleGlass = ProductConfig(
        id: "moduleglass",
        name: "Module Glass",
        packageID: "com.nextsolution.nextaura.cc-module-backgrounds",
        registryPath: "licenses/moduleglass.json",
        price: "$1.99"
    )

    static let quickFloat = ProductConfig(
        id: "quickfloat",
        name: "QuickFloat Folders",
        packageID: "com.nextsolution.quickfloatfolders",
        registryPath: "licenses/quickfloat.json",
        price: "$0.99"
    )

    static let nextNotify = ProductConfig(
        id: "nextnotify",
        name: "Next Notify",
        packageID: "com.nextsolution.nextnotify",
        registryPath: "licenses/nextnotify.json",
        price: "$2.99"
    )

    static let rotor = ProductConfig(
        id: "rotor",
        name: "Rotor",
        packageID: "com.nextsolution.rotor",
        registryPath: "licenses/rotor.json",
        price: "$1.99"
    )

    static let nextControl = ProductConfig(
        id: "nextcontrol",
        name: "Next Control",
        packageID: "com.nextsolution.nextcontrol",
        registryPath: "licenses/nextcontrol.json",
        price: "$1.00"
    )

    static let nextSettings = ProductConfig(
        id: "nextsettings",
        name: "Next Settings",
        packageID: "com.nextsolution.nextsettings",
        registryPath: "licenses/nextsettings.json",
        price: "$1.00"
    )

    static let all: [ProductConfig] = [.nextLock, .moduleGlass, .quickFloat, .nextNotify, .rotor, .nextControl, .nextSettings]
    /// Products whose PayPal payments the GitHub license sync activates automatically.
    static let automatic: [ProductConfig] = [.moduleGlass, .quickFloat, .nextNotify, .nextLock, .rotor, .nextControl, .nextSettings]

    static func resolve(name: String = "", packageID: String = "") -> ProductConfig {
        let normalized = name
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        let package = packageID.lowercased()

        if ["nextlock", "nslock", "lockglyphtime"].contains(normalized)
            || ["com.nextsolution.lockglyphtime", "com.nextsolution.nextlock"].contains(package) {
            return .nextLock
        }
        if ["moduleglass", "moduleglasscc", "ccmodulebackgrounds"].contains(normalized)
            || package == moduleGlass.packageID.lowercased() {
            return .moduleGlass
        }
        if ["quickfloat", "quickfloatfolders", "qff"].contains(normalized)
            || package == quickFloat.packageID.lowercased() {
            return .quickFloat
        }
        if normalized == "nextnotify" || package == nextNotify.packageID.lowercased() {
            return .nextNotify
        }
        if normalized == "rotor" || package == rotor.packageID.lowercased() {
            return .rotor
        }
        if normalized == "nextcontrol" || package == nextControl.packageID.lowercased() {
            return .nextControl
        }
        if normalized == "nextsettings" || package == nextSettings.packageID.lowercased() {
            return .nextSettings
        }
        // A tweak this version doesn't know yet keeps its own name instead of showing up as NextLock.
        let id = String(normalized.filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
        guard !id.isEmpty, !packageID.isEmpty else { return .nextLock }
        return ProductConfig(id: id, name: name, packageID: packageID, registryPath: "licenses/\(id).json", price: "")
    }
}

enum RequestState: String, Codable {
    case pending
    case activated
    case revoked
}

struct LicenseRequest: Identifiable, Codable, Hashable {
    var id: UUID
    var product: String
    var packageID: String
    var deviceID: String
    var paymentReference: String
    var receivedAt: Date
    var state: RequestState
    var deviceModel: String?
    var iosVersion: String?
    var isTest: Bool?
    var eventID: String?
    var note: String?

    init(product: String, packageID: String, deviceID: String, paymentReference: String = "", deviceModel: String? = nil, iosVersion: String? = nil) {
        self.id = UUID()
        self.product = product
        self.packageID = packageID
        self.deviceID = deviceID
        self.paymentReference = paymentReference
        self.receivedAt = Date()
        self.state = .pending
        self.deviceModel = deviceModel
        self.iosVersion = iosVersion
    }
}

struct LicenseDeviceRecord: Codable, Hashable {
    var token: String
    var maskedDeviceID: String
    var activatedAt: String
    var deviceModel: String?
    var iosVersion: String?
}

struct LicenseRegistry: Codable {
    var schema: Int
    var product: String
    var package: String
    var price: String
    var currency: String
    var updatedAt: String
    var active: [String]
    var devices: [LicenseDeviceRecord]?
}

struct KnownDevice: Codable, Hashable, Identifiable {
    var productID: String
    var product: String
    var packageID: String
    var deviceID: String
    var lastSeen: Date

    var id: String { "\(productID)|\(deviceID)" }
}

struct ActiveDeviceItem: Identifiable, Hashable {
    let id: String
    let productID: String
    let product: String
    let packageID: String
    let licenseToken: String
    let displayDeviceID: String
    let rawDeviceID: String?
    let activatedAt: String?
    let deviceModel: String?
    let iosVersion: String?

    /// The same iPhone has a different license token in every tweak, but always the same masked ID.
    var deviceKey: String { GitHubLicenseAPI.maskedDevice(rawDeviceID ?? displayDeviceID) }
}

struct GitHubContentResponse: Decodable {
    let content: String
    let sha: String
}

enum LicenseAdminError: LocalizedError {
    case missingToken
    case invalidDevice
    case invalidResponse
    case api(Int, String)
    case invalidRegistry

    var errorDescription: String? {
        switch self {
        case .missingToken: return "GitHub token is not configured."
        case .invalidDevice: return "Enter a valid NJ hardware ID or legacy NS Device ID."
        case .invalidResponse: return "GitHub returned an invalid response."
        case .api(let code, let message): return "GitHub error \(code): \(message)"
        case .invalidRegistry: return "The license registry could not be decoded."
        }
    }
}

struct TokenSaveResult {
    let success: Bool
    let backend: String
    let detail: String
}

struct LicenseTokenStore {
    private static let service = "com.nextsolution.licenseadmin.github"
    private static let account = "github-pat"
    private static let fallbackDirectory = "NSAdmin"
    private static let fallbackFile = "github-token.dat"

    private static var fallbackURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base
            .appendingPathComponent(fallbackDirectory, isDirectory: true)
            .appendingPathComponent(fallbackFile, isDirectory: false)
    }

    private static func keychainQuery(returnData: Bool = false) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if returnData {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
        }
        return query
    }

    private static func keychainLoad() -> (String?, OSStatus) {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(keychainQuery(returnData: true) as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return (nil, status) }
        return (value, status)
    }

    private static func fallbackLoad() -> String? {
        guard let url = fallbackURL,
              let data = try? Data(contentsOf: url),
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    static func load() -> String {
        if let value = keychainLoad().0 { return value }
        return fallbackLoad() ?? ""
    }

    static func storageBackend() -> String {
        if keychainLoad().0 != nil { return "iOS Keychain" }
        if fallbackLoad() != nil { return "Protected App Storage" }
        return "None"
    }

    private static func errorText(_ status: OSStatus) -> String {
        if let message = SecCopyErrorMessageString(status, nil) as String? {
            return "\(message) (\(status))"
        }
        return "OSStatus \(status)"
    }

    private static func saveFallback(_ data: Data) throws {
        guard let url = fallbackURL else {
            throw NSError(
                domain: "NSAdmin",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Application Support directory is unavailable."]
            )
        }
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
            .posixPermissions: 0o600
        ], ofItemAtPath: url.path)
    }

    private static func deleteFallback() {
        guard let url = fallbackURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    @discardableResult
    static func save(_ token: String) -> TokenSaveResult {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            _ = delete()
            return TokenSaveResult(success: true, backend: "None", detail: "Token removed.")
        }
        guard let data = value.data(using: .utf8) else {
            return TokenSaveResult(success: false, backend: "None", detail: "Token encoding failed.")
        }

        let key = keychainQuery()
        let update = SecItemUpdate(
            key as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if update == errSecSuccess {
            deleteFallback()
            return TokenSaveResult(success: true, backend: "iOS Keychain", detail: "")
        }

        var keychainFailure = update
        if update == errSecItemNotFound {
            var create = key
            create[kSecValueData as String] = data
            create[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let add = SecItemAdd(create as CFDictionary, nil)
            if add == errSecSuccess {
                deleteFallback()
                return TokenSaveResult(success: true, backend: "iOS Keychain", detail: "")
            }
            keychainFailure = add
        }

        do {
            try saveFallback(data)
            return TokenSaveResult(
                success: true,
                backend: "Protected App Storage",
                detail: "Keychain is unavailable for this TrollStore signature (\(errorText(keychainFailure))). The token is stored inside NS Admin's private sandbox with iOS Data Protection."
            )
        } catch {
            return TokenSaveResult(
                success: false,
                backend: "None",
                detail: "Keychain failed: \(errorText(keychainFailure)). Protected storage also failed: \(error.localizedDescription)"
            )
        }
    }

    @discardableResult
    static func delete() -> Bool {
        _ = SecItemDelete(keychainQuery() as CFDictionary)
        deleteFallback()
        return true
    }
}

struct PayPalCredentials: Codable {
    var clientID: String
    var clientSecret: String
}

struct PayPalCredentialStore {
    private static let directory = "NSAdmin"
    private static let file = "paypal-credentials.json"

    private static var url: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(file)
    }

    static func load() -> PayPalCredentials {
        guard let url,
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(PayPalCredentials.self, from: data) else {
            return PayPalCredentials(clientID: "", clientSecret: "")
        }
        return value
    }

    static func save(clientID: String, clientSecret: String) throws {
        guard let url else {
            throw NSError(domain: "NSAdmin.PayPal", code: 1, userInfo: [NSLocalizedDescriptionKey: "Application Support directory is unavailable."])
        }
        let directoryURL = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        let credentials = PayPalCredentials(
            clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines),
            clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let data = try JSONEncoder().encode(credentials)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
            .posixPermissions: 0o600
        ], ofItemAtPath: url.path)
    }

    static func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

struct PayPalAccessTokenResponse: Decodable {
    let accessToken: String
}

struct PayPalSearchResponse: Decodable {
    let transactionDetails: [PayPalTransactionDetail]?
}

struct PayPalTransactionDetail: Decodable {
    let transactionInfo: PayPalTransactionInfo
    let cartInfo: PayPalCartInfo?
}

struct PayPalTransactionInfo: Decodable {
    let transactionId: String
    let transactionStatus: String?
    let customField: String?
    let invoiceId: String?
    let transactionSubject: String?
    let transactionNote: String?
}

struct PayPalCartInfo: Decodable {
    let itemDetails: [PayPalItemDetail]?
}

struct PayPalItemDetail: Decodable {
    let itemName: String?
}

struct PayPalRequestCandidate: Hashable {
    let transactionID: String
    let deviceID: String
    let deviceModel: String
    let iosVersion: String
}

enum PayPalSyncError: LocalizedError {
    case missingCredentials
    case invalidResponse
    case api(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "Add your live PayPal Client ID and Secret in Settings first."
        case .invalidResponse:
            return "PayPal returned an invalid response."
        case .api(let code, let message):
            return "PayPal error \(code): \(message)"
        }
    }
}

struct PayPalTransactionAPI {
    private let baseURL = "https://api-m.paypal.com"

    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private func accessToken(credentials: PayPalCredentials) async throws -> String {
        let clientID = credentials.clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = credentials.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty, !secret.isEmpty else { throw PayPalSyncError.missingCredentials }
        guard let url = URL(string: "\(baseURL)/v1/oauth2/token") else { throw PayPalSyncError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let raw = "\(clientID):\(secret)"
        let encoded = Data(raw.utf8).base64EncodedString()
        request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("grant_type=client_credentials".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PayPalSyncError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            throw PayPalSyncError.api(http.statusCode, String((String(data: data, encoding: .utf8) ?? "Unknown response").prefix(500)))
        }
        guard let token = try? decoder().decode(PayPalAccessTokenResponse.self, from: data).accessToken, !token.isEmpty else {
            throw PayPalSyncError.invalidResponse
        }
        return token
    }

    func fetchNextLockRequests(credentials: PayPalCredentials) async throws -> [PayPalRequestCandidate] {
        let token = try await accessToken(credentials: credentials)
        let end = Date()
        let start = Calendar(identifier: .gregorian).date(byAdding: .day, value: -30, to: end) ?? end.addingTimeInterval(-30 * 86400)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        var components = URLComponents(string: "\(baseURL)/v1/reporting/transactions")
        components?.queryItems = [
            URLQueryItem(name: "start_date", value: formatter.string(from: start)),
            URLQueryItem(name: "end_date", value: formatter.string(from: end)),
            URLQueryItem(name: "fields", value: "all"),
            URLQueryItem(name: "page_size", value: "500"),
            URLQueryItem(name: "page", value: "1")
        ]
        guard let url = components?.url else { throw PayPalSyncError.invalidResponse }

        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("true", forHTTPHeaderField: "PayPal-Enforce-ISO8601-Format")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PayPalSyncError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            throw PayPalSyncError.api(http.statusCode, String((String(data: data, encoding: .utf8) ?? "Unknown response").prefix(500)))
        }
        guard let search = try? decoder().decode(PayPalSearchResponse.self, from: data) else {
            throw PayPalSyncError.invalidResponse
        }

        var candidates: [PayPalRequestCandidate] = []
        var seen = Set<String>()
        let devicePattern = #"NS-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}"#

        for detail in search.transactionDetails ?? [] {
            let info = detail.transactionInfo
            guard info.transactionStatus == nil || info.transactionStatus == "S" else { continue }

            let custom = info.customField ?? ""
            let itemNames = (detail.cartInfo?.itemDetails ?? []).compactMap { $0.itemName }
            let haystack = ([custom, info.invoiceId ?? "", info.transactionSubject ?? "", info.transactionNote ?? ""] + itemNames)
                .joined(separator: " | ")
            let upper = haystack.uppercased()

            let customParts = custom.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            var device = ""
            var model = ""
            var ios = ""
            var looksLikeNextLock = upper.contains("NEXTLOCK") || upper.contains("NS LOCK") || upper.contains("NSLOCK")
            if upper.range(of: devicePattern, options: .regularExpression) != nil {
                looksLikeNextLock = true
            }

            if customParts.count >= 2 {
                let marker = customParts[0].uppercased().replacingOccurrences(of: " ", with: "")
                if ["NEXTLOCK", "NSLOCK"].contains(marker) {
                    looksLikeNextLock = true
                    device = customParts[1].uppercased()
                    if customParts.count > 3 { model = customParts[3] }
                    if customParts.count > 4 { ios = customParts[4] }
                }
            }

            guard looksLikeNextLock else { continue }
            if !GitHubLicenseAPI.validDevice(device),
               let range = upper.range(of: devicePattern, options: .regularExpression) {
                device = String(upper[range])
            }
            guard GitHubLicenseAPI.validDevice(device), !seen.contains(info.transactionId) else { continue }
            seen.insert(info.transactionId)
            candidates.append(PayPalRequestCandidate(
                transactionID: info.transactionId,
                deviceID: device,
                deviceModel: model,
                iosVersion: ios
            ))
        }
        return candidates
    }
}

struct LicenseFeedEvent: Decodable, Hashable {
    let id: String
    let kind: String
    let product: String?
    let productName: String?
    let package: String?
    let device: String?
    let model: String?
    let ios: String?
    let amount: String?
    let currency: String?
    let payment: String?
    let note: String?
    let at: String?
    let test: Bool?
    let activated: Bool?
}

struct LicensePayment: Codable, Equatable {
    var amount: String?
    var currency: String?
    var model: String?
    var ios: String?

    var label: String {
        guard let amount, !amount.isEmpty else { return "Paid" }
        return (currency ?? "USD") == "USD" ? "Paid $\(amount)" : "Paid \(amount) \(currency ?? "")"
    }
}

struct LicenseFeed: Decodable {
    let events: [LicenseFeedEvent]
}

/// licenses/feed.json is written by the "License PayPal Sync" GitHub workflow:
/// one event per automatic activation, test purchase, refund or payment that needs review.
struct LicenseFeedAPI {
    static let feedURL = "https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/feed.json"

    func fetch() async throws -> [LicenseFeedEvent] {
        guard let url = URL(string: "\(Self.feedURL)?t=\(Int(Date().timeIntervalSince1970))") else { throw LicenseAdminError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("NSAdmin/1.1.5", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LicenseAdminError.invalidResponse }
        if http.statusCode == 404 { return [] }
        guard (200...299).contains(http.statusCode) else {
            throw LicenseAdminError.api(http.statusCode, String((String(data: data, encoding: .utf8) ?? "").prefix(300)))
        }
        return try JSONDecoder().decode(LicenseFeed.self, from: data).events
    }
}

enum AdminAlerts {
    static let openURLNotification = Notification.Name("NSAdminOpenRequestURL")
    static let helperCheckNow = "com.nextsolution.nsadminhelper/check-now"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func statusText() async -> String {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "Allowed"
        case .denied: return "Off — turn on in Settings → Notifications → NS Admin"
        default: return "Not asked yet"
        }
    }

    /// Wakes NS Admin Helper (SpringBoard) so it checks the license feed right away.
    static func pokeHelper() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(helperCheckNow as CFString), nil, nil, true)
    }

    static func sendLocalTest() async {
        let content = UNMutableNotificationContent()
        content.title = "TEST · NS Admin alerts work"
        content.body = "Module Glass purchases will look like this. Tap to open a test request."
        content.sound = .default
        content.userInfo = ["url": "nextsolutionlicense://request?product=Module%20Glass&device=NJ-7E57-0000-0000-0000-0000-0001&package=com.nextsolution.nextaura.cc-module-backgrounds&test=1&note=Local%20notification%20test"]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false))
        try? await UNUserNotificationCenter.current().add(request)
    }
}

final class AdminAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: text) else { return }
        await MainActor.run { NotificationCenter.default.post(name: AdminAlerts.openURLNotification, object: url) }
    }
}

struct GitHubLicenseAPI {
    let owner = "zeshan0727"
    let repo = "NextJailbreak"
    let branch = "main"

    private func encodedPath(_ path: String) -> String {
        path.split(separator: "/").map { part in
            String(part).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(part)
        }.joined(separator: "/")
    }

    private func request(url: URL, token: String, method: String = "GET", body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 45
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("NSAdmin/1.1.5", forHTTPHeaderField: "User-Agent")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.httpBody = body
        return request
    }

    func loadRegistry(product: ProductConfig, token: String) async throws -> (LicenseRegistry, String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LicenseAdminError.missingToken }
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(encodedPath(product.registryPath))?ref=\(branch)") else {
            throw LicenseAdminError.invalidResponse
        }
        let (data, response) = try await URLSession.shared.data(for: request(url: url, token: trimmed))
        guard let http = response as? HTTPURLResponse else { throw LicenseAdminError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 {
                throw LicenseAdminError.api(401, "The saved GitHub token is invalid or expired. Replace it in Settings with a token that can read/write Contents in zeshan0727/NextJailbreak.")
            }
            let text = String(data: data, encoding: .utf8) ?? "Unknown response"
            throw LicenseAdminError.api(http.statusCode, String(text.prefix(600)))
        }
        let content = try JSONDecoder().decode(GitHubContentResponse.self, from: data)
        let clean = content.content.replacingOccurrences(of: "\n", with: "")
        guard let registryData = Data(base64Encoded: clean),
              let registry = try? JSONDecoder().decode(LicenseRegistry.self, from: registryData) else {
            throw LicenseAdminError.invalidRegistry
        }
        return (registry, content.sha)
    }

    func licenseToken(deviceID: String, product: ProductConfig) -> String {
        let raw = "\(deviceID)|\(product.packageID)|nextsolution-license-v1"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func isActive(deviceID: String, product: ProductConfig, token: String) async throws -> Bool {
        let (registry, _) = try await loadRegistry(product: product, token: token)
        return registry.active.map { $0.lowercased() }.contains(licenseToken(deviceID: deviceID, product: product))
    }

    func setActive(_ shouldActivate: Bool, deviceID: String, product: ProductConfig, token: String, deviceModel: String? = nil, iosVersion: String? = nil) async throws -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LicenseAdminError.missingToken }
        let device = deviceID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard Self.validDevice(device) else { throw LicenseAdminError.invalidDevice }

        for attempt in 0..<2 {
            var (registry, sha) = try await loadRegistry(product: product, token: trimmed)
            let license = licenseToken(deviceID: device, product: product)
            var active = Set(registry.active.map { $0.lowercased() })
            if shouldActivate { active.insert(license) } else { active.remove(license) }
            registry.active = Array(active).sorted()

            var records = registry.devices ?? []
            if shouldActivate {
                let cleanModel = deviceModel?.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanIOS = iosVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
                let record = LicenseDeviceRecord(
                    token: license,
                    maskedDeviceID: Self.maskedDevice(device),
                    activatedAt: ISO8601DateFormatter().string(from: Date()),
                    deviceModel: (cleanModel?.isEmpty == false ? cleanModel : nil),
                    iosVersion: (cleanIOS?.isEmpty == false ? cleanIOS : nil)
                )
                if let index = records.firstIndex(where: { $0.token.lowercased() == license }) {
                    records[index] = record
                } else {
                    records.append(record)
                }
            } else {
                records.removeAll { $0.token.lowercased() == license }
            }
            registry.devices = records.sorted { $0.maskedDeviceID < $1.maskedDeviceID }
            registry.updatedAt = ISO8601DateFormatter().string(from: Date())

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let registryData = try encoder.encode(registry)
            guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(encodedPath(product.registryPath))") else {
                throw LicenseAdminError.invalidResponse
            }
            let payload: [String: Any] = [
                "message": shouldActivate ? "Activate \(product.name) device license" : "Revoke \(product.name) device license",
                "content": registryData.base64EncodedString(),
                "sha": sha,
                "branch": branch
            ]
            let body = try JSONSerialization.data(withJSONObject: payload)
            let (responseData, response) = try await URLSession.shared.data(for: request(url: url, token: trimmed, method: "PUT", body: body))
            guard let http = response as? HTTPURLResponse else { throw LicenseAdminError.invalidResponse }
            if (200...299).contains(http.statusCode) { return shouldActivate }
            if http.statusCode == 409 && attempt == 0 { continue }
            if http.statusCode == 401 {
                throw LicenseAdminError.api(401, "The saved GitHub token is invalid or expired. Replace it in Settings with a token that can read/write Contents in zeshan0727/NextJailbreak.")
            }
            let text = String(data: responseData, encoding: .utf8) ?? "Unknown response"
            throw LicenseAdminError.api(http.statusCode, String(text.prefix(600)))
        }
        throw LicenseAdminError.invalidResponse
    }

    func revokeToken(_ licenseToken: String, product: ProductConfig, token: String) async throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LicenseAdminError.missingToken }
        let license = licenseToken.lowercased()
        guard license.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else {
            throw LicenseAdminError.invalidResponse
        }

        for attempt in 0..<2 {
            var (registry, sha) = try await loadRegistry(product: product, token: trimmed)
            registry.active = registry.active.map { $0.lowercased() }.filter { $0 != license }.sorted()
            var records = registry.devices ?? []
            records.removeAll { $0.token.lowercased() == license }
            registry.devices = records
            registry.updatedAt = ISO8601DateFormatter().string(from: Date())

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let registryData = try encoder.encode(registry)
            guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(encodedPath(product.registryPath))") else {
                throw LicenseAdminError.invalidResponse
            }
            let payload: [String: Any] = [
                "message": "Revoke \(product.name) device license",
                "content": registryData.base64EncodedString(),
                "sha": sha,
                "branch": branch
            ]
            let body = try JSONSerialization.data(withJSONObject: payload)
            let (responseData, response) = try await URLSession.shared.data(for: request(url: url, token: trimmed, method: "PUT", body: body))
            guard let http = response as? HTTPURLResponse else { throw LicenseAdminError.invalidResponse }
            if (200...299).contains(http.statusCode) { return }
            if http.statusCode == 409 && attempt == 0 { continue }
            let responseText = String(data: responseData, encoding: .utf8) ?? "Unknown response"
            throw LicenseAdminError.api(http.statusCode, String(responseText.prefix(600)))
        }
        throw LicenseAdminError.invalidResponse
    }

    /// Starts the "License PayPal Sync" workflow (needs Contents: Read and write).
    func dispatch(eventType: String, payload: [String: String] = [:], token: String) async throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LicenseAdminError.missingToken }
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/dispatches") else { throw LicenseAdminError.invalidResponse }
        let object: [String: Any] = ["event_type": eventType, "client_payload": payload]
        let body = try JSONSerialization.data(withJSONObject: object)
        let (data, response) = try await URLSession.shared.data(for: request(url: url, token: trimmed, method: "POST", body: body))
        guard let http = response as? HTTPURLResponse else { throw LicenseAdminError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            throw LicenseAdminError.api(http.statusCode, String((String(data: data, encoding: .utf8) ?? "Unknown response").prefix(400)))
        }
    }

    static func maskedDevice(_ value: String) -> String {
        let parts = value.uppercased().split(separator: "-").map(String.init)
        guard parts.count >= 3 else { return value.uppercased() }
        return ([parts[0], parts[1]] + Array(repeating: "••••", count: parts.count - 3) + [parts[parts.count - 1]]).joined(separator: "-")
    }

    static func validDevice(_ value: String) -> Bool {
        value.range(of: #"^(NS-[A-F0-9]{4}(-[A-F0-9]{4}){3}|NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5})$"#, options: .regularExpression) != nil
    }
}

enum AppTab: Hashable {
    case requests
    case devices
    case activate
    case settings
}

@MainActor
final class AppModel: ObservableObject {
    @Published var requests: [LicenseRequest] = []
    @Published var activeDevices: [ActiveDeviceItem] = []
    @Published var devicesStatus = ""
    @Published var isRefreshingDevices = false
    @Published private(set) var knownDevices: [KnownDevice] = []
    /// The admin's own iPhones (masked IDs), listed apart from customers on the Devices tab.
    @Published private(set) var myDeviceKeys: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "NSAdminMyDevicesV1") ?? ["NJ-6FC3-••••-••••-••••-••••-CD22"])
    /// Names typed by the admin, by masked device ID. They stay on this iPhone and are never uploaded.
    @Published private(set) var customerNames: [String: String] = (UserDefaults.standard.dictionary(forKey: "NSAdminCustomerNamesV1") as? [String: String]) ?? [:]
    /// Last PayPal payment per tweak and device, collected from the license feed.
    @Published private(set) var payments: [String: LicensePayment] = AppModel.loadPayments()
    @Published var selectedTab: AppTab = .requests
    @Published var selectedProduct: ProductConfig = .nextLock
    @Published var deviceID = ""
    @Published var paymentReference = ""
    @Published var operationStatus = ""
    @Published var operationIsSuccess = false
    @Published var isWorking = false
    @Published var tokenDraft = LicenseTokenStore.load()
    @Published var settingsStatus = ""
    @Published var paypalClientIDDraft = PayPalCredentialStore.load().clientID
    @Published var paypalClientSecretDraft = PayPalCredentialStore.load().clientSecret
    @Published var paypalSyncStatus = ""
    @Published var isSyncingRequests = false
    @Published var lastRequestSync: Date?
    @Published var feedStatus = ""
    @Published var automationStatus = ""
    @Published var alertStatus = ""

    private let api = GitHubLicenseAPI()
    private let paypalAPI = PayPalTransactionAPI()
    private let requestsKey = "NextSolutionLicenseAdmin.requests.v1"
    private let knownDevicesKey = "NextSolutionLicenseAdmin.knownDevices.v1"
    private let feedSeenKey = "NextSolutionLicenseAdmin.feedSeen.v1"
    private let feedAPI = LicenseFeedAPI()

    init() {
        loadRequests()
        loadKnownDevices()
        for request in requests {
            rememberDevice(request.deviceID, product: ProductConfig.all.first(where: { $0.id == request.product.lowercased() || $0.name == request.product || $0.packageID == request.packageID }) ?? ProductConfig.resolve(name: request.product, packageID: request.packageID))
        }
    }

    func isMyDevice(_ item: ActiveDeviceItem) -> Bool { myDeviceKeys.contains(item.deviceKey) }

    func setMyDevice(_ key: String, _ mine: Bool) {
        if mine { myDeviceKeys.insert(key) } else { myDeviceKeys.remove(key) }
        UserDefaults.standard.set(myDeviceKeys.sorted(), forKey: "NSAdminMyDevicesV1")
    }

    func setCustomerName(_ key: String, _ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        customerNames[key] = clean.isEmpty ? nil : clean
        UserDefaults.standard.set(customerNames, forKey: "NSAdminCustomerNamesV1")
    }

    func payment(for item: ActiveDeviceItem) -> LicensePayment? { payments["\(item.productID)|\(item.deviceKey)"] }

    private static let paymentsKey = "NSAdminPaymentsV1"

    private static func loadPayments() -> [String: LicensePayment] {
        guard let data = UserDefaults.standard.data(forKey: paymentsKey),
              let saved = try? JSONDecoder().decode([String: LicensePayment].self, from: data) else { return [:] }
        return saved
    }

    /// The feed keeps only recent events, so payments are also saved on this iPhone.
    private func recordPayments(_ events: [LicenseFeedEvent]) {
        var updated = payments
        for event in events.reversed() {
            guard event.test != true, let product = event.product, let device = event.device else { continue }
            let key = "\(product)|\(GitHubLicenseAPI.maskedDevice(device))"
            switch event.kind {
            case "paid": updated[key] = LicensePayment(amount: event.amount, currency: event.currency, model: event.model, ios: event.ios)
            case "revoked": updated[key] = nil
            default: break
            }
        }
        guard updated != payments else { return }
        payments = updated
        if let data = try? JSONEncoder().encode(updated) { UserDefaults.standard.set(data, forKey: Self.paymentsKey) }
    }

    func normalizeDevice(_ value: String) -> String {
        value.uppercased().replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func addRequest(product: ProductConfig, deviceID: String, payment: String = "", deviceModel: String = "", iosVersion: String = "",
                    state: RequestState? = nil, isTest: Bool = false, eventID: String? = nil, note: String? = nil, switchTab: Bool = true) {
        let device = normalizeDevice(deviceID)
        guard GitHubLicenseAPI.validDevice(device) else {
            operationStatus = "Invalid Device ID."
            operationIsSuccess = false
            return
        }
        rememberDevice(device, product: product)
        let cleanModel = deviceModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIOS = iosVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = requests.firstIndex(where: { $0.product == product.name && $0.deviceID == device }) {
            requests[index].receivedAt = Date()
            if !payment.isEmpty { requests[index].paymentReference = payment }
            if !cleanModel.isEmpty { requests[index].deviceModel = cleanModel }
            if !cleanIOS.isEmpty { requests[index].iosVersion = cleanIOS }
            if let state { requests[index].state = state } else if requests[index].state != .activated { requests[index].state = .pending }
            if isTest { requests[index].isTest = true }
            if let eventID { requests[index].eventID = eventID }
            if let note, !note.isEmpty { requests[index].note = note }
        } else {
            var request = LicenseRequest(
                product: product.name,
                packageID: product.packageID,
                deviceID: device,
                paymentReference: payment,
                deviceModel: cleanModel.isEmpty ? nil : cleanModel,
                iosVersion: cleanIOS.isEmpty ? nil : cleanIOS
            )
            if let state { request.state = state }
            request.isTest = isTest ? true : nil
            request.eventID = eventID
            request.note = (note?.isEmpty == false) ? note : nil
            requests.insert(request, at: 0)
        }
        saveRequests()
        if switchTab { selectedTab = .requests }
    }

    private func requestState(forKind kind: String, activated: Bool?) -> RequestState {
        switch kind.lowercased() {
        case "revoked": return .revoked
        case "review": return .pending
        default: return activated == false ? .pending : .activated
        }
    }

    /// Imports automatic activations, refunds, review items and test purchases from licenses/feed.json.
    func syncFeed(silent: Bool = false) async {
        if !silent { feedStatus = "Checking automatic activations…" }
        do {
            let events = try await feedAPI.fetch()
            recordPayments(events)
            var seenList = UserDefaults.standard.stringArray(forKey: feedSeenKey) ?? []
            var seen = Set(seenList)
            var imported = 0
            for event in events.reversed() where !seen.contains(event.id) {
                seen.insert(event.id)
                seenList.append(event.id)
                guard let device = event.device, GitHubLicenseAPI.validDevice(normalizeDevice(device)) else { continue }
                addRequest(
                    product: ProductConfig.resolve(name: event.productName ?? event.product ?? "", packageID: event.package ?? ""),
                    deviceID: device,
                    payment: event.payment ?? "",
                    deviceModel: event.model ?? "",
                    iosVersion: event.ios ?? "",
                    state: requestState(forKind: event.kind, activated: event.activated),
                    isTest: event.test == true || event.kind == "test",
                    eventID: event.id,
                    note: event.note,
                    switchTab: false
                )
                imported += 1
            }
            UserDefaults.standard.set(Array(seenList.suffix(500)), forKey: feedSeenKey)
            feedStatus = imported > 0
                ? "Imported \(imported) license event\(imported == 1 ? "" : "s") from automatic activation."
                : (silent ? feedStatus : "Automatic activations are up to date.")
        } catch {
            if !silent { feedStatus = "Could not read the license feed: \(error.localizedDescription)" }
        }
    }

    func sendTestPurchase(product: ProductConfig = .moduleGlass) async {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else { automationStatus = "Save your GitHub token first."; return }
        let target = ProductConfig.automatic.contains(product) ? product : .moduleGlass
        automationStatus = "Sending \(target.name) test purchase…"
        do {
            try await api.dispatch(eventType: "license-test", payload: ["product": target.id], token: token)
            automationStatus = "\(target.name) test purchase sent (no money). GitHub runs it in about 30–60 s, then NS Admin Helper shows the notification within a minute."
            AdminAlerts.pokeHelper()
            for delay in [45.0, 75.0, 120.0] {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    AdminAlerts.pokeHelper()
                    await self.syncFeed(silent: true)
                }
            }
        } catch {
            automationStatus = error.localizedDescription
        }
    }

    func cleanUpTestDevices() async {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else { automationStatus = "Save your GitHub token first."; return }
        do {
            try await api.dispatch(eventType: "license-cleanup-tests", token: token)
            automationStatus = "Clean-up sent. Every NJ-7E57 test device is revoked in about a minute."
            requests.removeAll { $0.isTest == true }
            saveRequests()
        } catch {
            automationStatus = error.localizedDescription
        }
    }

    func refreshAlertStatus() async {
        alertStatus = await AdminAlerts.statusText()
    }

    func allowAlerts() async {
        _ = await AdminAlerts.requestPermission()
        await refreshAlertStatus()
    }

    func sendLocalAlertTest() async {
        _ = await AdminAlerts.requestPermission()
        await AdminAlerts.sendLocalTest()
        await refreshAlertStatus()
        alertStatus += " · test arrives in 3 s"
    }

    func handle(url: URL) {
        guard url.scheme?.lowercased() == "nextsolutionlicense",
              url.host?.lowercased() == "request",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let values = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let device = normalizeDevice(values["device"] ?? values["device_id"] ?? "")
        let name = values["product"] ?? "NextLock"
        let package = values["package"] ?? ""
        let payment = values["payment"] ?? values["transaction_id"] ?? ""
        let deviceModel = values["model"] ?? ""
        let iosVersion = values["ios"] ?? values["os"] ?? ""
        let product = ProductConfig.resolve(name: name, packageID: package)
        let state = values["state"].flatMap { RequestState(rawValue: $0.lowercased()) }
        let isTest = ["1", "true", "yes"].contains((values["test"] ?? "").lowercased())
        let eventID = values["event"].flatMap { $0.isEmpty ? nil : $0 }
        if let eventID {
            var seen = UserDefaults.standard.stringArray(forKey: feedSeenKey) ?? []
            if !seen.contains(eventID) { seen.append(eventID); UserDefaults.standard.set(Array(seen.suffix(500)), forKey: feedSeenKey) }
        }
        addRequest(product: product, deviceID: device, payment: payment, deviceModel: deviceModel, iosVersion: iosVersion,
                   state: state, isTest: isTest, eventID: eventID, note: values["note"])
    }

    func importClipboard() {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            operationStatus = "Clipboard is empty."
            operationIsSuccess = false
            return
        }
        if let url = URL(string: text), url.scheme?.lowercased() == "nextsolutionlicense" {
            handle(url: url)
            return
        }
        if let url = URL(string: text), url.host == "nextjailbreak.com", let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let values = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            let product = ProductConfig.resolve(name: values["product"] ?? "", packageID: values["package"] ?? "")
            addRequest(
                product: product,
                deviceID: values["device"] ?? values["device_id"] ?? "",
                payment: values["payment"] ?? values["transaction_id"] ?? "",
                deviceModel: values["model"] ?? "",
                iosVersion: values["ios"] ?? values["os"] ?? ""
            )
            return
        }
        let pattern = #"(NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}|NS-[A-F0-9]{4}(-[A-F0-9]{4}){3})"#
        if let range = text.uppercased().range(of: pattern, options: .regularExpression) {
            addRequest(product: .nextLock, deviceID: String(text.uppercased()[range]))
        } else {
            operationStatus = "No valid Device ID found in clipboard."
            operationIsSuccess = false
        }
    }

    func prefill(_ request: LicenseRequest) {
        selectedProduct = ProductConfig.all.first(where: { $0.name == request.product || $0.packageID == request.packageID }) ?? ProductConfig.resolve(name: request.product, packageID: request.packageID)
        deviceID = request.deviceID
        paymentReference = request.paymentReference
        operationStatus = ""
        selectedTab = .activate
    }

    func delete(_ request: LicenseRequest) {
        requests.removeAll { $0.id == request.id }
        saveRequests()
    }

    func performActivation(activate: Bool) async {
        let device = normalizeDevice(deviceID)
        guard GitHubLicenseAPI.validDevice(device) else {
            operationStatus = "Invalid Device ID."
            operationIsSuccess = false
            return
        }
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else {
            operationStatus = "Add your GitHub token in Settings first."
            operationIsSuccess = false
            selectedTab = .settings
            return
        }
        isWorking = true
        operationStatus = activate ? "Activating…" : "Revoking…"
        do {
            let requestDetails = requests.first(where: { $0.deviceID == device && $0.product == selectedProduct.name })
            _ = try await api.setActive(
                activate,
                deviceID: device,
                product: selectedProduct,
                token: token,
                deviceModel: requestDetails?.deviceModel,
                iosVersion: requestDetails?.iosVersion
            )
            rememberDevice(device, product: selectedProduct)
            updateActiveSnapshot(
                deviceID: device,
                product: selectedProduct,
                activate: activate,
                deviceModel: requestDetails?.deviceModel,
                iosVersion: requestDetails?.iosVersion
            )
            operationStatus = activate ? "Activated successfully." : "License revoked successfully."
            operationIsSuccess = true
            if let index = requests.firstIndex(where: { $0.deviceID == device && $0.product == selectedProduct.name }) {
                requests[index].state = activate ? .activated : .revoked
                if !paymentReference.isEmpty { requests[index].paymentReference = paymentReference }
                saveRequests()
            }
        } catch {
            operationStatus = error.localizedDescription
            operationIsSuccess = false
        }
        isWorking = false
    }

    func checkActivation() async {
        let device = normalizeDevice(deviceID)
        guard GitHubLicenseAPI.validDevice(device) else {
            operationStatus = "Invalid Device ID."
            operationIsSuccess = false
            return
        }
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else {
            operationStatus = "Add your GitHub token in Settings first."
            operationIsSuccess = false
            selectedTab = .settings
            return
        }
        isWorking = true
        operationStatus = "Checking…"
        do {
            let active = try await api.isActive(deviceID: device, product: selectedProduct, token: token)
            rememberDevice(device, product: selectedProduct)
            updateActiveSnapshot(deviceID: device, product: selectedProduct, activate: active)
            operationStatus = active ? "This device is ACTIVE." : "This device is NOT active."
            operationIsSuccess = active
        } catch {
            operationStatus = error.localizedDescription
            operationIsSuccess = false
        }
        isWorking = false
    }

    func rememberDevice(_ value: String, product: ProductConfig) {
        let device = normalizeDevice(value)
        guard GitHubLicenseAPI.validDevice(device) else { return }
        if let index = knownDevices.firstIndex(where: { $0.productID == product.id && $0.deviceID == device }) {
            knownDevices[index].lastSeen = Date()
            knownDevices[index].product = product.name
            knownDevices[index].packageID = product.packageID
        } else {
            knownDevices.append(KnownDevice(
                productID: product.id,
                product: product.name,
                packageID: product.packageID,
                deviceID: device,
                lastSeen: Date()
            ))
        }
        saveKnownDevices()
    }

    private func updateActiveSnapshot(deviceID: String, product: ProductConfig, activate: Bool, deviceModel: String? = nil, iosVersion: String? = nil) {
        let device = normalizeDevice(deviceID)
        let license = api.licenseToken(deviceID: device, product: product).lowercased()
        if activate {
            let item = ActiveDeviceItem(
                id: "\(product.id)|\(license)",
                productID: product.id,
                product: product.name,
                packageID: product.packageID,
                licenseToken: license,
                displayDeviceID: device,
                rawDeviceID: device,
                activatedAt: ISO8601DateFormatter().string(from: Date()),
                deviceModel: deviceModel,
                iosVersion: iosVersion
            )
            activeDevices.removeAll { $0.id == item.id }
            activeDevices.insert(item, at: 0)
        } else {
            activeDevices.removeAll { $0.productID == product.id && $0.licenseToken == license }
        }
        devicesStatus = "\(activeDevices.count) active device\(activeDevices.count == 1 ? "" : "s")."
    }

    func refreshActiveDevices(showStatus: Bool = true) async {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else {
            devicesStatus = "Add your GitHub token in Settings first."
            if showStatus { selectedTab = .settings }
            return
        }
        isRefreshingDevices = true
        if showStatus { devicesStatus = "Refreshing active devices…" }
        do {
            var items: [ActiveDeviceItem] = []
            for product in ProductConfig.all {
                let (registry, _) = try await api.loadRegistry(product: product, token: token)
                let recordsByToken = Dictionary(uniqueKeysWithValues: (registry.devices ?? []).map { ($0.token.lowercased(), $0) })
                for license in Set(registry.active.map { $0.lowercased() }).sorted() {
                    let known = knownDevices.first { known in
                        known.productID == product.id && api.licenseToken(deviceID: known.deviceID, product: product).lowercased() == license
                    }
                    let record = recordsByToken[license]
                    let display: String
                    if let known {
                        display = known.deviceID
                    } else if let record, !record.maskedDeviceID.isEmpty {
                        display = record.maskedDeviceID
                    } else {
                        display = "Legacy device · \(String(license.prefix(10)))…"
                    }
                    items.append(ActiveDeviceItem(
                        id: "\(product.id)|\(license)",
                        productID: product.id,
                        product: product.name,
                        packageID: product.packageID,
                        licenseToken: license,
                        displayDeviceID: display,
                        rawDeviceID: known?.deviceID,
                        activatedAt: record?.activatedAt,
                        deviceModel: record?.deviceModel,
                        iosVersion: record?.iosVersion
                    ))
                }
            }
            if let events = try? await feedAPI.fetch() { recordPayments(events) }
            activeDevices = items.sorted {
                if $0.product == $1.product { return $0.displayDeviceID < $1.displayDeviceID }
                return $0.product < $1.product
            }
            devicesStatus = "\(activeDevices.count) active device\(activeDevices.count == 1 ? "" : "s")."
        } catch {
            devicesStatus = error.localizedDescription
        }
        isRefreshingDevices = false
    }

    func revokeActiveDevice(_ item: ActiveDeviceItem) async {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else {
            devicesStatus = "Add your GitHub token in Settings first."
            selectedTab = .settings
            return
        }
        guard let product = ProductConfig.all.first(where: { $0.id == item.productID }) else {
            devicesStatus = "Unknown tweak configuration."
            return
        }
        isWorking = true
        devicesStatus = "Revoking \(item.displayDeviceID)…"
        do {
            try await api.revokeToken(item.licenseToken, product: product, token: token)
            activeDevices.removeAll { $0.id == item.id }
            if let raw = item.rawDeviceID,
               let index = requests.firstIndex(where: { $0.deviceID == raw && $0.product == product.name }) {
                requests[index].state = .revoked
                saveRequests()
            }
            devicesStatus = "Revoked successfully. \(activeDevices.count) active device\(activeDevices.count == 1 ? "" : "s") remaining."
        } catch {
            devicesStatus = error.localizedDescription
        }
        isWorking = false
    }

    func savePayPalCredentials() {
        do {
            try PayPalCredentialStore.save(clientID: paypalClientIDDraft, clientSecret: paypalClientSecretDraft)
            let saved = PayPalCredentialStore.load()
            paypalClientIDDraft = saved.clientID
            paypalClientSecretDraft = saved.clientSecret
            paypalSyncStatus = saved.clientID.isEmpty || saved.clientSecret.isEmpty
                ? "PayPal credentials are incomplete."
                : "PayPal credentials saved in Protected App Storage."
        } catch {
            paypalSyncStatus = "Could not save PayPal credentials: \(error.localizedDescription)"
        }
    }

    func clearPayPalCredentials() {
        PayPalCredentialStore.clear()
        paypalClientIDDraft = ""
        paypalClientSecretDraft = ""
        paypalSyncStatus = "PayPal credentials removed."
    }

    func syncPayPalRequests(silent: Bool = false) async {
        let credentials = PayPalCredentialStore.load()
        guard !credentials.clientID.isEmpty, !credentials.clientSecret.isEmpty else {
            if !silent { paypalSyncStatus = "Add your live PayPal Client ID and Secret in Settings first." }
            return
        }

        isSyncingRequests = true
        if !silent { paypalSyncStatus = "Checking completed PayPal payments…" }
        do {
            let candidates = try await paypalAPI.fetchNextLockRequests(credentials: credentials)
            var imported = 0
            for candidate in candidates {
                let alreadyKnown = requests.contains {
                    $0.paymentReference == candidate.transactionID
                        || ($0.product == ProductConfig.nextLock.name && $0.deviceID == normalizeDevice(candidate.deviceID))
                }
                if !alreadyKnown { imported += 1 }
                addRequest(
                    product: .nextLock,
                    deviceID: candidate.deviceID,
                    payment: candidate.transactionID,
                    deviceModel: candidate.deviceModel,
                    iosVersion: candidate.iosVersion
                )
            }
            lastRequestSync = Date()
            paypalSyncStatus = imported > 0
                ? "Imported \(imported) new paid NextLock request\(imported == 1 ? "" : "s")."
                : "PayPal synced successfully, but no new paid NextLock request with a valid NS Device ID was found. Payments can take up to about three hours to appear in Transaction Search."
        } catch {
            if !silent { paypalSyncStatus = error.localizedDescription }
        }
        isSyncingRequests = false
    }

    func saveToken() {
        let result = LicenseTokenStore.save(tokenDraft)
        if result.success {
            tokenDraft = LicenseTokenStore.load()
            if tokenDraft.isEmpty {
                settingsStatus = "Token removed."
            } else if result.detail.isEmpty {
                settingsStatus = "Token saved securely in \(result.backend)."
            } else {
                settingsStatus = "Token saved in \(result.backend). \(result.detail)"
            }
        } else {
            settingsStatus = result.detail
        }
    }

    func clearToken() {
        _ = LicenseTokenStore.delete()
        tokenDraft = ""
        settingsStatus = "Token removed."
    }

    func testConnection() async {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else { settingsStatus = "Save a GitHub token first."; return }
        isWorking = true
        do {
            var counts: [String] = []
            for product in ProductConfig.all {
                let (registry, _) = try await api.loadRegistry(product: product, token: token)
                counts.append("\(product.name): \(registry.active.count)")
            }
            settingsStatus = "Connected. " + counts.joined(separator: " · ")
        } catch {
            settingsStatus = error.localizedDescription
        }
        isWorking = false
    }

    private func loadKnownDevices() {
        guard let data = UserDefaults.standard.data(forKey: knownDevicesKey),
              let decoded = try? JSONDecoder().decode([KnownDevice].self, from: data) else { return }
        knownDevices = decoded
    }

    private func saveKnownDevices() {
        if let data = try? JSONEncoder().encode(knownDevices) {
            UserDefaults.standard.set(data, forKey: knownDevicesKey)
        }
    }

    private func loadRequests() {
        guard let data = UserDefaults.standard.data(forKey: requestsKey),
              let decoded = try? JSONDecoder().decode([LicenseRequest].self, from: data) else { return }
        requests = decoded.sorted { $0.receivedAt > $1.receivedAt }
    }

    private func saveRequests() {
        if let data = try? JSONEncoder().encode(requests) {
            UserDefaults.standard.set(data, forKey: requestsKey)
        }
    }
}

@main
struct NextSolutionLicenseAdminApp: App {
    @UIApplicationDelegateAdaptor(AdminAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { model.handle(url: $0) }
                .onReceive(NotificationCenter.default.publisher(for: AdminAlerts.openURLNotification)) { note in
                    if let url = note.object as? URL { model.handle(url: url) }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView(selection: $model.selectedTab) {
            RequestsView()
                .tabItem { Label("Requests", systemImage: "tray.full") }
                .tag(AppTab.requests)
            ActiveDevicesView()
                .tabItem { Label("Devices", systemImage: "iphone") }
                .tag(AppTab.devices)
            ActivationView()
                .tabItem { Label("Activate", systemImage: "checkmark.shield") }
                .tag(AppTab.activate)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .tint(.indigo)
        .task {
            // Asking once puts NS Admin in Settings → Notifications, which NS Admin Helper needs.
            _ = await AdminAlerts.requestPermission()
            await model.refreshAlertStatus()
            await model.syncFeed(silent: true)
            await model.syncPayPalRequests(silent: true)
        }
    }
}

struct RequestsView: View {
    @EnvironmentObject var model: AppModel

    private var pending: [LicenseRequest] { model.requests.filter { $0.state == .pending } }
    private var completed: [LicenseRequest] { model.requests.filter { $0.state != .pending } }

    var body: some View {
        NavigationStack {
            List {
                if !model.paypalSyncStatus.isEmpty || model.lastRequestSync != nil {
                    Section("PayPal Sync") {
                        if model.isSyncingRequests {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Checking payments…")
                            }
                        }
                        if !model.paypalSyncStatus.isEmpty {
                            Text(model.paypalSyncStatus)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let synced = model.lastRequestSync {
                            LabeledContent("Last Sync", value: synced.formatted(date: .abbreviated, time: .shortened))
                                .font(.footnote)
                        }
                    }
                }

                if !model.feedStatus.isEmpty {
                    Section("Automatic Activation") {
                        Text(model.feedStatus)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if pending.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "tray")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text("No pending requests")
                                .font(.headline)
                            Text("Paid licenses of every tweak activate automatically and appear in History. Pull to refresh, or import a request link from the clipboard.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }
                } else {
                    Section("Pending") {
                        ForEach(pending) { request in
                            RequestRow(request: request)
                        }
                    }
                }

                if !completed.isEmpty {
                    Section("History") {
                        ForEach(completed.prefix(40)) { request in
                            RequestRow(request: request)
                        }
                    }
                }
            }
            .navigationTitle("License Requests")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await model.syncFeed()
                            await model.syncPayPalRequests()
                        }
                    } label: {
                        if model.isSyncingRequests {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(model.isSyncingRequests)
                    .accessibilityLabel("Sync paid PayPal requests")

                    Button {
                        model.importClipboard()
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                    }
                    .accessibilityLabel("Import request from clipboard")
                }
            }
            .refreshable {
                await model.syncFeed()
                await model.syncPayPalRequests()
            }
        }
    }
}

struct RequestRow: View {
    @EnvironmentObject var model: AppModel
    let request: LicenseRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(request.product).font(.headline)
                if request.isTest == true {
                    Text("TEST")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.purple.opacity(0.25)))
                        .foregroundStyle(.purple)
                }
                Spacer()
                Text(request.state.rawValue.capitalized)
                    .font(.caption.bold())
                    .foregroundStyle(request.state == .activated ? .green : request.state == .revoked ? .red : .orange)
            }
            Text(request.deviceID)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .textSelection(.enabled)
            if let modelName = request.deviceModel, !modelName.isEmpty {
                Label(modelName, systemImage: "iphone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let ios = request.iosVersion, !ios.isEmpty {
                Label("iOS \(ios)", systemImage: "gearshape.2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !request.paymentReference.isEmpty {
                Label(request.paymentReference, systemImage: "creditcard")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let note = request.note, !note.isEmpty {
                Label(note, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(request.receivedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack {
                Button("Copy ID") { UIPasteboard.general.string = request.deviceID }
                    .buttonStyle(.bordered)
                Button(request.state == .pending ? "Review" : "Open") { model.prefill(request) }
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button(role: .destructive) { model.delete(request) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 5)
    }
}

extension ProductConfig {
    var iconURL: URL? {
        switch id {
        case "nextnotify": return URL(string: "https://nextjailbreak.com/icons/next-notify.png")
        case "moduleglass": return URL(string: "https://nextjailbreak.com/icons/nextaura/cc-module-backgrounds.png")
        case "quickfloat": return URL(string: "https://nextjailbreak.com/icons/quickfloat-folders.png")
        case "nextlock": return URL(string: "https://nextjailbreak.com/NextLockIcon.png")
        case "rotor": return URL(string: "https://nextjailbreak.com/icons/rotor.png")
        case "nextcontrol": return URL(string: "https://nextjailbreak.com/icons/next-control.png")
        case "nextsettings": return URL(string: "https://nextjailbreak.com/icons/next-settings.png")
        default: return nil
        }
    }

    var activationLabel: String {
        ProductConfig.automatic.contains { $0.id == id } ? "automatic" : "approved by you"
    }
}

func shortActivationDate(_ value: String) -> String {
    let parser = ISO8601DateFormatter()
    guard let date = parser.date(from: value) else { return value }
    let formatter = DateFormatter()
    formatter.dateFormat = "MMM d, yyyy"
    return formatter.string(from: date)
}

/// "iPhone13,2" -> "iPhone 12". Unknown identifiers are shown as they are.
func deviceDisplayName(_ identifier: String) -> String {
    let names: [String: String] = [
        "iPhone8,1": "iPhone 6s", "iPhone8,2": "iPhone 6s Plus", "iPhone8,4": "iPhone SE",
        "iPhone9,1": "iPhone 7", "iPhone9,3": "iPhone 7", "iPhone9,2": "iPhone 7 Plus", "iPhone9,4": "iPhone 7 Plus",
        "iPhone10,1": "iPhone 8", "iPhone10,4": "iPhone 8", "iPhone10,2": "iPhone 8 Plus", "iPhone10,5": "iPhone 8 Plus",
        "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X", "iPhone11,2": "iPhone XS",
        "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE 2",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE 3", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e"
    ]
    return names[identifier] ?? identifier
}

/// Every revoke in NS Admin goes through this: the action runs only after "confirm" is typed.
struct RevokeRequest: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let warning: String
    let action: () async -> Void
}

struct RevokeConfirmSheet: View {
    let request: RevokeRequest
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    private var confirmed: Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "confirm"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(request.title).font(.title3.bold())
                        Text(request.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    Label(request.warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Section {
                    TextField("confirm", text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                } header: {
                    Text("Type confirm to revoke")
                } footer: {
                    Text("Revoke stays greyed out until \u{201C}confirm\u{201D} is typed.")
                }
                Section {
                    Button(role: .destructive) {
                        let action = request.action
                        dismiss()
                        Task { await action() }
                    } label: {
                        Label("Revoke", systemImage: "xmark.shield.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!confirmed)
                }
            }
            .navigationTitle("Confirm Revoke")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct DeviceGroup: Identifiable {
    let product: ProductConfig
    let items: [ActiveDeviceItem]
    var id: String { product.id }
}

struct MyDevice: Identifiable {
    let id: String
    let items: [ActiveDeviceItem]
}

/// One customer iPhone with every tweak it has.
struct CustomerDevice: Identifiable {
    let id: String
    let items: [ActiveDeviceItem]

    var latest: String { items.compactMap(\.activatedAt).max() ?? "" }
    var isTest: Bool { id.hasPrefix("NJ-7E57-") }
}

struct ActiveDevicesView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("NSAdminDevicesByCustomer") private var byCustomer = false
    @State private var openCustomers: Set<String>?
    @State private var naming: CustomerDevice?
    @State private var nameDraft = ""
    @State private var collapsed: Set<String> = []
    @State private var revokeRequest: RevokeRequest?

    private var customers: [ActiveDeviceItem] { model.activeDevices.filter { !model.isMyDevice($0) } }

    private var myDevices: [MyDevice] {
        Dictionary(grouping: model.activeDevices.filter { model.isMyDevice($0) }, by: \.deviceKey)
            .map { MyDevice(id: $0.key, items: $0.value.sorted { $0.product < $1.product }) }
            .sorted { $0.id < $1.id }
    }

    private var groups: [DeviceGroup] {
        let others = customers
        return ProductConfig.all
            .sorted { $0.name < $1.name }
            .map { product in DeviceGroup(product: product, items: others.filter { $0.productID == product.id }) }
            .filter { !$0.items.isEmpty }
    }

    /// Newest activation first; test devices are listed apart and not counted.
    private var customerDevices: [CustomerDevice] {
        Dictionary(grouping: customers, by: \.deviceKey)
            .map { CustomerDevice(id: $0.key, items: $0.value.sorted { ($0.activatedAt ?? "", $1.product) > ($1.activatedAt ?? "", $0.product) }) }
            .sorted { ($0.latest, $1.id) > ($1.latest, $0.id) }
    }

    private func isOpen(_ customer: CustomerDevice, in list: [CustomerDevice]) -> Bool {
        openCustomers?.contains(customer.id) ?? list.prefix(2).contains { $0.id == customer.id }
    }

    private func toggleCustomer(_ customer: CustomerDevice, in list: [CustomerDevice]) {
        var open = openCustomers ?? Set(list.prefix(2).map(\.id))
        if open.contains(customer.id) { open.remove(customer.id) } else { open.insert(customer.id) }
        openCustomers = open
    }

    @ViewBuilder
    private var customerSections: some View {
        let everyone = customerDevices
        let real = everyone.filter { !$0.isTest }
        let tests = everyone.filter { $0.isTest }
        let licenses = real.reduce(0) { $0 + $1.items.count }
        Section {
            Text(real.isEmpty
                 ? "No customer licenses yet"
                 : "\(real.count) customer\(real.count == 1 ? "" : "s") \u{00B7} \(licenses) license\(licenses == 1 ? "" : "s") \u{00B7} newest first")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        } header: {
            Text("Customers").textCase(nil)
        } footer: {
            if !real.isEmpty {
                Text("Press and hold a customer to add a name. Names stay on this iPhone.")
            }
        }
        ForEach(real) { customer in customerSection(customer, in: real) }
        if !tests.isEmpty {
            Section {
                Text("\(tests.count) test device\(tests.count == 1 ? "" : "s"), not counted as customers")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Test Devices").textCase(nil)
            }
            ForEach(tests) { customer in customerSection(customer, in: real) }
        }
    }

    private func customerSection(_ customer: CustomerDevice, in list: [CustomerDevice]) -> some View {
        let open = isOpen(customer, in: list)
        return Section {
            Button {
                withAnimation { toggleCustomer(customer, in: list) }
            } label: {
                CustomerHeader(customer: customer, expanded: open)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    nameDraft = model.customerNames[customer.id] ?? ""
                    naming = customer
                } label: {
                    Label(model.customerNames[customer.id] == nil ? "Add Name" : "Edit Name", systemImage: "pencil")
                }
                Button {
                    UIPasteboard.general.string = customer.items.compactMap(\.rawDeviceID).first ?? customer.id
                } label: {
                    Label("Copy ID", systemImage: "doc.on.doc")
                }
                Button {
                    withAnimation { model.setMyDevice(customer.id, true) }
                } label: {
                    Label("This is mine", systemImage: "iphone")
                }
            }
            if open {
                ForEach(customer.items) { item in
                    CustomerTweakRow(item: item) { askToRevoke(item) }
                }
            }
        }
    }

    @ViewBuilder
    private var tweakSections: some View {
        Section {
            Text(customers.isEmpty
                 ? "No customer licenses yet"
                 : "\(customers.count) active \u{00B7} \(groups.count) tweak\(groups.count == 1 ? "" : "s")")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        } header: {
            Text("Customers").textCase(nil)
        } footer: {
            if !customers.isEmpty {
                Text("Press and hold a device to mark it as yours.")
            }
        }
        ForEach(groups) { group in
            Section {
                Button {
                    withAnimation { toggle(group.id) }
                } label: {
                    TweakGroupHeader(product: group.product, count: group.items.count, expanded: !collapsed.contains(group.id))
                }
                .buttonStyle(.plain)
                if !collapsed.contains(group.id) {
                    ForEach(group.items) { item in
                        ActiveDeviceRow(item: item) { askToRevoke(item) }
                            .contextMenu {
                                Button {
                                    withAnimation { model.setMyDevice(item.deviceKey, true) }
                                } label: {
                                    Label("This is mine", systemImage: "iphone")
                                }
                                Button {
                                    UIPasteboard.general.string = item.rawDeviceID ?? item.displayDeviceID
                                } label: {
                                    Label("Copy ID", systemImage: "doc.on.doc")
                                }
                            }
                    }
                }
            }
        }
    }

    private func toggle(_ id: String) {
        if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
    }

    private func askToRevoke(_ item: ActiveDeviceItem) {
        let details = [item.deviceModel, item.iosVersion.map { "iOS \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }
        revokeRequest = RevokeRequest(
            title: "Revoke \(item.product)?",
            detail: ([item.displayDeviceID] + details).joined(separator: " \u{00B7} "),
            warning: "\(item.product) turns off on this iPhone at its next license check. To undo it, you'd have to activate this Device ID again.",
            action: { await model.revokeActiveDevice(item) }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if model.activeDevices.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "iphone.slash")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text(model.isRefreshingDevices ? "Refreshing\u{2026}" : "No active devices")
                                .font(.headline)
                            Text("Pull to refresh. Active licenses are read directly from the Next Jailbreak registry.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }
                } else {
                    Section {
                        Picker("Group by", selection: $byCustomer) {
                            Text("By Tweak").tag(false)
                            Text("By Customer").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                    ForEach(myDevices) { device in
                        MyDeviceSection(device: device, onRevoke: askToRevoke)
                    }
                    if byCustomer { customerSections } else { tweakSections }
                }

                if !model.devicesStatus.isEmpty {
                    Section("Status") {
                        HStack(spacing: 10) {
                            if model.isRefreshingDevices || model.isWorking { ProgressView() }
                            Text(model.devicesStatus)
                        }
                    }
                }

                Section {
                    Text("Full Device IDs stay only inside NS Admin. The public license registry stores SHA-256 activation tokens plus a masked display ID for new activations. Legacy licenses can still be revoked directly by token.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Active Devices")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.refreshActiveDevices() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.isRefreshingDevices || model.isWorking)
                    .accessibilityLabel("Refresh active devices")
                }
            }
            .refreshable { await model.refreshActiveDevices() }
            .task {
                if model.activeDevices.isEmpty {
                    await model.refreshActiveDevices(showStatus: false)
                }
            }
            .sheet(item: $revokeRequest) { request in
                RevokeConfirmSheet(request: request)
            }
            .alert("Customer Name", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { customer in
                TextField("Name", text: $nameDraft)
                Button("Save") { model.setCustomerName(customer.id, nameDraft) }
                Button("Cancel", role: .cancel) { }
            } message: { customer in
                Text("\(customer.id)\nSaved only on this iPhone. Leave it empty to remove the name.")
            }
        }
    }
}

struct CustomerHeader: View {
    @EnvironmentObject var model: AppModel
    let customer: CustomerDevice
    let expanded: Bool

    private var name: String? { model.customerNames[customer.id] }

    private var details: String {
        let paid = customer.items.compactMap { model.payment(for: $0) }
        let device = customer.items.compactMap(\.deviceModel).first { !$0.isEmpty } ?? paid.compactMap(\.model).first { !$0.isEmpty }
        let ios = customer.items.compactMap(\.iosVersion).first { !$0.isEmpty } ?? paid.compactMap(\.ios).first { !$0.isEmpty }
        return [device.map(deviceDisplayName) ?? "Model not recorded", ios.map { "iOS \($0)" }]
            .compactMap { $0 }
            .joined(separator: " \u{00B7} ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: customer.isTest ? "testtube.2" : "person.fill")
                .font(.body)
                .foregroundStyle(customer.isTest ? Color.purple : Color.indigo)
                .frame(width: 34, height: 34)
                .background((customer.isTest ? Color.purple : Color.indigo).opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                if let name {
                    Text(name).font(.headline).lineLimit(1)
                    Text(customer.id)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(customer.id)
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text("\(customer.items.count)")
                .font(.subheadline.bold())
                .foregroundStyle(.green)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14), in: Capsule())
            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

struct CustomerTweakRow: View {
    @EnvironmentObject var model: AppModel
    let item: ActiveDeviceItem
    let onRevoke: () -> Void

    private var iconURL: URL? { ProductConfig.all.first { $0.id == item.productID }?.iconURL }

    var body: some View {
        let payment = model.payment(for: item)
        HStack(spacing: 10) {
            AsyncImage(url: iconURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.secondary.opacity(0.2))
            }
            .frame(width: 28, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.product).font(.subheadline.weight(.semibold))
                HStack(spacing: 4) {
                    if let date = item.activatedAt {
                        Text(shortActivationDate(date) + " \u{00B7}").foregroundStyle(.secondary)
                    }
                    Text(payment?.label ?? (item.deviceKey.hasPrefix("NJ-7E57-") ? "Test" : "Activated by you"))
                        .foregroundStyle(payment == nil ? Color.secondary : Color.green)
                }
                .font(.caption)
            }
            Spacer(minLength: 6)
            Button(role: .destructive, action: onRevoke) { Text("Revoke") }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.isWorking)
        }
        .padding(.vertical, 2)
    }
}

/// One of the admin's own iPhones with every tweak it has, kept out of the customer lists.
struct MyDeviceSection: View {
    @EnvironmentObject var model: AppModel
    let device: MyDevice
    let onRevoke: (ActiveDeviceItem) -> Void

    private var summary: String {
        let model = device.items.compactMap(\.deviceModel).first { !$0.isEmpty }
        let ios = device.items.compactMap(\.iosVersion).first { !$0.isEmpty }.map { "iOS \($0)" }
        let count = "\(device.items.count) tweak\(device.items.count == 1 ? "" : "s") active"
        return [model, ios, count].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "iphone")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 34, height: 34)
                    .background(Color.indigo.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.id)
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
            .contextMenu {
                Button {
                    withAnimation { model.setMyDevice(device.id, false) }
                } label: {
                    Label("Move to Customers", systemImage: "person.2")
                }
                Button {
                    UIPasteboard.general.string = device.items.compactMap(\.rawDeviceID).first ?? device.id
                } label: {
                    Label("Copy ID", systemImage: "doc.on.doc")
                }
            }
            ForEach(device.items) { item in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.product).font(.subheadline.weight(.semibold))
                        if let date = item.activatedAt {
                            Text(shortActivationDate(date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 6)
                    Button(role: .destructive) { onRevoke(item) } label: { Text("Revoke") }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.isWorking)
                }
                .padding(.vertical, 2)
            }
        } header: {
            HStack {
                Text("My iPhone")
                Spacer()
                Text("Not counted as a customer")
            }
            .textCase(nil)
        }
    }
}

struct TweakGroupHeader: View {
    let product: ProductConfig
    let count: Int
    let expanded: Bool

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: product.iconURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.secondary.opacity(0.2))
            }
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name).font(.headline)
                Text("\(product.price) \u{00B7} \(product.activationLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(count)")
                .font(.subheadline.bold())
                .foregroundStyle(.green)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14), in: Capsule())
            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

struct ActiveDeviceRow: View {
    @EnvironmentObject var model: AppModel
    let item: ActiveDeviceItem
    let onRevoke: () -> Void

    private var details: [String] {
        [item.deviceModel, item.iosVersion.map { "iOS \($0)" }, item.activatedAt.map(shortActivationDate)]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayDeviceID)
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                if !details.isEmpty {
                    Text(details.joined(separator: " \u{00B7} "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if item.rawDeviceID == nil {
                    Text(item.displayDeviceID.hasPrefix("Legacy") ? "Legacy activation \u{00B7} raw Device ID was never stored" : "Device ID masked in public registry")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            VStack(spacing: 6) {
                Button(role: .destructive, action: onRevoke) {
                    Text("Revoke")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.isWorking)
                if let raw = item.rawDeviceID {
                    Button("Copy ID") { UIPasteboard.general.string = raw }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

struct ActivationView: View {
    @EnvironmentObject var model: AppModel
    @State private var revokeRequest: RevokeRequest?

    var body: some View {
        NavigationStack {
            Form {
                Section("License") {
                    Picker("Tweak", selection: $model.selectedProduct) {
                        ForEach(ProductConfig.all) { product in
                            Text("\(product.name) · \(product.price)").tag(product)
                        }
                        // A request for a tweak this version doesn't know yet can still be activated.
                        if !ProductConfig.all.contains(model.selectedProduct) {
                            Text(model.selectedProduct.name).tag(model.selectedProduct)
                        }
                    }
                    TextField("NJ-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $model.deviceID)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("PayPal reference (optional)", text: $model.paymentReference)
                        .autocorrectionDisabled()
                }

                Section {
                    Button {
                        Task { await model.performActivation(activate: true) }
                    } label: {
                        Label("Activate Device", systemImage: "checkmark.shield.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(model.isWorking)

                    Button {
                        Task { await model.checkActivation() }
                    } label: {
                        Label("Check Activation", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(model.isWorking)

                    Button(role: .destructive) {
                        let product = model.selectedProduct
                        let device = model.deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
                        revokeRequest = RevokeRequest(
                            title: "Revoke \(product.name)?",
                            detail: device.isEmpty ? "No Device ID entered" : device,
                            warning: "\(product.name) turns off on that iPhone at its next license check. To undo it, you'd have to activate this Device ID again.",
                            action: { await model.performActivation(activate: false) }
                        )
                    } label: {
                        Label("Revoke Device", systemImage: "xmark.shield.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(model.isWorking)
                    .sheet(item: $revokeRequest) { request in
                        RevokeConfirmSheet(request: request)
                    }
                }

                if !model.operationStatus.isEmpty {
                    Section("Result") {
                        HStack(alignment: .top, spacing: 10) {
                            if model.isWorking {
                                ProgressView()
                            } else {
                                Image(systemName: model.operationIsSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(model.operationIsSuccess ? .green : .orange)
                            }
                            Text(model.operationStatus)
                        }
                    }
                }

                Section {
                    Text("Activation writes only the SHA-256 license token to the selected tweak registry. The raw Device ID stays in this admin app and is never published.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Activate License")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var revokeRequest: RevokeRequest?

    var body: some View {
        NavigationStack {
            Form {
                Section("GitHub Access") {
                    SecureField("Fine-grained GitHub token", text: $model.tokenDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save GitHub Token") { model.saveToken() }
                    Button("Test Connection") { Task { await model.testConnection() } }
                        .disabled(model.isWorking)
                    Button("Remove Token", role: .destructive) { model.clearToken() }
                }

                Section("Required Permission") {
                    Text("Use a fine-grained GitHub personal access token restricted to zeshan0727/NextJailbreak with Repository contents: Read and write (also used for Send Test Purchase). NS Admin uses iOS Keychain when available; TrollStore signatures without Keychain access automatically use the app private sandbox with iOS Data Protection.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !model.settingsStatus.isEmpty {
                    Section("Status") {
                        Text(model.settingsStatus)
                        LabeledContent("Stored in", value: LicenseTokenStore.storageBackend())
                    }
                }

                Section("Automatic Activation") {
                    Text("PayPal announces each payment right away, and GitHub also checks PayPal on a schedule as a backup. Each verified payment for a paid tweak is activated automatically, added to History and announced by NS Admin Helper within a few minutes. Refunds revoke the license. Needs the PAYPAL_CLIENT_ID and PAYPAL_CLIENT_SECRET secrets in the NextJailbreak repo.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Send Module Glass Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .moduleGlass) } }
                    Button("Send QuickFloat Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .quickFloat) } }
                    Button("Send Next Notify Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .nextNotify) } }
                    Button("Send NextLock Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .nextLock) } }
                    Button("Send Rotor Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .rotor) } }
                    Button("Send Next Control Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .nextControl) } }
                    Button("Send Next Settings Test Purchase (no money)") { Task { await model.sendTestPurchase(product: .nextSettings) } }
                    Button("Sync Automatic Activations Now") { Task { await model.syncFeed() } }
                    Button("Revoke All Test Devices", role: .destructive) {
                        revokeRequest = RevokeRequest(
                            title: "Revoke all test devices?",
                            detail: "Every NJ-7E57 test Device ID, in every tweak",
                            warning: "Test licenses are removed from all license lists. Real customer licenses are not touched.",
                            action: { await model.cleanUpTestDevices() }
                        )
                    }
                    .sheet(item: $revokeRequest) { request in
                        RevokeConfirmSheet(request: request)
                    }
                    Link("Open License Workflow Runs", destination: URL(string: "https://github.com/zeshan0727/NextJailbreak/actions/workflows/license-paypal-sync.yml")!)
                    if !model.automationStatus.isEmpty {
                        Text(model.automationStatus).font(.footnote)
                    }
                    if !model.feedStatus.isEmpty {
                        Text(model.feedStatus).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("Alerts") {
                    LabeledContent("NS Admin notifications", value: model.alertStatus.isEmpty ? "Checking…" : model.alertStatus)
                    Button("Allow Notifications") { Task { await model.allowAlerts() } }
                    Button("Send Test Notification") { Task { await model.sendLocalAlertTest() } }
                    Text("New purchases reach this iPhone through NS Admin Helper (a small jailbreak package), even when NS Admin is closed. Tapping an alert opens the request here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("PayPal Request Sync") {
                    TextField("Live PayPal Client ID", text: $model.paypalClientIDDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Live PayPal Client Secret", text: $model.paypalClientSecretDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save PayPal Credentials") { model.savePayPalCredentials() }
                    Button("Sync Paid Requests Now") {
                        Task { await model.syncPayPalRequests() }
                    }
                    .disabled(model.isSyncingRequests)
                    Button("Remove PayPal Credentials", role: .destructive) { model.clearPayPalCredentials() }

                    Text("NS Admin uses PayPal Transaction Search to import successful NextLock payments from the last 30 days. The Client Secret stays in this app's protected private storage. PayPal can take up to about three hours to expose a new payment through Transaction Search.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if !model.paypalSyncStatus.isEmpty {
                        Text(model.paypalSyncStatus)
                            .font(.footnote)
                    }
                }

                Section("Request Handoff") {
                    Text("Paid NextLock requests sync from PayPal only after LIVE PayPal API credentials are saved above. Deep links remain supported as a fallback: nextsolutionlicense://request.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("About") {
                    LabeledContent("App", value: "NS Admin")
                    LabeledContent("Version", value: "1.1.5")
                    LabeledContent("Developer", value: "Next Jailbreak")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
