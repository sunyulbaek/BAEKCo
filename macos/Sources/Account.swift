// BAEKCODE 계정: HotBoard 와 같은 구글 로그인 (Supabase, PKCE, 시스템 브라우저)
// 앱에는 공개 키만 넣는다. 로그인 정보는 이 맥의 키체인에만 둔다.
import SwiftUI
import CryptoKit
import Security

final class Account: ObservableObject {
    static let shared = Account()
    struct Me: Equatable { var id: String, name: String, email: String }
    @Published private(set) var me: Me?
    @Published private(set) var photo: NSImage?
    @Published private(set) var waiting = false            // 브라우저에서 로그인하는 중
    @Published private(set) var working = false
    @Published var note = ""
    @Published private(set) var ready = false              // 지난 로그인을 확인했나

    private static let base = URL(string: "https://wkmbimmrkmeavmzpbmrx.supabase.co")!
    private static let key = "sb_publishable_vUQajB2j_IuE8qsZ4h8x5Q_Axbzc_uK"      // 공개 키
    private static let back = "com.baekcode.baekco://auth"
    private struct Session: Codable { var access_token: String, refresh_token: String, expires_at: Double?, expires_in: Double?, user: User }
    private struct User: Codable { var id: String, email: String?, user_metadata: Meta? }
    private struct Meta: Codable { var full_name: String?, name: String?, avatar_url: String?, picture: String? }
    private struct Profile: Decodable { var name_ko: String?, name_en: String?, avatar_path: String? }
    private struct Refused: Error { let code: Int }
    private var session: Session?, verifier: String?, timer: Timer?
    private let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15; return URLSession(configuration: c) }()

    // MARK: 시작 — 지난 로그인을 이어서
    func start() {
        DispatchQueue.global().async {
            guard let d = Store.read(), let s = try? JSONDecoder().decode(Session.self, from: d) else { DispatchQueue.main.async { self.ready = true }; return }
            DispatchQueue.main.async { self.ready = true; self.session = s; self.show(s); Task { await self.refresh(); Cloud.shared.start() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            Task { @MainActor in if let e = self.session?.expires_at, e - Date().timeIntervalSince1970 < 900 { await self.refresh() } }
        }
    }
    func signIn() {
        var r = [UInt8](repeating: 0, count: 48); guard SecRandomCopyBytes(kSecRandomDefault, r.count, &r) == errSecSuccess else { return }
        let v = Self.url64(Data(r)); verifier = v; note = ""; waiting = true
        var u = URLComponents(url: Self.base.appendingPathComponent("auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        u.queryItems = [.init(name: "provider", value: "google"), .init(name: "redirect_to", value: Self.back), .init(name: "code_challenge", value: Self.url64(Data(SHA256.hash(data: Data(v.utf8))))),
                        .init(name: "code_challenge_method", value: "s256"), .init(name: "prompt", value: "select_account")]
        NSWorkspace.shared.open(u.url!)
    }
    func cancel() { waiting = false; verifier = nil }
    /// 브라우저가 com.baekcode.baekco://auth?code=… 로 돌려보냄
    func back(_ u: URL) {
        guard u.scheme == "com.baekcode.baekco", u.host == "auth" else { return }
        NSApp.activate(ignoringOtherApps: true)
        guard waiting, let v = verifier else { return }     // 우리가 시작한 로그인만 받는다
        let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = q.first(where: { $0.name == "code" })?.value else { cancel(); note = L("로그인을 마치지 못했어요. 다시 해 주세요.", "Sign-in did not finish. Please try again."); return }
        waiting = false; verifier = nil; working = true
        Task { @MainActor in
            do { let s = try await self.token("pkce", ["auth_code": code, "code_verifier": v]); self.keep(s); await self.load(); Cloud.shared.start() }
            catch { self.note = L("로그인을 마치지 못했어요. 인터넷을 확인하고 다시 해 주세요.", "Sign-in did not finish. Check your internet and try again."); dlog("sign in failed") }
            self.working = false
        }
    }
    func signOut() {
        let t = session?.access_token; session = nil; me = nil; photo = nil; note = ""; Store.delete(); Cloud.shared.sync()
        if let t { Task { _ = try? await self.call("POST", "auth/v1/logout?scope=local", t, nil) } }      // 이 맥에서만
    }

    // MARK: 안쪽
    private func keep(_ new: Session) {
        var s = new; if s.expires_at == nil { s.expires_at = Date().timeIntervalSince1970 + (s.expires_in ?? 3600) }
        session = s; show(s)
        if let d = try? JSONEncoder().encode(s) { DispatchQueue.global().async { Store.write(d) } }
    }
    private func show(_ s: Session) {
        let g = s.user.user_metadata, mail = s.user.email ?? ""
        let n = [me?.id == s.user.id ? me?.name : nil, g?.full_name, g?.name, mail.components(separatedBy: "@").first].compactMap { $0 }.first { !$0.isEmpty } ?? L("나", "Me")
        me = Me(id: s.user.id, name: n, email: mail)
    }
    private var refreshing = false
    @MainActor private func refresh() async {
        guard let s = session, !refreshing else { return }
        refreshing = true; defer { refreshing = false }
        if (s.expires_at ?? 0) - Date().timeIntervalSince1970 > 900 { await load(); return }
        do { let n = try await token("refresh_token", ["refresh_token": s.refresh_token]); guard session != nil else { return }; keep(n); await load() }
        catch let e as Refused where e.code == 400 || e.code == 401 || e.code == 403 { if session?.refresh_token == s.refresh_token { signOut(); note = L("로그인이 만료됐어요. 다시 로그인해 주세요.", "Your sign-in has expired. Please sign in again.") } }
        catch { }                                           // 오프라인이면 그대로 두고 다음에 다시
    }
    @MainActor private func load() async {
        guard let s = session else { return }
        let t = s.access_token, id = s.user.id
        var pic = [s.user.user_metadata?.avatar_url, s.user.user_metadata?.picture].compactMap { $0 }.first.flatMap(URL.init(string:))
        if let d = try? await call("GET", "rest/v1/profiles?id=eq.\(id)&select=name_ko,name_en,avatar_path", t, nil), let p = (try? JSONDecoder().decode([Profile].self, from: d))?.first {
            if let n = [p.name_ko, p.name_en].compactMap({ $0 }).first(where: { !$0.isEmpty }), session?.user.id == id { me?.name = n }
            if let a = p.avatar_path, a.hasPrefix(id + "/"), let e = a.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let d = try? await call("POST", "storage/v1/object/sign/hotboard-avatars/\(e)", t, ["expiresIn": 3600]),
               let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let l = o["signedURL"] as? String { pic = URL(string: Self.base.absoluteString + "/storage/v1" + l) }
        }
        if let u = pic, u.scheme == "https", let (d, _) = try? await net.data(from: u), let i = NSImage(data: d), session?.user.id == id { photo = i }
        // 두 앱이 함께 쓰는 표. 아직 없으면 조용히 넘어간다
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        do { _ = try await call("POST", "rest/v1/baekcode_app_users?on_conflict=user_id,app", t, ["user_id": id, "app": "baekco", "version": v, "last_seen": ISO8601DateFormatter().string(from: Date())], prefer: "resolution=merge-duplicates,return=minimal"); dlog("account row ok") }
        catch let e as Refused { dlog("account row refused \(e.code)") } catch { dlog("account row offline") }
    }
    private func token(_ grant: String, _ body: [String: Any]) async throws -> Session {
        try JSONDecoder().decode(Session.self, from: try await call("POST", "auth/v1/token?grant_type=\(grant)", nil, body))
    }
    private func call(_ method: String, _ path: String, _ bearer: String?, _ body: [String: Any]?, prefer: String? = nil) async throws -> Data {
        guard let u = URL(string: Self.base.absoluteString + "/" + path) else { throw URLError(.badURL) }
        var r = URLRequest(url: u); r.httpMethod = method; r.setValue(Self.key, forHTTPHeaderField: "apikey")
        if let bearer { r.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if let body { r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (d, a) = try await net.data(for: r); let c = (a as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(c) else { throw Refused(code: c) }
        return d
    }
    /// 계정의 표 읽고 쓰기 (본인 줄만 보인다)
    @MainActor func rest(_ method: String, _ path: String, _ body: Data? = nil) async throws -> Data {
        if let e = session?.expires_at, e - Date().timeIntervalSince1970 < 60 { await refresh() }
        guard let t = session?.access_token, let u = URL(string: Self.base.absoluteString + "/rest/v1/" + path) else { throw URLError(.userAuthenticationRequired) }
        var r = URLRequest(url: u); r.httpMethod = method; r.setValue(Self.key, forHTTPHeaderField: "apikey"); r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization")
        if let body { r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer"); r.httpBody = body }
        let (d, a) = try await net.data(for: r); let c = (a as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(c) else { throw Refused(code: c) }
        return d
    }
    private static func url64(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }

    private enum Store {
        static let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.baekcode.baekco.auth" + (Bundle.main.bundleIdentifier == "com.baekcode.galaxy-mirroring" ? "" : ".test"), kSecAttrAccount: "session"]
        static func read() -> Data? {
            var o: CFTypeRef?; let s = SecItemCopyMatching(q.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &o)
            if s != errSecSuccess && s != errSecItemNotFound { dlog("keychain read \(s)") }
            return s == errSecSuccess ? o as? Data : nil
        }
        static func write(_ d: Data) {
            if SecItemUpdate(q as CFDictionary, [kSecValueData: d] as CFDictionary) == errSecSuccess { return }
            delete(); let s = SecItemAdd(q.merging([kSecValueData: d, kSecAttrLabel: "BAEKCo 로그인"]) { $1 } as CFDictionary, nil); if s != errSecSuccess { dlog("keychain write \(s)") }
        }
        static func delete() { SecItemDelete(q as CFDictionary) }
    }
}

// MARK: 화면
struct Face: View {
    @ObservedObject var a = Account.shared
    var size: CGFloat = 28
    var body: some View {
        Group {
            if let p = a.photo { Image(nsImage: p).resizable().scaledToFill() }
            else if let m = a.me { Text(String(m.name.prefix(1))).font(.system(size: size * 0.45, weight: .bold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.12)) }
            else { Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.08)) }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}
/// 왼쪽 아래 계정 자리
struct AccountRow: View {
    @ObservedObject var a = Account.shared
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Face()
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.me?.name ?? (a.waiting ? L("로그인하는 중", "Signing in") : L("로그인", "Sign in"))).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(a.me == nil ? L("BAEKCODE 계정", "BAEKCODE account") : L("HotBoard 연결됨", "Linked to HotBoard")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 7).frame(height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("계정", "Account"))
    }
}
struct AccountPanel: View {
    @ObservedObject var a = Account.shared
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Face(size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(a.me?.name ?? L("BAEKCODE 계정", "BAEKCODE account")).font(.system(size: 16, weight: .bold))
                        Text(a.me?.email ?? L("로그인하면 서버 목록과 별명이 폰과 다른 맥에도 따라와요", "Sign in to bring your servers and nicknames to your phone and other Macs")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if a.me != nil { Button(L("로그아웃", "Sign out")) { a.signOut() }.buttonStyle(Soft()) }
                    else if a.waiting { Button(L("취소", "Cancel")) { a.cancel() }.buttonStyle(Soft()) }
                    else { Button(a.working ? L("확인하는 중", "Checking") : L("Google로 로그인", "Sign in with Google")) { a.signIn() }.buttonStyle(Solid()).disabled(a.working) }
                }
                if a.waiting { Text(L("열린 브라우저에서 로그인을 마치면 이 앱으로 돌아와요.", "Finish signing in from the browser and you will return here.")).font(.system(size: 12.5)).foregroundStyle(.secondary) }
                if !a.note.isEmpty { Note(icon: "exclamationmark.triangle.fill", text: a.note) }
            }
        }
    }
}
