import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Step 1: Fast setup of the number of people at the table (e.g. 8 friends), their names, and who paid the bill.
struct DinersSetupView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var newFriendName: String = ""
    @FocusState private var focusedDinerID: UUID?

    private let quickPresets = [2, 4, 6, 8, 10, 12]

    var body: some View {
        List {
            // Section 1: Table size quick selector
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Combien êtes-vous à table ?", systemImage: "person.3.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Stepper(
                            value: Binding(
                                get: { viewModel.session.diners.count },
                                set: { count in
                                    viewModel.mutate({ $0.setDinerCount(count, suggestedNames: viewModel.savedFriendNames) }, haptic: true)
                                }
                            ),
                            in: 1...30
                        ) {
                            Text("\(viewModel.session.diners.count)")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                        }
                        .fixedSize()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickPresets, id: \.self) { count in
                                let active = viewModel.session.diners.count == count
                                Button {
                                    viewModel.mutate({ $0.setDinerCount(count, suggestedNames: viewModel.savedFriendNames) }, haptic: true)
                                } label: {
                                    Text("\(count) pers.")
                                        .font(.subheadline.weight(active ? .bold : .medium))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule()
                                                .fill(active ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                                        )
                                        .foregroundStyle(active ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Nombre de convives")
            }

            // Section 2: Editable names for each person
            Section {
                ForEach(Array(viewModel.session.diners.enumerated()), id: \.element.id) { index, diner in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(DinerPalette.color(for: diner.colorIndex))
                                .frame(width: 34, height: 34)
                            Text(diner.initials)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                        }

                        TextField(
                            "Nom convive \(index + 1)",
                            text: Binding(
                                get: { diner.name },
                                set: { updated in
                                    viewModel.mutate({ $0.renameDiner(id: diner.id, newName: updated) })
                                }
                            )
                        )
                        .focused($focusedDinerID, equals: diner.id)
                        .submitLabel(.next)
                        .onSubmit {
                            if index + 1 < viewModel.session.diners.count {
                                focusedDinerID = viewModel.session.diners[index + 1].id
                            } else {
                                focusedDinerID = nil
                            }
                        }

                        Button {
                            viewModel.saveFriendToFavorites(diner.displayName)
                        } label: {
                            Image(systemName: "star")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Enregistrer \(diner.displayName) dans les favoris")

                        if viewModel.session.diners.count > 1 {
                            Button(role: .destructive) {
                                viewModel.mutate({ $0.removeDiner(id: diner.id) }, haptic: true)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    TextField("Ajouter un ami…", text: $newFriendName)
                        .submitLabel(.done)
                        .onSubmit(appendCustomDiner)
                    if !newFriendName.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button("Ajouter", action: appendCustomDiner)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            } header: {
                Text("Prénoms à table")
            } footer: {
                Text("Astuce : touchez Entrée sur le clavier pour passer rapidement au prénom suivant.")
            }

            // Section 3: Frequent Dubai Friends quick-add chips
            if !availableSavedFriends.isEmpty {
                Section("Ajout rapide — Amis fréquents") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableSavedFriends, id: \.self) { friend in
                                Button {
                                    viewModel.mutate({ _ = $0.addDiner(name: friend) }, haptic: true)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "plus")
                                            .font(.caption2.weight(.bold))
                                        Text(friend)
                                            .font(.subheadline)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                                    .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            // Section 4: Who paid the restaurant card terminal?
            Section {
                Picker(
                    "Réglé au restaurant par",
                    selection: Binding(
                        get: { viewModel.session.payerDinerID },
                        set: { newPayer in
                            viewModel.mutate({ $0.setPayer(dinerID: newPayer) }, haptic: true)
                        }
                    )
                ) {
                    Text("Chacun paie sa part au serveur").tag(UUID?.none)
                    ForEach(viewModel.session.diners) { diner in
                        Text("\(diner.displayName) a payé la carte").tag(UUID?.some(diner.id))
                    }
                }
            } header: {
                Text("Qui a réglé la facture ?")
            } footer: {
                Text("Si une personne a avancé toute la table, le résumé final indiquera exactement combien chacun lui doit.")
            }
        }
    }

    private var availableSavedFriends: [String] {
        let activeNames = Set(viewModel.session.diners.map { $0.displayName.lowercased() })
        return viewModel.savedFriendNames.filter { !activeNames.contains($0.lowercased()) }
    }

    private func appendCustomDiner() {
        let trimmed = newFriendName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        viewModel.mutate({ _ = $0.addDiner(name: trimmed) }, haptic: true)
        newFriendName = ""
    }
}
