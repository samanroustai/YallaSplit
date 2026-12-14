import Foundation
import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif
#if canImport(UIKit)
import UIKit
#endif

/// The 4 guided steps of the YallaSplit user journey.
enum SplitStep: Int, CaseIterable, Identifiable {
    case diners = 0
    case receipt = 1
    case assign = 2
    case summary = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .diners: return "1. Table"
        case .receipt: return "2. Facture"
        case .assign: return "3. Partage"
        case .summary: return "4. Résumé"
        }
    }

    var icon: String {
        switch self {
        case .diners: return "person.3.fill"
        case .receipt: return "sparkles"
        case .assign: return "fork.knife"
        case .summary: return "checkmark.seal.fill"
        }
    }
}

/// Main observable view model driving the iPhone SwiftUI interface, persisting active sessions,
/// saved Dubai friends, and Gemini settings safely on device.
@MainActor
final class AppViewModel: ObservableObject {
    @Published var currentStep: SplitStep = .diners
    @Published private(set) var store: BillSessionStore
    @Published var selectedModel: GeminiModelOption
    @Published var savedFriendNames: [String]

    // Gemini scanning UI state
    @Published var isAnalyzingReceipt: Bool = false
    @Published var analysisStatusMessage: String = ""
    @Published var activeErrorMessage: String? = nil
    @Published var toastMessage: String? = nil
    @Published var showSettingsSheet: Bool = false
    #if canImport(UIKit)
    @Published var lastCapturedReceiptImage: UIImage? = nil
    #endif

    private let geminiService: GeminiReceiptService
    private static let sessionStorageKey = "yallasplit.active_session.v1"
    private static let savedFriendsKey = "yallasplit.saved_friends.v1"
    private static let selectedModelKey = "yallasplit.gemini_model.v1"

    init(geminiService: GeminiReceiptService = GeminiReceiptService()) {
        self.geminiService = geminiService

        // Restore saved model preference
        if let rawModel = UserDefaults.standard.string(forKey: Self.selectedModelKey),
           let opt = GeminiModelOption(rawValue: rawModel) {
            self.selectedModel = opt
        } else {
            self.selectedModel = .flash25
        }

        // Restore saved frequent friends (defaults to 8 realistic names)
        if let friends = UserDefaults.standard.stringArray(forKey: Self.savedFriendsKey), !friends.isEmpty {
            self.savedFriendNames = friends
        } else {
            self.savedFriendNames = SampleDubaiBills.defaultEightFriends
        }

        // Restore active session if available so closing the app mid-dinner never loses progress
        if let data = UserDefaults.standard.data(forKey: Self.sessionStorageKey),
           let decoded = try? JSONDecoder().decode(BillSession.self, from: data),
           !decoded.diners.isEmpty {
            self.store = BillSessionStore(session: decoded)
        } else {
            self.store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 8))
        }
    }

    var session: BillSession {
        store.session
    }

    var calculation: BillCalculationResult {
        store.calculation
    }

    // MARK: - API Key Management

    /// Resolves Gemini API key from:
    /// 1. Secure iOS Keychain (entered in Settings)
    /// 2. Xcode Scheme Environment Variable `GEMINI_API_KEY` (handy during Xcode Beta development)
    /// 3. `Info.plist` key `GEMINI_API_KEY` (if non-empty)
    var resolvedAPIKey: String {
        #if canImport(Security)
        if let keychainKey = KeychainHelper.loadAPIKey(), !keychainKey.isEmpty {
            return keychainKey
        }
        #endif
        if let envKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envKey.isEmpty {
            return envKey
        }
        if let plistKey = Bundle.main.object(forInfoDictionaryKey: "GEMINI_API_KEY") as? String {
            let trimmed = plistKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.hasPrefix("$(") {
                return trimmed
            }
        }
        return ""
    }

    var hasConfiguredAPIKey: Bool {
        !resolvedAPIKey.isEmpty
    }

    func saveAPIKey(_ newKey: String) {
        #if canImport(Security)
        KeychainHelper.saveAPIKey(newKey)
        #endif
        objectWillChange.send()
        showToast(newKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Clé API supprimée" : "Clé API Gemini enregistrée")
    }

    func setGeminiModel(_ option: GeminiModelOption) {
        selectedModel = option
        UserDefaults.standard.set(option.rawValue, forKey: Self.selectedModelKey)
    }

    func testGeminiConnection(candidateKey: String) async throws -> Bool {
        try await geminiService.verifyAPIKey(apiKey: candidateKey, model: selectedModel.rawValue)
    }

    // MARK: - Saved Friends

    func saveFriendToFavorites(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if !savedFriendNames.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
            savedFriendNames.append(clean)
            UserDefaults.standard.set(savedFriendNames, forKey: Self.savedFriendsKey)
            showToast("\(clean) ajouté aux favoris")
        }
    }

    func removeSavedFriend(_ name: String) {
        savedFriendNames.removeAll { $0 == name }
        UserDefaults.standard.set(savedFriendNames, forKey: Self.savedFriendsKey)
    }

    // MARK: - Store Mutation Wrapper (with auto-persistence & light haptics)

    func mutate(_ block: (inout BillSessionStore) -> Void, haptic: Bool = false) {
        block(&store)
        persistSession()
        if haptic {
            triggerSelectionHaptic()
        }
    }

    // MARK: - Gemini Receipt Vision Scan

    func analyzeReceiptPhoto(jpegData: Data) async {
        let key = resolvedAPIKey
        guard !key.isEmpty else {
            activeErrorMessage = GeminiServiceError.missingAPIKey.localizedDescription
            showSettingsSheet = true
            return
        }

        isAnalyzingReceipt = true
        activeErrorMessage = nil
        analysisStatusMessage = "Lecture de la facture avec \(selectedModel == .pro25 ? "Gemini 2.5 Pro" : "Gemini 2.5 Flash")…"

        do {
            let parsedReceipt = try await geminiService.analyzeReceiptImage(
                imageData: jpegData,
                mimeType: "image/jpeg",
                apiKey: key,
                model: selectedModel.rawValue
            )
            mutate({ s in
                s.loadReceipt(parsedReceipt)
            })
            triggerSuccessHaptic()
            showToast("\(parsedReceipt.items.count) articles détectés !")
        } catch {
            activeErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            triggerErrorHaptic()
        }

        isAnalyzingReceipt = false
        analysisStatusMessage = ""
    }

    func loadDemoDubaiBill(_ receipt: BillReceipt) {
        #if canImport(UIKit)
        lastCapturedReceiptImage = nil
        #endif
        mutate({ s in
            s.loadReceipt(receipt)
        }, haptic: true)
        showToast("Ticket démo chargé : \(receipt.restaurantName)")
    }

    // MARK: - Clipboard & Haptics

    func copyWhatsAppSummaryToClipboard(includeDetails: Bool) {
        let text = SettlementFormatter.formatWhatsAppSummary(
            session: session,
            calculation: calculation,
            includeItemDetails: includeDetails
        )
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
        triggerSuccessHaptic()
        showToast("Récapitulatif copié pour WhatsApp !")
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if self.toastMessage == message {
                withAnimation {
                    self.toastMessage = nil
                }
            }
        }
    }

    private func persistSession() {
        if let data = try? JSONEncoder().encode(store.session) {
            UserDefaults.standard.set(data, forKey: Self.sessionStorageKey)
        }
    }

    private func triggerSelectionHaptic() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    private func triggerSuccessHaptic() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    private func triggerErrorHaptic() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }
}

/// Consistent vibrant avatar colors for up to 12+ diners at the table.
enum DinerPalette {
    static let colors: [Color] = [
        Color(red: 0.08, green: 0.56, blue: 0.45), // Emerald Dubai
        Color(red: 0.82, green: 0.52, blue: 0.12), // Desert Gold
        Color(red: 0.16, green: 0.44, blue: 0.84), // Marina Blue
        Color(red: 0.82, green: 0.24, blue: 0.38), // Rose DIFC
        Color(red: 0.52, green: 0.30, blue: 0.82), // Royal Violet
        Color(red: 0.12, green: 0.62, blue: 0.72), // Teal Lagoon
        Color(red: 0.88, green: 0.38, blue: 0.16), // Terracotta
        Color(red: 0.36, green: 0.58, blue: 0.20), // Olive Grove
        Color(red: 0.68, green: 0.24, blue: 0.62), // Plum
        Color(red: 0.24, green: 0.34, blue: 0.54)  // Midnight Slate
    ]

    static func color(for index: Int) -> Color {
        let safeIdx = ((index % colors.count) + colors.count) % colors.count
        return colors[safeIdx]
    }
}
