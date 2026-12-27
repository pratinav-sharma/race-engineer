import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// The project address and public key come from Info.plist, with a switch for each way
// to sign in. The app never shows a sign-in button that can't work.
struct AccountConfig: Equatable {
    let url: URL
    let key: String
    let email: Bool
    let apple: Bool

    init?(url: String?, key: String?, email: Bool = false, apple: Bool = false) {
        guard email || apple, let url, let key, !key.isEmpty, let parsed = URL(string:url), parsed.scheme == "https", parsed.host != nil else { return nil }
        self.url = parsed
        self.key = key
        self.email = email
        self.apple = apple
    }
    static let current = AccountConfig(url:Bundle.main.object(forInfoDictionaryKey:"ApexAccountURL") as? String,
                                       key:Bundle.main.object(forInfoDictionaryKey:"ApexAccountKey") as? String,
                                       email:Bundle.main.object(forInfoDictionaryKey:"ApexAccountEmail") as? Bool ?? false,
                                       apple:Bundle.main.object(forInfoDictionaryKey:"ApexAccountApple") as? Bool ?? false)
}

struct AccountSession: Codable, Equatable {
    var access: String
    var refresh: String
    var expires: Date
    var email: String?
}

enum AccountError: Error, Equatable {
    case badCode, tooMany, signedOut, offline, server

    var message: String {
        switch self {
        case .badCode: return "That code didn’t work. Check it or send a new one."
        case .tooMany: return "Too many tries. Wait a minute, then try again."
        case .signedOut: return "Please sign in again."
        case .offline: return "Can’t reach the internet. Check your connection and try again."
        case .server: return "Sign-in isn’t working right now. Try again in a moment."
        }
    }
}

// Requests to Supabase Auth, and what its answers mean.
struct AccountAPI {
    let config: AccountConfig

    enum Call {
        case sendCode(email: String), verify(email: String, code: String)
        case apple(token: String, nonce: String), refresh(String)
        case loadSettings(token: String), saveSettings(token: String, PlayerSettings.Saved)
        case loadDebrief(token: String), saveDebrief(token: String, Debrief)
        case delete(token: String)
    }

    private struct SettingsRow: Codable { let data: PlayerSettings.Saved }
    private struct DebriefRow: Codable {
        var session: String?
        let report: Debrief
    }

    func request(_ call: Call) -> URLRequest {
        let path: String, query: String?, body: [String:Any]
        switch call {
        case .loadSettings(let token):
            return data("GET","settings","select=data",token)
        case .saveSettings(let token, let saved):
            return data("POST","settings","on_conflict=user_id",token,try? JSONEncoder().encode(SettingsRow(data:saved)))
        case .loadDebrief(let token):
            return data("GET","debriefs","select=report&order=saved_at.desc&limit=1",token)
        case .saveDebrief(let token, let report):
            let row = DebriefRow(session:report.session.map(String.init),report:report)
            return data("POST","debriefs","on_conflict=user_id,session",token,try? JSONEncoder().encode(row))
        case .delete(let token):
            return data("POST","rpc/delete_account",nil,token,Data("{}".utf8))
        case .sendCode(let email): (path,query,body) = ("otp",nil,["email":email,"create_user":true])
        case .verify(let email, let code): (path,query,body) = ("verify",nil,["type":"email","email":email,"token":code])
        case .apple(let token, let nonce):
            (path,query,body) = ("token","grant_type=id_token",["provider":"apple","id_token":token,"nonce":nonce])
        case .refresh(let token): (path,query,body) = ("token","grant_type=refresh_token",["refresh_token":token])
        }
        var parts = URLComponents(url:config.url.appendingPathComponent("auth/v1").appendingPathComponent(path),
                                  resolvingAgainstBaseURL:false)!
        parts.query = query
        var request = URLRequest(url:parts.url!,timeoutInterval:15)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue(config.key,forHTTPHeaderField:"apikey")
        request.httpBody = try? JSONSerialization.data(withJSONObject:body)
        return request
    }

    // The player's own rows. The database decides whose they are from the token.
    private func data(_ method: String, _ path: String, _ query: String?, _ token: String, _ body: Data? = nil) -> URLRequest {
        var parts = URLComponents(url:config.url.appendingPathComponent("rest/v1/"+path),resolvingAgainstBaseURL:false)!
        parts.query = query
        var request = URLRequest(url:parts.url!,timeoutInterval:15)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(config.key,forHTTPHeaderField:"apikey")
        request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        // Saving the same race again replaces it.
        if body != nil { request.setValue("resolution=merge-duplicates,return=minimal",forHTTPHeaderField:"Prefer") }
        return request
    }

    static func settings(_ data: Data) throws -> PlayerSettings.Saved? {
        do { return try JSONDecoder().decode([SettingsRow].self,from:data).first?.data } catch { throw AccountError.server }
    }

    static func debrief(_ data: Data) throws -> Debrief? {
        do { return try JSONDecoder().decode([DebriefRow].self,from:data).first?.report } catch { throw AccountError.server }
    }

    static func check(_ status: Int, for call: Call) throws {
        switch status {
        case 200..<300: return
        case 429: throw AccountError.tooMany
        case 400..<500:
            switch call {
            case .verify: throw AccountError.badCode
            // Supabase refuses a dead session with 400. Anything else may be a wrong key or a Wi-Fi login page.
            case .refresh where status == 400: throw AccountError.signedOut
            default: throw AccountError.server
            }
        default: throw AccountError.server
        }
    }

    static func session(_ data: Data, now: Date) throws -> AccountSession {
        struct Reply: Decodable {
            struct User: Decodable { let email: String? }
            let access_token: String, refresh_token: String
            let expires_in: Double?
            let user: User?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self,from:data) else { throw AccountError.server }
        return AccountSession(access:reply.access_token,refresh:reply.refresh_token,
                              expires:now.addingTimeInterval(reply.expires_in ?? 3600),email:reply.user?.email)
    }

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator:"@",omittingEmptySubsequences:false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") &&
            !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".") && !text.contains(" ")
    }
}
