import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif

/// Secure Gemini API configuration, model selector, and saved Dubai friends management.
struct SettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: AppViewModel

    @State private var apiKeyInput: String = ""
    @State private var isTestingKey: Bool = false
    @State private var testFeedback: (success: Bool, message: String)? = nil
    @State private var newSavedFriend: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Collez votre clé API Google Gemini (AIza…)", text: $apiKeyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack {
                        Button("Enregistrer dans le Trousseau") {
                            viewModel.saveAPIKey(apiKeyInput)
                            testFeedback = (true, "Clé sauvegardée de façon chiffrée dans le Trousseau iOS.")
                        }
                        .font(.subheadline.weight(.semibold))

                        Spacer()

                        if viewModel.hasConfiguredAPIKey {
                            Button("Effacer", role: .destructive) {
                                apiKeyInput = ""
                                viewModel.saveAPIKey("")
                                testFeedback = nil
                            }
                            .font(.footnote)
                        }
                    }

                    Button {
                        Task { await runConnectionCheck() }
                    } label: {
                        HStack(spacing: 8) {
                            if isTestingKey {
                                ProgressView()
                            } else {
                                Image(systemName: "bolt.horizontal.circle.fill")
                            }
                            Text("Tester la connexion à Gemini")
                        }
                    }
                    .disabled(isTestingKey || apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)

                    if let feedback = testFeedback {
                        Label(
                            feedback.message,
                            systemImage: feedback.success ? "checkmark.circle.fill" : "xmark.octagon.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(feedback.success ? .green : .red)
                    }
                } header: {
                    Text("Clé API Google Gemini")
                } footer: {
                    Text("Votre clé est stockée uniquement dans le Trousseau sécurisé (Keychain) de votre iPhone. Astuce Xcode : vous pouvez aussi définir la variable d'environnement GEMINI_API_KEY dans le Scheme Xcode.")
                }

                Section("Modèle IA Vision") {
                    Picker(
                        "Modèle",
                        selection: Binding(
                            get: { viewModel.selectedModel },
                            set: { viewModel.setGeminiModel($0) }
                        )
                    ) {
                        ForEach(GeminiModelOption.allCases, id: \.self) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Amis fréquents (ajout rapide à table)") {
                    ForEach(viewModel.savedFriendNames, id: \.self) { friend in
                        HStack {
                            Text(friend)
                            Spacer()
                            Button(role: .destructive) {
                                viewModel.removeSavedFriend(friend)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        TextField("Ajouter un prénom récurrent…", text: $newSavedFriend)
                        if !newSavedFriend.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button("Ajouter") {
                                viewModel.saveFriendToFavorites(newSavedFriend)
                                newSavedFriend = ""
                            }
                        }
                    }
                }
            }
            .navigationTitle("Réglages YallaSplit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onAppear {
                apiKeyInput = viewModel.resolvedAPIKey
            }
        }
    }

    private func runConnectionCheck() async {
        isTestingKey = true
        testFeedback = nil
        do {
            _ = try await viewModel.testGeminiConnection(candidateKey: apiKeyInput)
            viewModel.saveAPIKey(apiKeyInput)
            testFeedback = (true, "Connexion Gemini réussie ! Clé opérationnelle.")
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            testFeedback = (false, msg)
        }
        isTestingKey = false
    }
}
