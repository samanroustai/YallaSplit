import SwiftUI
import PhotosUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Step 2: Snap or import the restaurant bill photo, parse via Gemini AI, audit total reconciliation,
/// split multi-quantity lines, and fine-tune items, pro-rata discounts, and UAE taxes/fees.
struct ScanAndVerifyBillView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showCameraSheet = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    // Add / Edit item modal state
    @State private var editingItem: EditableItemSheetState? = nil
    @State private var showAddDiscountSheet = false
    @State private var showAddChargeSheet = false

    var body: some View {
        List {
            captureAndGeminiSection

            if viewModel.isAnalyzingReceipt {
                analyzingProgressSection
            }

            if let err = viewModel.activeErrorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Lecture Gemini interrompue", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if !viewModel.hasConfiguredAPIKey {
                            Button("Configurer ma clé Gemini") {
                                viewModel.showSettingsSheet = true
                            }
                            .font(.footnote.weight(.semibold))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if !viewModel.session.receipt.items.isEmpty {
                reconciliationAuditSection
            }

            restaurantHeaderSection
            itemsEditorSection
            discountsSection
            uaeTaxesAndFeesSection
        }
        #if canImport(UIKit)
        .sheet(isPresented: $showCameraSheet) {
            CameraImagePicker(sourceType: .camera) { image, jpegData in
                viewModel.lastCapturedReceiptImage = image
                Task {
                    await viewModel.analyzeReceiptPhoto(jpegData: jpegData)
                }
            }
            .ignoresSafeArea()
        }
        #endif
        .onChange(of: selectedPhotoItem) { _, newValue in
            guard let item = newValue else { return }
            Task {
                if let rawData = try? await item.loadTransferable(type: Data.self) {
                    #if canImport(UIKit)
                    if let uiImage = UIImage(data: rawData),
                       let compressed = ImageCompressor.prepareReceiptJPEG(from: uiImage) {
                        viewModel.lastCapturedReceiptImage = uiImage
                        await viewModel.analyzeReceiptPhoto(jpegData: compressed)
                    } else {
                        await viewModel.analyzeReceiptPhoto(jpegData: rawData)
                    }
                    #else
                    await viewModel.analyzeReceiptPhoto(jpegData: rawData)
                    #endif
                }
                selectedPhotoItem = nil
            }
        }
        .sheet(item: $editingItem) { state in
            ItemEditorSheet(
                initialState: state,
                currency: viewModel.session.receipt.currency
            ) { saved in
                if let existingID = saved.existingID {
                    viewModel.mutate({ s in
                        s.updateItem(
                            id: existingID,
                            name: saved.name,
                            quantity: saved.quantity,
                            lineTotalFils: saved.lineTotalFils,
                            category: saved.category
                        )
                    }, haptic: true)
                } else {
                    viewModel.mutate({ s in
                        _ = s.addItem(
                            name: saved.name,
                            quantity: saved.quantity,
                            lineTotalFils: saved.lineTotalFils,
                            category: saved.category
                        )
                    }, haptic: true)
                }
            }
        }
        .sheet(isPresented: $showAddDiscountSheet) {
            DiscountEditorSheet(currency: viewModel.session.receipt.currency) { label, mode in
                viewModel.mutate({ _ = $0.addDiscount(label: label, value: mode) }, haptic: true)
            }
        }
        .sheet(isPresented: $showAddChargeSheet) {
            ChargeEditorSheet(currency: viewModel.session.receipt.currency) { kind, label, mode, isInclusive in
                viewModel.mutate({ _ = $0.addCharge(kind: kind, label: label, value: mode, isInclusive: isInclusive) }, haptic: true)
            }
        }
    }

    // MARK: - Section 1: Camera, PhotosPicker & Dubai Sample Bills

    private var captureAndGeminiSection: some View {
        Section {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        #if canImport(UIKit)
                        if CameraImagePicker.isCameraAvailable {
                            showCameraSheet = true
                        } else {
                            viewModel.showToast("Caméra indisponible sur le Simulateur — utilisez Photos ou un ticket Démo")
                        }
                        #endif
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.fill")
                                .font(.title3)
                            Text("Prendre la bill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor)
                        )
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.title3)
                            Text("Photothèque")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    Button("🍝 Il Borro Jumeirah (8 pers. • -15% • Muni 7% + Svc 10% + VAT 5%)") {
                        viewModel.loadDemoDubaiBill(SampleDubaiBills.ilBorroJumeirahBill())
                    }
                    Button("🍣 Zuma DIFC (Entertainer -210 AED • Svc 10% + VAT 5%)") {
                        viewModel.loadDemoDubaiBill(SampleDubaiBills.zumaDIFCBill())
                    }
                    Button("🌴 Marina Lounge (Fazaa -100 AED • TVA 5% déjà incluse)") {
                        viewModel.loadDemoDubaiBill(SampleDubaiBills.marinaVATInclusiveBill())
                    }
                } label: {
                    HStack {
                        Image(systemName: "sparkles")
                        Text("Charger une facture exemple de Dubaï")
                            .font(.footnote.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(uiColor: .tertiarySystemFill))
                    )
                }
            }
            .padding(.vertical, 4)
        } header: {
            HStack {
                Text("Scan IA Gemini")
                Spacer()
                Text(viewModel.hasConfiguredAPIKey ? "Clé Gemini active" : "Clé requise pour photo")
                    .font(.caption2)
                    .foregroundStyle(viewModel.hasConfiguredAPIKey ? .green : .orange)
            }
        }
    }

    private var analyzingProgressSection: some View {
        Section {
            HStack(spacing: 14) {
                ProgressView()
                VStack(alignment: .leading, spacing: 3) {
                    Text(viewModel.analysisStatusMessage)
                        .font(.subheadline.weight(.semibold))
                    Text("Extraction des plats, remises et taxes UAE (Municipality, Service, VAT)…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Section 2: Control #1 Mathematical Audit Banner

    private var reconciliationAuditSection: some View {
        let report = viewModel.calculation.report
        let currency = viewModel.session.receipt.currency
        let ocrMatches = report.matchesPrintedReceiptTotal
        let allExact = report.isItemSumExact && ocrMatches

        return Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: allExact ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(allExact ? .green : .orange)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(allExact ? "Contrôle Total Facture : 100% Exact" : "Écart détecté avec le total imprimé")
                            .font(.subheadline.weight(.bold))
                        Text("Somme des montants proposés par plat = \(Money.format(report.sumOfProposedItemTotalsFils, currency: currency))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let printed = report.printedReceiptTotalFils, !ocrMatches {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Total calculé : \(Money.format(report.calculatedBillTotalFils, currency: currency))")
                                .font(.caption.monospacedDigit())
                            Text("Total lu sur ticket : \(Money.format(printed, currency: currency))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                        }
                        Spacer()
                        Button("Aligner sur le ticket") {
                            viewModel.mutate({ $0.reconcileToPrintedTotalIfNeeded() }, haptic: true)
                        }
                        .font(.caption.weight(.bold))
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Section 3: Restaurant Name

    private var restaurantHeaderSection: some View {
        Section("Restaurant") {
            TextField(
                "Nom du restaurant (ex: Zuma DIFC, Il Borro…)",
                text: Binding(
                    get: { viewModel.session.receipt.restaurantName },
                    set: { name in viewModel.mutate({ $0.setRestaurantName(name) }) }
                )
            )
        }
    }

    // MARK: - Section 4: Line Items + Live Effective Price + Multi-Quantity Split

    private var itemsEditorSection: some View {
        let calcItemsByID = Dictionary(
            uniqueKeysWithValues: viewModel.calculation.items.map { ($0.itemID, $0) }
        )
        let currency = viewModel.session.receipt.currency

        return Section {
            ForEach(viewModel.session.receipt.items) { item in
                let itemCalc = calcItemsByID[item.id]
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: item.category.sfSymbolName)
                            .font(.subheadline)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.accentColor.opacity(0.12)))

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                if item.quantity > 1 {
                                    Text("\(item.quantity)×")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                                        .foregroundStyle(.orange)
                                }
                                Text(item.name)
                                    .font(.subheadline.weight(.medium))
                            }

                            if let c = itemCalc {
                                HStack(spacing: 6) {
                                    Text("Menu : \(Money.format(c.grossFils, currency: currency))")
                                    if c.proratedDiscountFils > 0 {
                                        Text("• Remise -\(Money.format(c.proratedDiscountFils, includeCurrency: false))")
                                            .foregroundStyle(.green)
                                    }
                                    if c.proratedTaxAndFeesFils > 0 {
                                        Text("• Taxes +\(Money.format(c.proratedTaxAndFeesFils, includeCurrency: false))")
                                    }
                                }
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Money.format(itemCalc?.effectiveTotalFils ?? item.lineTotalFils, currency: currency))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                            Text("net + taxes")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editingItem = EditableItemSheetState(existingItem: item)
                    }

                    if item.quantity > 1 {
                        Button {
                            viewModel.mutate({ _ = $0.splitMultiQuantityItemIntoUnits(itemID: item.id) }, haptic: true)
                            viewModel.showToast("Séparé en \(item.quantity) lignes individuelles")
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.branch")
                                Text("Séparer en \(item.quantity) lignes unitaires (\(Money.format(item.approximateUnitFils, currency: currency)) menu)")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.leading, 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        viewModel.mutate({ $0.removeItem(id: item.id) }, haptic: true)
                    } label: {
                        Label("Supprimer", systemImage: "trash")
                    }
                    Button {
                        editingItem = EditableItemSheetState(existingItem: item)
                    } label: {
                        Label("Modifier", systemImage: "pencil")
                    }
                    .tint(.blue)
                }
            }

            Button {
                editingItem = EditableItemSheetState()
            } label: {
                Label("Ajouter un plat ou une boisson", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
            }
        } header: {
            HStack {
                Text("Articles (\(viewModel.session.receipt.items.count))")
                Spacer()
                Text("Menu : \(Money.format(viewModel.calculation.report.itemsGrossSubtotalFils, currency: currency))")
                    .font(.caption.monospacedDigit())
            }
        } footer: {
            Text("Chaque montant affiché à droite intègre déjà les remises et taxes au prorata. Touchez une ligne pour la modifier.")
        }
    }

    // MARK: - Section 5: Bottom-Line Discounts (Pro-Rata)

    private var discountsSection: some View {
        let currency = viewModel.session.receipt.currency
        let resolved = viewModel.calculation.resolvedDiscounts

        return Section {
            ForEach(resolved) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.discount.label)
                            .font(.subheadline.weight(.medium))
                        if case .percentage(let pct) = entry.discount.value {
                            Text(String(format: "%.1f%% appliqué au prorata de tous les items", pct))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Montant réparti au prorata de tous les items")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text("-\(Money.format(entry.amountFils, currency: currency))")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.green)

                    Button(role: .destructive) {
                        viewModel.mutate({ $0.removeDiscount(id: entry.discount.id) }, haptic: true)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                showAddDiscountSheet = true
            } label: {
                Label("Ajouter une remise (Entertainer, Zomato, Fazaa, %…)", systemImage: "tag.fill")
                    .font(.subheadline.weight(.medium))
            }
        } header: {
            Text("Remises en bas de facture (Prorata)")
        }
    }

    // MARK: - Section 6: UAE Taxes & Fees (Municipality 7%, Service 10%, VAT 5%)

    private var uaeTaxesAndFeesSection: some View {
        let currency = viewModel.session.receipt.currency
        let resolved = viewModel.calculation.resolvedCharges

        return Section {
            ForEach(resolved) { entry in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.charge.label)
                            .font(.subheadline.weight(.medium))
                        Button {
                            viewModel.mutate({
                                $0.updateCharge(id: entry.charge.id, isInclusive: !entry.charge.isInclusive)
                            }, haptic: true)
                        } label: {
                            Text(entry.charge.isInclusive ? "Déjà incluse dans les prix (info)" : "Ajoutée en bas de facture (prorata)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(entry.charge.isInclusive ? Color.secondary.opacity(0.15) : Color.blue.opacity(0.14))
                                )
                                .foregroundStyle(entry.charge.isInclusive ? Color.secondary : Color.blue)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Text(
                        entry.charge.isInclusive
                            ? "(\(Money.format(entry.amountFils, currency: currency)))"
                            : "+\(Money.format(entry.amountFils, currency: currency))"
                    )
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(entry.charge.isInclusive ? .secondary : .primary)

                    Button(role: .destructive) {
                        viewModel.mutate({ $0.removeCharge(id: entry.charge.id) }, haptic: true)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                showAddChargeSheet = true
            } label: {
                Label("Ajouter une taxe ou frais (Municipality, Service, TVA…)", systemImage: "percent")
                    .font(.subheadline.weight(.medium))
            }

            if !viewModel.session.receipt.items.isEmpty {
                Button {
                    viewModel.mutate({ $0.applyStandardDubaiExclusiveTaxesPreset() }, haptic: true)
                    viewModel.showToast("Preset Dubaï (7% Muni + 10% Service + 5% VAT) appliqué")
                } label: {
                    Label("Appliquer le preset Dubaï (7% Muni + 10% Service + 5% VAT)", systemImage: "building.2.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Taxes & Frais Émirats (Municipality, Service, VAT)")
        } footer: {
            Text("Touchez le badge bleu/gris d'une taxe pour basculer entre « Ajoutée en bas » et « Déjà incluse dans les prix ».")
        }
    }
}

// MARK: - Helper Editor Sheets for Step 2

struct EditableItemSheetState: Identifiable {
    let id = UUID()
    var existingID: UUID?
    var name: String
    var quantity: Int
    var priceText: String
    var category: ItemCategory
    var lineTotalFils: Int64

    init() {
        self.existingID = nil
        self.name = ""
        self.quantity = 1
        self.priceText = ""
        self.category = .food
        self.lineTotalFils = 0
    }

    init(existingItem: BillItem) {
        self.existingID = existingItem.id
        self.name = existingItem.name
        self.quantity = existingItem.quantity
        self.priceText = Money.format(existingItem.lineTotalFils, includeCurrency: false)
        self.category = existingItem.category
        self.lineTotalFils = existingItem.lineTotalFils
    }
}

private struct ItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var state: EditableItemSheetState
    let currency: String
    let onSave: (EditableItemSheetState) -> Void

    init(initialState: EditableItemSheetState, currency: String, onSave: @escaping (EditableItemSheetState) -> Void) {
        _state = State(initialValue: initialState)
        self.currency = currency
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Détails de l'article") {
                    TextField("Nom (ex: Pizza Tartufo, Acqua Panna…)", text: $state.name)
                    Stepper("Quantité : \(state.quantity)", value: $state.quantity, in: 1...50)
                    HStack {
                        Text("Prix total ligne (\(currency))")
                        Spacer()
                        TextField("0.00", text: $state.priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("Catégorie", selection: $state.category) {
                        ForEach(ItemCategory.allCases, id: \.self) { cat in
                            Label(cat.frenchLabel, systemImage: cat.sfSymbolName).tag(cat)
                        }
                    }
                }
            }
            .navigationTitle(state.existingID == nil ? "Nouvel article" : "Modifier l'article")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        guard let fils = Money.parseFils(state.priceText), fils >= 0 else { return }
                        var updated = state
                        updated.lineTotalFils = fils
                        onSave(updated)
                        dismiss()
                    }
                    .disabled(state.name.trimmingCharacters(in: .whitespaces).isEmpty || Money.parseFils(state.priceText) == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct DiscountEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let currency: String
    let onSave: (String, ValueMode) -> Void

    @State private var label: String = "Entertainer / Remise"
    @State private var isPercentage: Bool = false
    @State private var valueText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Remise en bas de facture") {
                    TextField("Libellé (ex: Entertainer, Zomato -20%, Fazaa)", text: $label)
                    Picker("Type", selection: $isPercentage) {
                        Text("Montant fixe (\(currency))").tag(false)
                        Text("Pourcentage (%)").tag(true)
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text(isPercentage ? "Pourcentage (%)" : "Montant (\(currency))")
                        Spacer()
                        TextField(isPercentage ? "15" : "100.00", text: $valueText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .navigationTitle("Ajouter une remise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        if isPercentage {
                            let clean = valueText.replacingOccurrences(of: ",", with: ".")
                            if let pct = Double(clean), pct > 0 {
                                onSave(label, .percentage(min(100, pct)))
                                dismiss()
                            }
                        } else if let fils = Money.parseFils(valueText), fils > 0 {
                            onSave(label, .fixed(fils: fils))
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct ChargeEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let currency: String
    let onSave: (ChargeKind, String, ValueMode, Bool) -> Void

    @State private var kind: ChargeKind = .municipalityFee
    @State private var customLabel: String = ChargeKind.municipalityFee.defaultFrenchLabel
    @State private var isPercentage: Bool = true
    @State private var valueText: String = "7"
    @State private var isInclusive: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Taxe ou Frais UAE") {
                    Picker("Type de frais", selection: $kind) {
                        ForEach(ChargeKind.allCases, id: \.self) { k in
                            Text(k.defaultFrenchLabel).tag(k)
                        }
                    }
                    .onChange(of: kind) { _, newKind in
                        customLabel = newKind.defaultFrenchLabel
                        switch newKind {
                        case .municipalityFee:
                            isPercentage = true; valueText = "7"
                        case .serviceCharge:
                            isPercentage = true; valueText = "10"
                        case .vat:
                            isPercentage = true; valueText = "5"
                        case .tourismOrDIFC, .deliveryOrOther:
                            isPercentage = false; valueText = ""
                        }
                    }

                    TextField("Libellé sur le ticket", text: $customLabel)

                    Picker("Mode de calcul", selection: $isPercentage) {
                        Text("Pourcentage (%)").tag(true)
                        Text("Montant ticket (\(currency))").tag(false)
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text(isPercentage ? "Taux (%)" : "Montant (\(currency))")
                        Spacer()
                        TextField(isPercentage ? "7" : "42.00", text: $valueText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    Toggle("Déjà incluse dans les prix des plats", isOn: $isInclusive)
                }
            }
            .navigationTitle("Ajouter une taxe UAE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        if isPercentage {
                            let clean = valueText.replacingOccurrences(of: ",", with: ".")
                            if let pct = Double(clean), pct > 0 {
                                onSave(kind, customLabel, .percentage(pct), isInclusive)
                                dismiss()
                            }
                        } else if let fils = Money.parseFils(valueText), fils > 0 {
                            onSave(kind, customLabel, .fixed(fils: fils), isInclusive)
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
