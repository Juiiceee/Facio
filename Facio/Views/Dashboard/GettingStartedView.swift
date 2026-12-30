import SwiftUI

/// Accueil affiché tant qu'il n'existe ni document ni période.
///
/// Les étapes s'ouvrent sur place, avec les formulaires des Réglages et de la
/// fiche client : on n'a jamais à retrouver le chemin du tableau de bord.
/// Rien n'est mémorisé : chaque étape se coche d'après les vraies données.
struct GettingStartedView: View {
    let onNewInvoice: () -> Void

    private enum Step: Int, CaseIterable {
        case company, payment, client, invoice
    }

    @Environment(DataStore.self) private var dataStore
    @State private var openStep: Step?
    /// Client en cours de saisie, ajouté au carnet dès qu'il porte un nom.
    @State private var draftClient = ClientInfo()

    private var company: CompanyInfo { dataStore.companyInfo }
    private var lang: AppLanguage { company.langueParDefaut }
    private var client: ClientInfo { dataStore.clients.first ?? draftClient }

    var body: some View {
        if let openStep {
            stepPage(openStep)
        } else {
            overview
        }
    }

    // MARK: - Liste des étapes

    private var overview: some View {
        let next = Step.allCases.first { !isComplete($0) }

        return ScrollView {
            VStack(alignment: .leading, spacing: FacioLayout.sectionSpacing) {
                HStack(alignment: .top, spacing: FacioLayout.space16) {
                    header(title: L10n.firstLaunchTitle(lang), subtitle: L10n.firstLaunchMessage(lang))
                    Spacer()
                    languagePicker
                }

                SectionPanel {
                    VStack(spacing: FacioLayout.space12) {
                        ForEach(Step.allCases, id: \.self) { step in
                            if step != .company { Divider() }
                            row(step, isNext: step == next)
                        }
                    }
                }
            }
            .padding(FacioLayout.screenPadding)
            .frame(maxWidth: FacioLayout.contentMaxWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// L'app démarre en français : le choix doit être visible dès l'accueil.
    private var languagePicker: some View {
        Picker(L10n.language(lang), selection: Binding(
            get: { company.langueParDefaut },
            set: { company.langueParDefaut = $0; dataStore.companyUpdated() }
        )) {
            ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }

    private func row(_ step: Step, isNext: Bool) -> some View {
        HStack(spacing: FacioLayout.space16) {
            ChecklistRow(title: title(step), detail: hint(step), isComplete: isComplete(step))
                .accessibilityElement(children: .combine)
                .accessibilityValue(isComplete(step) ? L10n.startStepDone(lang) : "")
            // Un seul bouton plein : la prochaine étape.
            FacioButton(actionTitle(step), role: isNext ? .primary : .secondary) { open(step) }
                .fixedSize()
                .accessibilityHint(title(step))
        }
    }

    // MARK: - Une étape

    private func stepPage(_ step: Step) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: FacioLayout.space4) {
                        Text(L10n.startStepCount(lang, step: step.rawValue + 1, total: Step.allCases.count))
                            .font(FacioFont.secondary)
                            .foregroundStyle(Color.textSecondary)
                        header(title: title(step), subtitle: hint(step))
                    }
                    .padding([.horizontal, .top], FacioLayout.screenPadding)

                    form(step)
                }
                .frame(maxWidth: FacioLayout.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
            // Chaque étape s'ouvre en haut de page.
            .id(step)

            Divider()
            HStack {
                FacioButton(L10n.startBackToSteps(lang), role: .secondary) { openStep = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                // Rien n'est obligatoire : tant que l'étape est incomplète, le
                // bouton le dit au lieu de laisser croire à un passage forcé.
                if let next = Step(rawValue: step.rawValue + 1) {
                    if !isComplete(step) {
                        FacioButton(L10n.later(lang), role: .secondary) {
                            // « Plus tard » ne crée jamais de facture.
                            openStep = next == .invoice ? nil : next
                        }
                    } else {
                        FacioButton(next == .invoice ? actionTitle(next) : L10n.startNext(lang)) { open(next) }
                    }
                }
            }
            .padding(.horizontal, FacioLayout.screenPadding)
            .padding(.vertical, FacioLayout.space12)
        }
    }

    @ViewBuilder
    private func form(_ step: Step) -> some View {
        switch step {
        case .company:
            CompanySettingsView()
        case .payment:
            PaymentSettingsView()
        case .client:
            ClientInformationSection(client: client)
                .padding(FacioLayout.screenPadding)
                .onChange(of: [
                    client.nom, client.adresse, client.codePostal, client.ville,
                    client.email, client.siret, client.tva, client.ape
                ]) { saveClient() }
        case .invoice:
            EmptyView()
        }
    }

    // MARK: - Contenu

    private func header(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: FacioLayout.space4) {
            Text(title)
                .font(FacioFont.screenTitle)
            Text(subtitle)
                .font(FacioFont.screenSubtitle)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func title(_ step: Step) -> String {
        switch step {
        case .company: L10n.startCompanyTitle(lang)
        case .payment: L10n.startPaymentTitle(lang)
        case .client: L10n.startClientTitle(lang)
        case .invoice: L10n.startInvoiceTitle(lang)
        }
    }

    private func hint(_ step: Step) -> String {
        switch step {
        case .company: L10n.startCompanyHint(lang)
        case .payment: L10n.startPaymentHint(lang)
        case .client: L10n.startClientHint(lang)
        case .invoice: L10n.startInvoiceHint(lang)
        }
    }

    private func actionTitle(_ step: Step) -> String {
        if step == .invoice { return L10n.quickCreateInvoice(lang) }
        return isComplete(step) ? L10n.startEdit(lang) : L10n.startFillIn(lang)
    }

    private func isComplete(_ step: Step) -> Bool {
        switch step {
        case .company:
            company.missingLegalDetails == 0
        case .payment:
            company.bankAccounts.contains { !$0.trimmedIBAN.isEmpty }
                || company.wallets.contains { !$0.address.isEmpty }
        case .client:
            dataStore.clients.contains { !isBlank($0.nom) }
        case .invoice:
            false
        }
    }

    // MARK: - Actions

    private func open(_ step: Step) {
        if step == .invoice {
            onNewInvoice()
        } else {
            openStep = step
        }
    }

    private func saveClient() {
        if dataStore.clients.contains(client) {
            dataStore.clientUpdated(client)
        } else if !isBlank(client.nom) {
            dataStore.addClient(client)
        }
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
