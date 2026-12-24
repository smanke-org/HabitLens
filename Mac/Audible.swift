// Not in the App Store build: it signs in through Amazon's private device API.
#if !APPSTORE
import AppKit
import CryptoKit
import Foundation
import Security
import WebKit
import os

private let log = Logger(subsystem: "com.smanke.HabitLensMac", category: "audible")

/// Audible listening time and books finished, from Audible's own web service (the one its
/// apps use). Audible keeps no stats on the Mac and lets no other app read its iPhone app,
/// so this is the only way to get them.
///
/// The service isn't published for other developers, so it can change without notice; when
/// a request fails, the Settings row says so and the counts stay as last sent. The person
/// signs in to Amazon themselves in a web view: HabitLens never sees the password, only the
/// tokens Amazon returns for this "device", kept in the Keychain. Signing out deregisters it.
@Observable
@MainActor
final class AudibleSource {
    static let shared = AudibleSource()

    private(set) var signedIn = false
    private(set) var accountName: String?
    private(set) var minutesToday = 0
    private(set) var booksFinished = 0
    private(set) var daysOfHistory = 0
    private(set) var error: String?
    private(set) var counting = false
    private var timer: Timer?

    private init() {
        let tokens = Keychain.load()
        signedIn = tokens != nil
        accountName = tokens?.name
    }

    // MARK: Signing in and out

    private var signIn: AudibleSignIn?

    func showSignIn() {
        let window = AudibleSignIn { [weak self] result in
            guard let self else { return }
            self.signIn = nil
            switch result {
            case .success(let tokens):
                Keychain.save(tokens)
                self.signedIn = true
                self.accountName = tokens.name
                self.error = nil
                Task { await self.refresh() }
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
        signIn = window
        window.show()
    }

    func signOut() {
        if let tokens = Keychain.load() {
            Task.detached { try? await AudibleAPI.deregister(tokens) }
        }
        Keychain.delete()
        signedIn = false
        accountName = nil
        minutesToday = 0
        booksFinished = 0
        daysOfHistory = 0
        error = nil
        UserDefaults.standard.removeObject(forKey: Self.firstSeenKey)
        MeasuredApps.shared.deleteRecord(.audible)
        MeasuredApps.shared.deleteRecord(.audibleBooks)
    }

    // MARK: Counting

    /// Counts at launch and every hour (Audible's stats change slowly).
    func start() {
        Task { await refresh() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in await AudibleSource.shared.refresh() }
        }
    }

    /// Book ASIN → the day HabitLens first saw it finished, for books whose finish date
    /// Audible doesn't give.
    static let firstSeenKey = "audible.firstSeenFinished"

    func refresh() async {
        guard var tokens = Keychain.load(), !counting else { return }
        counting = true
        defer { counting = false }
        do {
            if tokens.expires < .now.addingTimeInterval(120) {
                tokens = try await AudibleAPI.refresh(tokens)
                Keychain.save(tokens)
            }
            let minutes = try await AudibleAPI.listeningMinutes(tokens)
            let finished = try await AudibleAPI.finishedBooks(tokens)
            let books = booksPerDay(finished)
            minutesToday = minutes[DayKey.key(.now)] ?? 0
            booksFinished = finished.count
            daysOfHistory = minutes.count
            error = nil
            await MeasuredApps.shared.publish(.audible, days: minutes)
            await MeasuredApps.shared.publish(.audibleBooks, days: books)
        } catch AudibleAPI.Failure.signedOut {
            Keychain.delete()
            signedIn = false
            error = "Audible signed HabitLens out. Sign in again."
        } catch {
            self.error = "Couldn't read Audible: \(error.localizedDescription)"
        }
    }

    /// Books per day: Audible's finish date when it has one, else the day first seen finished.
    private func booksPerDay(_ finished: [AudibleAPI.FinishedBook]) -> [String: Int] {
        var firstSeen = UserDefaults.standard.dictionary(forKey: Self.firstSeenKey) as? [String: String] ?? [:]
        let today = DayKey.key(.now)
        var out: [String: Int] = [:]
        for book in finished {
            let day: String
            if let date = book.finishedAt {
                day = DayKey.key(date)
            } else if let seen = firstSeen[book.asin] {
                day = seen
            } else {
                // The first look only learns what's already finished; those books have no day.
                if UserDefaults.standard.object(forKey: Self.firstSeenKey) == nil { firstSeen[book.asin] = ""; continue }
                firstSeen[book.asin] = today
                day = today
            }
            if !day.isEmpty { out[day, default: 0] += 1 }
        }
        UserDefaults.standard.set(firstSeen, forKey: Self.firstSeenKey)
        return out
    }
}

// MARK: - Tokens

struct AudibleTokens: Codable {
    var access: String
    var refresh: String
    var expires: Date
    var serial: String
    var name: String?
}

private enum Keychain {
    static let service = "com.smanke.HabitLens.audible"

    static func load() -> AudibleTokens? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(AudibleTokens.self, from: data)
    }

    static func save(_ tokens: AudibleTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        delete()
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: "audible", kSecValueData as String: data,
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}

// MARK: - The web service

enum AudibleAPI {
    enum Failure: LocalizedError {
        case signedOut
        case unexpected(String)
        var errorDescription: String? {
            switch self {
            case .signedOut: "signed out"
            case .unexpected(let s): s
            }
        }
    }

    // HabitLens registers as an Audible app "device", as other Audible tools do.
    static let deviceType = "A2CZJZGLK2JJVM"
    static let appVersion = "3.56.2"
    static let softwareVersion = "35602678"

    static func clientID(serial: String) -> String {
        Data("\(serial)#\(deviceType)".utf8).map { String(format: "%02x", $0) }.joined()
    }

    /// Exchanges the sign-in page's authorization code for this device's tokens.
    static func register(code: String, verifier: String, serial: String) async throws -> AudibleTokens {
        let body: [String: Any] = [
            "requested_token_type": ["bearer", "mac_dms", "website_cookies", "store_authentication_cookie"],
            "cookies": ["website_cookies": [], "domain": ".amazon.com"],
            "registration_data": [
                "domain": "Device", "app_version": appVersion, "device_serial": serial, "device_type": deviceType,
                "device_name": "%FIRST_NAME%%FIRST_NAME_POSSESSIVE_STRING%%DUPE_STRATEGY_1ST%HabitLens",
                "os_version": "15.0.0", "software_version": softwareVersion, "device_model": "iPhone", "app_name": "Audible",
            ],
            "auth_data": [
                "client_id": clientID(serial: serial), "authorization_code": code, "code_verifier": verifier,
                "code_algorithm": "SHA-256", "client_domain": "DeviceLegacy",
            ],
            "requested_extensions": ["device_info", "customer_info"],
        ]
        var request = URLRequest(url: URL(string: "https://api.amazon.com/auth/register")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await send(request)
        guard let success = json["response"] as? [String: Any], let s = success["success"] as? [String: Any],
              let tokens = s["tokens"] as? [String: Any], let bearer = tokens["bearer"] as? [String: Any],
              let access = bearer["access_token"] as? String, let refresh = bearer["refresh_token"] as? String else {
            throw Failure.unexpected("Amazon didn't accept the sign-in.")
        }
        let seconds = Double("\(bearer["expires_in"] ?? 3600)") ?? 3600
        let name = ((s["extensions"] as? [String: Any])?["customer_info"] as? [String: Any])?["given_name"] as? String
        return AudibleTokens(access: access, refresh: refresh, expires: .now.addingTimeInterval(seconds), serial: serial, name: name)
    }

    static func refresh(_ tokens: AudibleTokens) async throws -> AudibleTokens {
        var request = URLRequest(url: URL(string: "https://api.amazon.com/auth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "app_name", value: "Audible"), .init(name: "app_version", value: appVersion),
            .init(name: "source_token", value: tokens.refresh), .init(name: "requested_token_type", value: "access_token"),
            .init(name: "source_token_type", value: "refresh_token"),
        ]
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        let json = try await send(request)
        guard let access = json["access_token"] as? String else { throw Failure.signedOut }
        var out = tokens
        out.access = access
        out.expires = .now.addingTimeInterval(Double("\(json["expires_in"] ?? 3600)") ?? 3600)
        return out
    }

    static func deregister(_ tokens: AudibleTokens) async throws {
        var request = URLRequest(url: URL(string: "https://api.amazon.com/auth/deregister")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(tokens.access)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["deregister_all_existing_accounts": false])
        _ = try await send(request)
    }

    private static func get(_ path: String, _ query: [URLQueryItem], _ tokens: AudibleTokens) async throws -> [String: Any] {
        var c = URLComponents(string: "https://api.audible.com\(path)")!
        c.queryItems = query
        var request = URLRequest(url: c.url!)
        request.setValue("Bearer \(tokens.access)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    /// Minutes listened per day for the last 400 days, asked for a month at a time.
    static func listeningMinutes(_ tokens: AudibleTokens) async throws -> [String: Int] {
        let cal = Calendar.current
        var start = cal.date(byAdding: .day, value: -HabitRecord.daysKept, to: cal.startOfDay(for: .now))!
        var out: [String: Int] = [:]
        while start <= .now {
            let json = try await get("/1.0/stats/aggregates", [
                .init(name: "daily_listening_interval_duration", value: "30"),
                .init(name: "daily_listening_interval_start_date", value: DayKey.key(start)),
                .init(name: "response_groups", value: "total_listening_stats"),
                .init(name: "store", value: "Audible"),
            ], tokens)
            for entry in json["aggregated_daily_listening_stats"] as? [[String: Any]] ?? [] {
                guard let day = entry["interval_identifier"] as? String,
                      let ms = (entry["aggregated_sum"] as? NSNumber)?.doubleValue else { continue }
                let minutes = Int((ms / 60_000).rounded())
                if minutes > 0 { out[day] = minutes }
            }
            start = cal.date(byAdding: .day, value: 30, to: start)!
        }
        return out
    }

    struct FinishedBook {
        var asin: String
        var finishedAt: Date?
    }

    /// Every finished book in the library, with Audible's finish date where it gives one.
    static func finishedBooks(_ tokens: AudibleTokens) async throws -> [FinishedBook] {
        var out: [FinishedBook] = []
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        for page in 1...20 {
            let json = try await get("/1.0/library", [
                .init(name: "num_results", value: "1000"), .init(name: "page", value: "\(page)"),
                .init(name: "response_groups", value: "listening_status,is_finished"),
            ], tokens)
            let items = json["items"] as? [[String: Any]] ?? []
            for item in items {
                guard let asin = item["asin"] as? String else { continue }
                let status = item["listening_status"] as? [String: Any]
                let finished = (item["is_finished"] as? Bool) ?? (status?["is_finished"] as? Bool) ?? false
                guard finished else { continue }
                let stamp = status?["finished_at_timestamp"] as? String
                out.append(FinishedBook(asin: asin, finishedAt: stamp.flatMap { iso.date(from: $0) ?? isoPlain.date(from: $0) }))
            }
            if items.count < 1000 { break }
        }
        return out
    }

    private static func send(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw Failure.signedOut }
        guard (200..<300).contains(code) else {
            let body = String(decoding: data.prefix(400), as: UTF8.self)
            let path = request.url?.path ?? ""
            log.error("Audible \(code, privacy: .public) for \(path, privacy: .public): \(body, privacy: .public)")
            throw Failure.unexpected("Audible answered \(code) for \(path).")
        }
        if data.isEmpty { return [:] }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

// MARK: - Sign-in window

/// Amazon's own sign-in page in a web view. The person types their password and any code
/// there; HabitLens only watches for the address Amazon sends back with an authorization code.
@MainActor
final class AudibleSignIn: NSObject, WKNavigationDelegate, NSWindowDelegate {
    private let done: (Result<AudibleTokens, Error>) -> Void
    private var window: NSWindow?
    private let serial = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
    private let verifier: String = {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }()
    private var finished = false

    init(done: @escaping (Result<AudibleTokens, Error>) -> Void) {
        self.done = done
    }

    func show() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 720), configuration: config)
        web.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 15_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        web.navigationDelegate = self
        let w = NSWindow(contentRect: web.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Sign in to Audible"
        w.contentView = web
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
        AppPresence.willShowWindow()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)

        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://www.amazon.com/ap/signin")!
        c.queryItems = [
            .init(name: "openid.oa2.response_type", value: "code"),
            .init(name: "openid.oa2.code_challenge_method", value: "S256"),
            .init(name: "openid.oa2.code_challenge", value: challenge),
            .init(name: "openid.return_to", value: "https://www.amazon.com/ap/maplanding"),
            .init(name: "openid.assoc_handle", value: "amzn_audible_ios_us"),
            .init(name: "openid.identity", value: "http://specs.openid.net/auth/2.0/identifier_select"),
            .init(name: "pageId", value: "amzn_audible_ios"),
            .init(name: "accountStatusPolicy", value: "P1"),
            .init(name: "openid.claimed_id", value: "http://specs.openid.net/auth/2.0/identifier_select"),
            .init(name: "openid.mode", value: "checkid_setup"),
            .init(name: "openid.ns.oa2", value: "http://www.amazon.com/ap/ext/oauth/2"),
            .init(name: "openid.oa2.client_id", value: "device:\(AudibleAPI.clientID(serial: serial))"),
            .init(name: "openid.ns.pape", value: "http://specs.openid.net/extensions/pape/1.0"),
            .init(name: "marketPlaceId", value: "AF2M0KC94RCEA"),
            .init(name: "openid.oa2.scope", value: "device_auth_access"),
            .init(name: "forceMobileLayout", value: "true"),
            .init(name: "openid.ns", value: "http://specs.openid.net/auth/2.0"),
            .init(name: "openid.pape.max_auth_age", value: "0"),
        ]
        // Amazon's sign-in expects to be talking to an Audible app.
        let mapMD = #"{"device_user_dictionary":[],"device_registration_data":{"software_version":"35602678"},"app_identifier":{"app_version":"3.56.2","bundle_id":"com.audible.iphone"}}"#
        let cookies = [("map-md", Data(mapMD.utf8).base64EncodedString()), ("amzn-app-id", "MAPiOSLib/6.0/ToHideRetailLink")]
        let store = config.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for (name, value) in cookies {
            if let cookie = HTTPCookie(properties: [.domain: ".amazon.com", .path: "/", .name: name, .value: value, .secure: "TRUE"]) {
                group.enter()
                store.setCookie(cookie) { group.leave() }
            }
        }
        group.notify(queue: .main) { web.load(URLRequest(url: c.url!)) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, url.absoluteString.hasPrefix("https://www.amazon.com/ap/maplanding") else {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "openid.oa2.authorization_code" }?.value
        guard let code else { finish(.failure(AudibleAPI.Failure.unexpected("Amazon didn't finish the sign-in."))); return }
        Task {
            do {
                finish(.success(try await AudibleAPI.register(code: code, verifier: verifier, serial: serial)))
            } catch {
                finish(.failure(error))
            }
        }
    }

    private func finish(_ result: Result<AudibleTokens, Error>) {
        guard !finished else { return }
        finished = true
        window?.close()
        done(result)
    }

    func windowWillClose(_ notification: Notification) {
        guard !finished else { return }
        finished = true
        done(.failure(AudibleAPI.Failure.unexpected("Sign-in cancelled.")))
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
#endif
