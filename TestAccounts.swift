import Foundation

#if DEBUG
// Stands in for Supabase until sign-in emails can be sent, so the whole account flow
// works in a test build. Everything stays on this iPhone. Release builds leave it out,
// and turning on ApexAccountEmail replaces it with the real service.
struct TestAccounts {
    static let code = "123456"
    static let config = AccountConfig(url:"https://accounts.invalid",key:"test",email:true)
    var defaults = UserDefaults.standard

    func answer(_ call: AccountAPI.Call) throws -> Data {
        switch call {
        case .sendCode: return Data()
        case .verify(let email, let code):
            guard code == Self.code else { throw AccountError.badCode }
            return try session(email)
        case .refresh(let token): return try session(token)
        case .apple: throw AccountError.server
        case .loadSettings(let token): return rows("settings",token)
        case .loadDebrief(let token): return rows("debrief",token)
        case .saveSettings(let token, _): save(call,"settings",token)
        case .saveDebrief(let token, _): save(call,"debrief",token)
        case .delete(let token):
            for kind in ["settings","debrief"] { defaults.removeObject(forKey:key(kind,token)) }
        }
        return Data()
    }

    // The email doubles as the token. There is nothing here to protect.
    private func session(_ email: String) throws -> Data {
        try JSONSerialization.data(withJSONObject:["access_token":email,"refresh_token":email,"expires_in":3600,
                                                   "user":["email":email]] as [String:Any])
    }

    private func key(_ kind: String, _ token: String) -> String { "test.account.\(kind).\(token.lowercased())" }

    // Keeps the exact body the real service would get, and returns it the same way.
    private func save(_ call: AccountAPI.Call, _ kind: String, _ token: String) {
        guard let config = Self.config else { return }
        defaults.set(AccountAPI(config:config).request(call).httpBody,forKey:key(kind,token))
    }

    private func rows(_ kind: String, _ token: String) -> Data {
        guard let row = defaults.data(forKey:key(kind,token)) else { return Data("[]".utf8) }
        return Data("[".utf8)+row+Data("]".utf8)
    }
}
#endif
