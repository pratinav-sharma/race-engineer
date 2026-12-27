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
    private var signOuts = 0
    // Set only while a test build stands in for the real service.
    let testCode: String?
    // A test sign-in never carries over to the real service.
    private var slot: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"dev.pratinav.ApexRadio.account",
         kSecAttrAccount as String:testCode == nil ? "session" : "session.test"]
    }

    init(config: AccountConfig? = .current) {
        #if DEBUG
        self.config = config ?? TestAccounts.config
        testCode = config == nil ? TestAccounts.code : nil
        #else
        self.config = config
        testCode = nil
        #endif
        if self.config != nil { session = load() }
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
        let before = signOuts
        do {
            let data = try await send(.refresh(old.refresh))
            if before == signOuts { try keep(data) }
        }
        catch AccountError.signedOut { if before == signOuts { signOut() } }
        catch {}
    }

    // Runs a call as the player. The answer is dropped if they left meanwhile.
    func authorized(_ call: (String) -> AccountAPI.Call) async throws -> Data {
        await renew()
        guard let session, session.expires > Date() else { throw AccountError.offline }
        let before = signOuts
        let data = try await send(call(session.access))
        guard before == signOuts else { throw AccountError.signedOut }
        return data
    }

    func deleteAccount() async -> Bool {
        problem = ""
        do { _ = try await authorized { .delete(token:$0) } }
        catch {
            problem = error as? AccountError == .offline ? AccountError.offline.message
                                                        : "Your account wasn’t deleted. Try again in a moment."
            return false
        }
        signOut()
        return true
    }

    func signOut() {
        signOuts += 1
        session = nil
        SecItemDelete(slot as CFDictionary)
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
        #if DEBUG
        if testCode != nil {
            // About as long as the real service takes.
            try? await Task.sleep(nanoseconds:500_000_000)
            return try TestAccounts().answer(call)
        }
        #endif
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
        SecItemDelete(slot as CFDictionary)
        var item = slot
        item[kSecValueData as String] = saved
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary,nil)
    }

    private func load() -> AccountSession? {
        var query = slot
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(AccountSession.self,from:data)
    }
}
