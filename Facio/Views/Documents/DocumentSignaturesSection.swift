import SwiftUI

struct DocumentSignaturesSection: View {
    let document: Document
    let lang: AppLanguage
    let onAdd: () -> Void
    let onDelete: (TransactionSignature) -> Void
    @Environment(DataStore.self) private var dataStore

    var body: some View {
        SectionPanel(L10n.paymentProofsSection(lang), systemImage: "checkmark.seal") {
            VStack(alignment: .leading, spacing: FacioLayout.space8) {
                content
                Button {
                    onAdd()
                } label: {
                    Label(L10n.addSignature(lang), systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var content: some View {
        Group {
            if document.transactionSignatures.isEmpty {
                Text(L10n.noSignatures(lang))
                    .foregroundStyle(Color.textTertiary)
                    .padding(.vertical, FacioLayout.space8)
            } else {
                ForEach(document.transactionSignatures) { signature in
                    SignatureRowView(
                        document: document,
                        signature: signature,
                        lang: lang,
                        dateFormat: dataStore.companyInfo.formatDate,
                        numberFormat: dataStore.companyInfo.formatNombre
                    ) {
                        onDelete(signature)
                    }
                    Divider()
                }
            }
        }
    }
}

private struct SignatureRowView: View {
    let document: Document
    let signature: TransactionSignature
    let lang: AppLanguage
    let dateFormat: AppLanguage
    let numberFormat: AppLanguage
    let onDelete: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: FacioLayout.space2) {
                Text(signature.signature)
                    .font(FacioFont.monoCaption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: FacioLayout.space8) {
                    Text(signature.blockchain.label)
                        .font(FacioFont.captionSmall)
                        .padding(.horizontal, FacioLayout.space6)
                        .padding(.vertical, FacioLayout.space2)
                        .background(Color.appPrimary.opacity(0.1))
                        .clipShape(Capsule())
                    Text(signature.date.formattedDate(for: dateFormat))
                        .font(FacioFont.captionSmall)
                        .foregroundStyle(Color.textSecondary)
                    MoneyText(amount: signature.montant, currency: document.currency, lang: numberFormat)
                        .font(FacioFont.captionSmall)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Spacer()
            if let url = signature.explorerURL {
                Link(destination: url) {
                    Label(L10n.viewOn(lang, explorer: signature.explorerName), systemImage: "arrow.up.right.square")
                        .font(FacioFont.caption)
                }
            }
            FacioIconButton(
                systemImage: "trash",
                label: L10n.delete(lang),
                role: .destructive
            ) {
                onDelete()
            }
        }
        .padding(.vertical, FacioLayout.space4)
    }
}
