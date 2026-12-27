import AuthenticationServices
import CryptoKit
import Foundation
import Security
import SwiftUI

// Holds the signed-in player. Only an explicit refusal from the server or the
// player's own choice signs them out. Being offline never does.
@MainActor final class AccountStore: ObservableObject {
    @Published private(set) var session: AccountSession?
    @Published private(set) var busy = false
    @Published var problem = ""
    let config: AccountConfig?
    private var nonce = ""
    private static let slot: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
                                             kSecAttrService as String:"dev.pratinav.ApexRadio.account",
                                             kSecAttrAccount as String:"session"]

    init(config: AccountConfig? = .current) {
        self.config = config
        if config != nil { session = Self.load() }
    }

    var available: Bool { config != nil }
    var signedIn: Bool { session != nil }

    func sendCode(to email: String) async -> Bool {
        await attempt { _ = try await self.send(.sendCode(email:email)) }
    }

    func verify(email: String, code: String) async -> Bool {
        await attempt { try self.keep(await self.send(.verify(email:email,code:code))) }
    }

    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        nonce = UUID().uuidString+UUID().uuidString
        request.requestedScopes = [.email]
        request.nonce = SHA256.hash(data:Data(nonce.utf8)).map { String(format:"%02x",$0) }.joined()
    }

    func finish(_ result: Result<ASAuthorization,Error>) async -> Bool {
        switch result {
        case .failure(let error):
            // Closing Apple's sheet is a choice, not a failure.
            if (error as? ASAuthorizationError)?.code != .canceled { problem = AccountError.server.message }
            return false
        case .success(let done):
            guard let credential = done.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data:data,encoding:.utf8) else {
                problem = AccountError.server.message
                return false
            }
            return await attempt { try self.keep(await self.send(.apple(token:token,nonce:self.nonce))) }
        }
    }

    // Renew quietly when the app opens so that the sign-in never lapses.
    func renew() async {
        guard !busy, let old = session, old.expires.timeIntervalSinceNow < 600 else { return }
        busy = true
        defer { busy = false }
        do { try keep(await send(.refresh(old.refresh))) }
        catch AccountError.signedOut { signOut() }
        catch {}
    }

    func signOut() {
        session = nil
        SecItemDelete(Self.slot as CFDictionary)
    }

    private func attempt(_ work: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        busy = true
        problem = ""
        defer { busy = false }
        do { try await work(); return true }
        catch { problem = (error as? AccountError ?? .server).message; return false }
    }

    private func send(_ call: AccountAPI.Call) async throws -> Data {
        guard let config else { throw AccountError.server }
        let data: Data, response: URLResponse
        do { (data,response) = try await URLSession.shared.data(for:AccountAPI(config:config).request(call)) }
        catch { throw AccountError.offline }
        try AccountAPI.check((response as? HTTPURLResponse)?.statusCode ?? 0,for:call)
        return data
    }

    private func keep(_ data: Data) throws {
        var next = try AccountAPI.session(data,now:Date())
        if next.email == nil { next.email = session?.email }
        session = next
        guard let saved = try? JSONEncoder().encode(next) else { return }
        SecItemDelete(Self.slot as CFDictionary)
        var item = Self.slot
        item[kSecValueData as String] = saved
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary,nil)
    }

    private static func load() -> AccountSession? {
        var query = slot
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(AccountSession.self,from:data)
    }
}
