import SwiftUI

/// Accueil affiché tant qu'il n'existe ni document ni période.
///
/// Rien n'est mémorisé : chaque étape se coche d'après les vraies données.
struct GettingStartedView: View {
    let onOpenSettings: (Int) -> Void
    let onNewClient: () -> Void
    let onNewInvoice: () -> Void

    @Environment(DataStore.self) private var dataStore

    private var company: CompanyInfo { dataStore.companyInfo }
    private var lang: AppLanguage { company.langueParDefaut }

    private struct Step {
        let title: String
        let hint: String
        let actionTitle: String
        let isComplete: Bool
        let action: () -> Void
    }

    private var steps: [Step] {
        [
            Step(
                title: L10n.startCompanyTitle(lang),
                hint: L10n.startCompanyHint(lang),
                actionTitle: L10n.startFillIn(lang),
                isComplete: company.missingLegalDetails == 0,
                action: { onOpenSettings(0) }
            ),
            Step(
                title: L10n.startPaymentTitle(lang),
                hint: L10n.startPaymentHint(lang),
                actionTitle: L10n.startFillIn(lang),
                isComplete: company.bankAccounts.contains { !$0.trimmedIBAN.isEmpty }
                    || company.wallets.contains { !$0.address.isEmpty },
                action: { onOpenSettings(2) }
            ),
            Step(
                title: L10n.startClientTitle(lang),
                hint: L10n.startClientHint(lang),
                actionTitle: L10n.quickCreateClient(lang),
                isComplete: !dataStore.clients.isEmpty,
                action: onNewClient
            ),
            Step(
                title: L10n.startInvoiceTitle(lang),
                hint: L10n.startInvoiceHint(lang),
                actionTitle: L10n.quickCreateInvoice(lang),
                isComplete: false,
                action: onNewInvoice
            )
        ]
    }

    var body: some View {
        let steps = steps
        let next = steps.firstIndex { !$0.isComplete }

        VStack(alignment: .leading, spacing: FacioLayout.sectionSpacing) {
            HStack(alignment: .top, spacing: FacioLayout.space16) {
                VStack(alignment: .leading, spacing: FacioLayout.space4) {
                    Text(L10n.firstLaunchTitle(lang))
                        .font(FacioFont.screenTitle)
                    Text(L10n.firstLaunchMessage(lang))
                        .font(FacioFont.screenSubtitle)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                languagePicker
            }

            SectionPanel {
                VStack(spacing: FacioLayout.space12) {
                    ForEach(steps.indices, id: \.self) { index in
                        if index > 0 { Divider() }
                        row(steps[index], isNext: index == next)
                    }
                }
            }
        }
        .frame(maxWidth: FacioLayout.contentMaxWidth, alignment: .leading)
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
            ChecklistRow(title: step.title, detail: step.hint, isComplete: step.isComplete)
                .accessibilityElement(children: .combine)
            if step.isComplete {
                Text(L10n.startStepDone(lang))
                    .font(FacioFont.secondary)
                    .foregroundStyle(Color.textSecondary)
            } else {
                // Un seul bouton plein : la prochaine étape.
                FacioButton(step.actionTitle, role: isNext ? .primary : .secondary, action: step.action)
                    .fixedSize()
                    .accessibilityHint(step.title)
            }
        }
        .frame(minHeight: FacioLayout.density.controlHeight)
    }
}
