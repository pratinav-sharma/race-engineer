import Foundation
import Security
import StoreKit

// The season pass, sold by Apple. ApexPassOn in Info.plist turns the limit on in release
// builds. Until then a test build stands in for the App Store and charges nothing.
@MainActor final class PassStore: ObservableObject {
    enum Plan: String, CaseIterable {
        case yearly, monthly
        var id: String { "dev.pratinav.ApexRadio.pass.\(rawValue)" }
    }

    @Published private(set) var active = false
    @Published private(set) var checked = false
    @Published private(set) var busy = false
    @Published private(set) var prices: PassPrices?
    @Published var problem = ""
    let on: Bool
    let testing: Bool
    private var products = [Product]()
    private var updates: Task<Void,Never>?
    private var checks = 0
    private static let testKey = "test.pass"

    init() {
        let live = Bundle.main.object(forInfoDictionaryKey:"ApexPassOn") as? Bool ?? false
        #if DEBUG
        testing = !live
        #else
        testing = false
        #endif
        on = live || testing
    }

    // Unknown is treated as paid, so nobody is stopped while the App Store is checked.
    var required: Bool { state == .needed }
    var state: PassState { !on || !checked ? .unknown : active ? .held : .needed }

    func start() async {
        guard on, updates == nil else { return }
        if !testing {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update { await transaction.finish() }
                    await self?.check()
                }
            }
        }
        await check()
        await load()
    }

    func check() async {
        guard on else { return }
        checks += 1
        let turn = checks
        if testing {
            active = UserDefaults.standard.bool(forKey:Self.testKey)
        } else {
            var found = false
            for await entitlement in Transaction.currentEntitlements {
                if case .verified(let transaction) = entitlement, Plan.allCases.contains(where: { $0.id == transaction.productID }) {
                    found = true
                }
            }
            // A purchase or a newer check has already answered.
            guard turn == checks else { return }
            active = found
        }
        checked = true
    }

    func load() async {
        guard on, prices == nil else { return }
        if testing {
            prices = PassPrices(yearly:"$19.99",monthly:"$2.99",yearlyCost:19.99,monthlyCost:2.99)
            return
        }
        products = (try? await Product.products(for:Plan.allCases.map(\.id))) ?? []
        guard let yearly = product(.yearly), let monthly = product(.monthly) else { return }
        prices = PassPrices(yearly:yearly.displayPrice,monthly:monthly.displayPrice,
                            yearlyCost:yearly.price,monthlyCost:monthly.price)
    }

    func buy(_ plan: Plan) async {
        await attempt("The purchase didn’t finish. If you were charged, tap Restore purchases.") {
            if self.testing {
                try await Task.sleep(nanoseconds:600_000_000)
                UserDefaults.standard.set(true,forKey:Self.testKey)
                self.unlock()
                return
            }
            guard let product = self.product(plan) else { throw CancellationError() }
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                self.unlock()
                await transaction.finish()
            case .success(.unverified): throw CancellationError()
            case .pending: self.problem = "Waiting for approval. Your pass starts as soon as it’s approved."
            case .userCancelled: break
            @unknown default: break
            }
        }
    }

    func restore() async {
        await attempt("Couldn’t reach the App Store. Try again in a moment.") {
            if !self.testing {
                do { try await AppStore.sync() }
                catch StoreKitError.userCancelled { return }
            }
            await self.check()
            if !self.active { self.problem = "No season pass found on this Apple Account." }
        }
    }

    private func product(_ plan: Plan) -> Product? { products.first { $0.id == plan.id } }

    private func attempt(_ failure: String, _ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        problem = ""
        defer { busy = false }
        do { try await work() } catch { problem = failure }
    }

    private func unlock() {
        checks += 1
        active = true
        checked = true
    }

    #if DEBUG
    func endTestPass() async {
        guard testing else { return }
        UserDefaults.standard.removeObject(forKey:Self.testKey)
        await check()
    }
    #endif
}

// Kept in the Keychain because it outlasts deleting and reinstalling the app.
struct FreeRaceShelf {
    private var slot: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"dev.pratinav.ApexRadio.races",
         kSecAttrAccount as String:"free"]
    }

    var saved: FreeRaces {
        var query = slot
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&found) == errSecSuccess, let data = found as? Data else { return FreeRaces() }
        return (try? JSONDecoder().decode(FreeRaces.self,from:data)) ?? FreeRaces()
    }

    func keep(_ races: FreeRaces) {
        guard let data = try? JSONEncoder().encode(races) else { return }
        // Update in place, so a failure leaves the old count.
        guard SecItemUpdate(slot as CFDictionary,[kSecValueData as String:data] as CFDictionary) == errSecItemNotFound else { return }
        var item = slot
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary,nil)
    }
}
