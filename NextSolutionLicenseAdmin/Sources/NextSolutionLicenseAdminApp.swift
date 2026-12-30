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

    static let nextScenes = ProductConfig(
        id: "nextscenes",
        name: "Next Scenes",
        packageID: "com.nextsolution.nextscenes",
        registryPath: "licenses/nextscenes.json",
        price: "$1.99"
    )

    static let nextMessages = ProductConfig(
        id: "nextmessages",
        name: "Next Messages",
        packageID: "com.nextsolution.nextmessages",
        registryPath: "licenses/nextmessages.json",
        price: "$1.99"
    )

    static let nextPhone = ProductConfig(
        id: "nextphone",
        name: "Next Phone",
        packageID: "com.nextsolution.nextphone",
        registryPath: "licenses/nextphone.json",
        price: "$1.99"
    )

    static let nextPhotos = ProductConfig(
        id: "nextphotos",
        name: "Next Photos",
        packageID: "com.nextsolution.nextphotos",
        registryPath: "licenses/nextphotos.json",
        price: "$1.99"
    )

    static let all: [ProductConfig] = [.nextLock, .moduleGlass, .quickFloat, .nextNotify, .rotor, .nextControl, .nextSettings, .nextScenes, .nextMessages, .nextPhone, .nextPhotos]
    /// Products whose PayPal payments the GitHub license sync activates automatically.
    static let automatic: [ProductConfig] = [.moduleGlass, .quickFloat, .nextNotify, .nextLock, .rotor, .nextControl, .nextSettings, .nextScenes, .nextMessages, .nextPhone, .nextPhotos]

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
        if normalized == "nextscenes" || package == nextScenes.packageID.lowercased() {
            return .nextScenes
        }
        if normalized == "nextmessages" || package == nextMessages.packageID.lowercased() {
            return .nextMessages
        }
        if normalized == "nextphone" || package == nextPhone.packageID.lowercased() {
            return .nextPhone
        }
        if normalized == "nextphotos" || package == nextPhotos.packageID.lowercased() {
            return .nextPhotos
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

/// One PayPal payment, kept on this iPhone because the feed only holds recent events.
struct PaymentEntry: Codable, Hashable, Identifiable {
    var id: String
    var productID: String
    var product: String
    var deviceKey: String
    var amount: Double
    var currency: String
    var at: Date
    var reference: String
    var model: String?
    var ios: String?
    var refunded: Bool?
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
        request.setValue("NSAdmin/1.2.3", forHTTPHeaderField: "User-Agent")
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
        request.setValue("NSAdmin/1.2.3", forHTTPHeaderField: "User-Agent")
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
    /// Every PayPal payment seen in the license feed, newest first.
    @Published private(set) var paymentLog: [PaymentEntry] = AppModel.loadPaymentLog()
    /// Double payments the admin has already dealt with ("product|device").
    @Published private(set) var settledDoubles: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "NSAdminSettledDoublesV1") ?? [])
    @Published var showActivate = false
    @Published var chosenProducts: Set<String> = []
    @Published var lastChecked: Date?
    @Published var isChecking = false
    @Published var devicesError = ""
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

    func settleDouble(_ key: String) {
        settledDoubles.insert(key)
        UserDefaults.standard.set(settledDoubles.sorted(), forKey: "NSAdminSettledDoublesV1")
    }

    private static let paymentLogKey = "NSAdminPaymentLogV1"

    private static func loadPaymentLog() -> [PaymentEntry] {
        guard let data = UserDefaults.standard.data(forKey: paymentLogKey),
              let saved = try? JSONDecoder().decode([PaymentEntry].self, from: data) else { return [] }
        return saved
    }

    private func recordPayments(_ events: [LicenseFeedEvent]) {
        var log = Dictionary(paymentLog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parser = ISO8601DateFormatter()
        for event in events.reversed() where event.test != true {
            guard let productID = event.product, let device = event.device else { continue }
            let key = GitHubLicenseAPI.maskedDevice(device)
            if event.kind == "paid" {
                guard log[event.id] == nil else { continue }
                log[event.id] = PaymentEntry(
                    id: event.id, productID: productID, product: event.productName ?? productID, deviceKey: key,
                    amount: Double(event.amount ?? "") ?? 0, currency: event.currency ?? "USD",
                    at: event.at.flatMap { parser.date(from: $0) } ?? Date(), reference: event.payment ?? "",
                    model: event.model, ios: event.ios, refunded: nil
                )
            } else if event.kind == "revoked", let reference = event.payment {
                let refunded = log.values.filter { $0.productID == productID && $0.deviceKey == key && $0.reference == reference }
                for entry in refunded { log[entry.id]?.refunded = true }
            }
        }
        let updated = log.values.sorted { $0.at > $1.at }
        guard updated != paymentLog else { return }
        paymentLog = updated
        if let data = try? JSONEncoder().encode(updated) { UserDefaults.standard.set(data, forKey: Self.paymentLogKey) }
    }

    /// Payments, requests and licenses together: launch, pull to refresh and "Sync now".
    func syncEverything() async {
        guard !isChecking else { return }
        isChecking = true
        await syncFeed(silent: true)
        await syncPayPalRequests(silent: true)
        await refreshActiveDevices(showStatus: false)
        if devicesError.isEmpty { lastChecked = Date() }
        isChecking = false
    }

    /// Product IDs that are active for a full Device ID.
    func ownedProducts(_ value: String) -> Set<String> {
        let device = normalizeDevice(value)
        guard GitHubLicenseAPI.validDevice(device) else { return [] }
        return Set(ProductConfig.all.filter { product in
            let license = api.licenseToken(deviceID: device, product: product).lowercased()
            return activeDevices.contains { $0.productID == product.id && $0.licenseToken.lowercased() == license }
        }.map(\.id))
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
            for delay in [25.0, 55.0] {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    await self.refreshActiveDevices(showStatus: false)
                }
            }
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

    /// Tweaks offered on the Activate screen. A tweak this version doesn't know yet can still be activated from its request.
    var activationChoices: [ProductConfig] {
        ProductConfig.all.contains(selectedProduct) ? ProductConfig.all : ProductConfig.all + [selectedProduct]
    }

    func openActivation(deviceID: String = "", product: ProductConfig? = nil, products: [ProductConfig] = [], payment: String = "") {
        self.deviceID = deviceID
        paymentReference = payment
        selectedProduct = product ?? .nextLock
        chosenProducts = Set(products.map(\.id)).union(product.map { [$0.id] } ?? [])
        operationStatus = ""
        showActivate = true
    }

    /// Accepts a Device ID, any text that contains one, or a request link.
    func pasteDevice() {
        operationIsSuccess = false
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            operationStatus = "The clipboard is empty."
            return
        }
        let pattern = #"(NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}|NS-[A-F0-9]{4}(-[A-F0-9]{4}){3})"#
        let upper = text.uppercased()
        guard let range = upper.range(of: pattern, options: .regularExpression) else {
            operationStatus = "There is no full Device ID in the clipboard."
            return
        }
        deviceID = String(upper[range])
        operationStatus = ""
        if let components = URLComponents(string: text), let items = components.queryItems {
            let values = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
            if let name = values["product"], !name.isEmpty {
                let product = ProductConfig.resolve(name: name, packageID: values["package"] ?? "")
                selectedProduct = product
                chosenProducts.insert(product.id)
            }
            if let payment = values["payment"] ?? values["transaction_id"], !payment.isEmpty { paymentReference = payment }
        }
    }

    func prefill(_ request: LicenseRequest) {
        openActivation(
            deviceID: request.deviceID,
            product: ProductConfig.all.first(where: { $0.name == request.product || $0.packageID == request.packageID }) ?? ProductConfig.resolve(name: request.product, packageID: request.packageID),
            payment: request.paymentReference
        )
    }

    func delete(_ request: LicenseRequest) {
        requests.removeAll { $0.id == request.id }
        saveRequests()
    }

    private func activationToken() -> String? {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else {
            operationStatus = "Add your GitHub token in Settings first."
            operationIsSuccess = false
            return nil
        }
        return token
    }

    /// Activates every chosen tweak for one iPhone, one after the other.
    func activateChosen() async {
        let device = normalizeDevice(deviceID)
        operationIsSuccess = false
        guard GitHubLicenseAPI.validDevice(device) else {
            operationStatus = "This Device ID is not complete."
            return
        }
        guard let token = activationToken() else { return }
        let products = activationChoices.filter { chosenProducts.contains($0.id) }
        guard !products.isEmpty else { return }
        let details = requests.first { $0.deviceID == device && ($0.deviceModel ?? "").isEmpty == false }
        isWorking = true
        defer { isWorking = false }
        var done: [String] = []
        for product in products {
            operationStatus = "Activating \(product.name)\u{2026}"
            do {
                _ = try await api.setActive(true, deviceID: device, product: product, token: token,
                                            deviceModel: details?.deviceModel, iosVersion: details?.iosVersion)
                rememberDevice(device, product: product)
                updateActiveSnapshot(deviceID: device, product: product, activate: true,
                                     deviceModel: details?.deviceModel, iosVersion: details?.iosVersion)
                if let index = requests.firstIndex(where: { $0.deviceID == device && $0.product == product.name }) {
                    requests[index].state = .activated
                    if !paymentReference.isEmpty { requests[index].paymentReference = paymentReference }
                    saveRequests()
                }
                chosenProducts.remove(product.id)
                done.append(product.name)
            } catch {
                let problem = "\(product.name): \(error.localizedDescription)"
                operationStatus = done.isEmpty ? problem : "\(done.joined(separator: ", ")) activated. \(problem)"
                return
            }
        }
        operationStatus = "\(done.joined(separator: ", ")) activated."
        operationIsSuccess = true
    }

    func checkActivation() async {
        let device = normalizeDevice(deviceID)
        operationIsSuccess = false
        guard GitHubLicenseAPI.validDevice(device) else {
            operationStatus = "This Device ID is not complete."
            return
        }
        guard activationToken() != nil else { return }
        isWorking = true
        operationStatus = "Checking\u{2026}"
        await refreshActiveDevices(showStatus: false)
        isWorking = false
        guard devicesError.isEmpty else { operationStatus = devicesError; return }
        let owned = ownedProducts(device)
        let names = ProductConfig.all.filter { owned.contains($0.id) }.map(\.name)
        operationStatus = names.isEmpty ? "No tweak is active on this iPhone." : "Active: \(names.joined(separator: ", "))."
        operationIsSuccess = !names.isEmpty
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
    }

    func refreshActiveDevices(showStatus: Bool = true) async {
        let token = LicenseTokenStore.load()
        guard !token.isEmpty else {
            devicesStatus = "Add your GitHub token in Settings first."
            devicesError = devicesStatus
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
            devicesStatus = ""
            devicesError = ""
        } catch {
            devicesStatus = ""
            devicesError = error.localizedDescription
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
            devicesStatus = ""
            devicesError = ""
        } catch {
            devicesStatus = ""
            devicesError = error.localizedDescription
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
                    iosVersion: candidate.iosVersion,
                    switchTab: false
                )
            }
            lastRequestSync = Date()
            let found = "\(candidates.count) NextLock payment\(candidates.count == 1 ? "" : "s") in the last 30 days"
            if candidates.isEmpty {
                paypalSyncStatus = "Connected to PayPal. No NextLock payment in the last 30 days."
            } else if imported == 0 {
                paypalSyncStatus = "Connected to PayPal. \(found), all already in NS Admin."
            } else {
                paypalSyncStatus = "Connected to PayPal. \(found), \(imported) new. New ones are on Home."
            }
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
