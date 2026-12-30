import SwiftUI

struct DocumentEditorView: View {
    var document: Document
    /// Ouvrir un autre document — la facture tirée d'un devis.
    var onOpenDocument: (Document) -> Void = { _ in }

    @Environment(DataStore.self) private var dataStore

    @State private var showClientPicker = false
    @State private var showPreview = false
    @State private var showAddSignature = false
    /// Tiroir de conformité, sous le breakpoint de l'inspecteur latéral.
    @State private var showInspectorDrawer = false
    @State private var showPDFGenerationAlert = false
    @State private var showPDFExportAlert = false
    @State private var attachmentCopyFailures = 0
    @State private var showAttachmentCopyAlert = false
    /// Envoi demandé sur un document incomplet, en attente de confirmation.
    @State private var incompleteTransition: DocumentTransition?
    @State private var showEmailUnavailableAlert = false
    @State private var showFacturXAlert = false
    @State private var facturXAlertMessage = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ToastCenter.self) private var toastCenter
    @State private var signatureCountBeforeSheet = 0

    // Debounce timer for auto-save
    @State private var saveTask: Task<Void, Never>?

    private var lang: AppLanguage { dataStore.companyInfo.langueParDefaut }

    private var allDocuments: [Document] {
        dataStore.documents.sorted { $0.dateCreation > $1.dateCreation }
    }

    private var clients: [ClientInfo] {
        dataStore.clients.sorted { $0.nom < $1.nom }
    }

    private var company: CompanyInfo {
        dataStore.companyInfo
    }

    private var availablePaymentModes: [PaymentMode] {
        document.currency.isCrypto ? PaymentMode.allCases : [.aucun, .virement]
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled {
                saveDocument()
            }
        }
    }

    private func saveDocument() {
        saveTask?.cancel()
        saveTask = nil
        dataStore.documentUpdated(document)
    }

    private func prepareAccountingConversionIfNeeded() {
        let referenceCurrency = company.deviseComptable
        if document.currency == referenceCurrency {
            document.clearAccountingConversion()
        } else if document.accountingCurrency == nil {
            document.accountingCurrency = referenceCurrency
        }
    }

    private func presentAddSignatureSheet() {
        signatureCountBeforeSheet = document.transactionSignatures.count
        showAddSignature = true
    }

    var body: some View {
        GeometryReader { geometry in
            let usesSideInspector = geometry.size.width >= FacioLayout.documentInspectorBreakpoint

            HStack(spacing: 0) {
                // Re-pose le conteneur responsive : quand l'inspecteur latéral est
                // visible, la largeur réelle de la colonne de contenu est plus
                // étroite que la colonne détail mesurée par ContentView.
                documentMainScroll()
                    .frame(maxWidth: .infinity)
                    .facioResponsiveContainer()

                // Permanent : il n'apparaît plus « seulement s'il reste un
                // problème ». Il était le seul repère de conformité de l'écran,
                // et il changeait de place — ou disparaissait — selon la largeur
                // de la fenêtre et l'état du document.
                if usesSideInspector {
                    Divider()
                    documentInspector
                }
            }
            // Sous le breakpoint, l'inspecteur devient un tiroir qui RECOUVRE
            // le contenu. Il était injecté en plein milieu du formulaire, entre
            // « Détails du document » et « DESTINATAIRE » : la position des
            // alertes dépendait donc de la taille de la fenêtre.
            .overlay(alignment: .trailing) {
                if !usesSideInspector && showInspectorDrawer {
                    documentInspector
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .toolbar {
                if !usesSideInspector {
                    ToolbarItem(id: FacioToolbarID.editorInspector, placement: .primaryAction) {
                        inspectorToggle
                    }
                }
            }
            .animation(FacioMotion.respecting(FacioMotion.state, reduceMotion: reduceMotion), value: usesSideInspector)
            .animation(FacioMotion.respecting(FacioMotion.state, reduceMotion: reduceMotion), value: showInspectorDrawer)
        }
        .navigationTitle(document.number.isEmpty ? L10n.newDocument(lang) : document.number)
        // L'enregistrement est différé de 500 ms ; si la vue disparaît entre
        // deux (verrouillage de l'app, changement de section), la tâche est
        // annulée et la dernière frappe ne serait jamais écrite sur disque.
        // Sans frappe en attente, on n'écrit rien : quitter une facture ne la
        // marque pas comme modifiée.
        .onDisappear {
            if saveTask != nil { saveDocument() }
        }
        .sheet(isPresented: $showClientPicker) {
            ClientPickerSheet(clients: clients) { client in
                client.appliquer(sur: document)
                saveDocument()
                showClientPicker = false
            }
        }
        .sheet(isPresented: $showPreview) {
            PDFPreviewSheet(document: document, company: company)
        }
        .sheet(isPresented: $showAddSignature, onDismiss: {
            if document.transactionSignatures.count != signatureCountBeforeSheet {
                saveDocument()
            }
        }) {
            AddSignatureSheet(document: document)
        }
        .alert(L10n.pdfGenerationError(lang), isPresented: $showPDFGenerationAlert) {
            Button(L10n.understood(lang), role: .cancel) {}
        } message: {
            Text(L10n.cannotGeneratePDF(lang))
        }
        .alert(L10n.pdfExportError(lang), isPresented: $showPDFExportAlert) {
            Button(L10n.understood(lang), role: .cancel) {}
        } message: {
            Text(L10n.cannotExportPDF(lang))
        }
        .alert(
            L10n.incompleteTitle(lang),
            isPresented: Binding(
                get: { incompleteTransition != nil },
                set: { if !$0 { incompleteTransition = nil } }
            ),
            presenting: incompleteTransition
        ) { transition in
            Button(L10n.continueAnyway(lang)) { apply(transition) }
            Button(L10n.cancel(lang), role: .cancel) {}
        } message: { _ in
            Text(readinessChecks.filter { !$0.isComplete }.map(\.detail).joined(separator: "\n"))
        }
        .alert(L10n.emailUnavailableTitle(lang), isPresented: $showEmailUnavailableAlert) {
            Button(L10n.understood(lang), role: .cancel) {}
        } message: {
            Text(L10n.emailUnavailableMessage(lang))
        }
        .alert(L10n.facturXTitle(lang), isPresented: $showFacturXAlert) {
            Button(L10n.understood(lang), role: .cancel) {}
        } message: {
            Text(facturXAlertMessage)
        }
        .alert(L10n.attachmentsCopyFailedTitle(lang), isPresented: $showAttachmentCopyAlert) {
            Button(L10n.understood(lang), role: .cancel) {}
        } message: {
            Text(L10n.attachmentsCopyFailedMessage(lang, count: attachmentCopyFailures))
        }
    }

    private func documentMainScroll() -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FacioLayout.sectionSpacing) {
                documentHeroBar
                documentDetailsSection

                clientSection
                DocumentLineItemsSection(document: document, company: company, lang: lang) {
                    saveDocument()
                }
                totauxSection
                DocumentPaymentInfoView(document: document, company: company, lang: lang) {
                    saveDocument()
                }

                DocumentAttachmentsSection(document: document, lang: lang)

                if document.status == .payee {
                    DocumentSignaturesSection(
                        document: document,
                        lang: lang,
                        onAdd: presentAddSignatureSheet,
                        onDelete: { signature in
                            document.transactionSignatures.removeAll { $0.id == signature.id }
                            saveDocument()
                        }
                    )
                }

                notesSection
            }
            .padding(FacioLayout.screenPadding)
        }
    }

    private var documentHeroBar: some View {
        SectionPanel {
            ViewThatFits(in: .horizontal) {
                heroHorizontal
                heroCompact
            }
        }
    }

    private var heroHorizontal: some View {
        HStack(alignment: .center, spacing: FacioLayout.space16) {
            heroIdentity

            Spacer()

            heroTotal
            heroActions
        }
    }

    private var heroCompact: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space12) {
            heroIdentity

            // Le bouton principal ne se comprime pas : faute de place à côté du
            // total, il passe dessous plutôt que de se réduire à son icône.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: FacioLayout.space16) {
                    heroTotal
                    Spacer()
                    heroActions
                }
                VStack(alignment: .leading, spacing: FacioLayout.space12) {
                    heroTotal
                    heroActions
                }
            }
        }
    }

    private var heroIdentity: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space8) {
            HStack(spacing: FacioLayout.space8) {
                Text(document.type.label(for: lang))
                    .font(FacioFont.subsectionTitle)
                    .foregroundStyle(Color.appPrimary(from: company))
                StatusBadge(status: document.status, isOverdue: document.isOverdue, paidViaInstallments: document.isPaidViaInstallments)
            }

            // Un seul numéro dans l'écran — il était éditable ici ET dans la
            // grille « En-tête », sans contrôle, alors que la numérotation
            // continue est une obligation légale.
            TextField(L10n.number(lang), text: Binding(
                get: { document.number },
                set: { document.number = $0; scheduleSave() }
            ))
            .font(FacioFont.titleHero)
            .textFieldStyle(.plain)
            .lineLimit(1)
            .facioField(error: duplicateNumberError)
            .facioFieldName(L10n.number(lang))

            Text(document.clientNom.isEmpty ? L10n.noClient(lang) : document.clientNom)
                .font(FacioFont.screenSubtitle)
                .foregroundStyle(document.clientNom.isEmpty ? Color.textTertiary : Color.textSecondary)
                .lineLimit(1)
        }
        .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
    }

    private var heroTotal: some View {
        VStack(alignment: .trailing, spacing: FacioLayout.space4) {
            Text(L10n.totalTTC(lang))
                .font(FacioFont.caption)
                .foregroundStyle(Color.textSecondary)
            MoneyText(amount: document.totalTTC, currency: document.currency, lang: dataStore.companyInfo.formatNombre)
                .font(FacioFont.heroTotal)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(minWidth: 150, alignment: .trailing)
    }

    /// L'action attendue dans l'état courant, plus les autres gestes dans un
    /// menu unique. Les cinq glyphes de poids égal de la barre d'outils n'en
    /// portaient aucun, et « Aperçu » comme « Exporter » y étaient en double
    /// avec le hero.
    private var heroActions: some View {
        HStack(spacing: FacioLayout.space8) {
            if let primary = DocumentStatusFlow.primary(for: document.status, type: document.type, isOverdue: document.isOverdue) {
                FacioButton(
                    primary.label(for: lang),
                    systemImage: primary.systemImage,
                    role: .primary
                ) {
                    request(primary)
                }
                // Le libellé ne se tronque jamais (« Envoy… ») : c'est la mise en
                // page compacte qui prend le relais.
                .fixedSize()
            }

            Menu {
                ForEach(DocumentStatusFlow.secondary(for: document.status, type: document.type, isOverdue: document.isOverdue)) { transition in
                    Button(role: transition.isDestructive ? .destructive : nil) {
                        request(transition)
                    } label: {
                        Label(transition.label(for: lang), systemImage: transition.systemImage)
                    }
                }

                Divider()

                Button { showPreview = true } label: {
                    Label(L10n.preview(lang), systemImage: "eye")
                }
                Button { exporterPDF() } label: {
                    Label(L10n.exportPDF(lang), systemImage: "square.and.arrow.up")
                }
                if document.type == .facture {
                    Button { exporterFacturX() } label: {
                        Label(L10n.exportFacturX(lang), systemImage: "checkmark.seal")
                    }
                }
                Button { imprimer() } label: {
                    Label(L10n.printDocument(lang), systemImage: "printer")
                }
                .keyboardShortcut("p", modifiers: .command)
                Button { envoyerParEmail() } label: {
                    // Le PDF d'un brouillon porte un filigrane : le libellé le dit.
                    Label(
                        document.status == .brouillon ? L10n.sendDraftByEmail(lang) : L10n.sendByEmail(lang),
                        systemImage: "paperplane"
                    )
                }
                Divider()
                Button { dupliquer() } label: {
                    Label(L10n.duplicate(lang), systemImage: "doc.on.doc")
                }
            } label: {
                Label(L10n.moreActions(lang), systemImage: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.moreActions(lang))
        }
    }

    /// Un autre document porte déjà ce numéro.
    private var duplicateNumberError: String? {
        let number = document.number.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !number.isEmpty else { return nil }
        let clash = dataStore.documents.contains {
            $0.id != document.id
                && $0.number.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == number
        }
        return clash ? L10n.duplicateNumberError(lang) : nil
    }

    // MARK: - Transitions

    /// Marquer envoyé un document incomplet reste possible, mais plus en silence.
    private func request(_ transition: DocumentTransition) {
        if transition.target == .envoyee, hasReadinessIssues {
            incompleteTransition = transition
        } else {
            apply(transition)
        }
    }

    /// Applique une transition : un geste nommé, un toast, et « Rétablir ».
    private func apply(_ transition: DocumentTransition) {
        // « Relancer » n'est pas un changement d'état : c'est l'action que
        // l'état appelle.
        guard transition != .remind else {
            envoyerParEmail()
            return
        }

        guard transition != .convertToInvoice else {
            convertirEnFacture()
            return
        }

        if transition == .recordDeposit {
            // On ouvre la saisie ; on ne fabrique pas un versement à zéro daté
            // du jour, que l'utilisateur lisait comme un paiement réel. Le
            // passage en « Partiel » n'a lieu que si on n'y est pas déjà.
            guard document.status != .partiel else { return }
            document.status = .partiel
            prepareAccountingConversionIfNeeded()
            saveDocument()
            toastCenter.show(
                L10n.statusChangedToast(lang, status: DocumentStatus.partiel.label(for: lang)),
                tone: .info
            )
            return
        }

        guard let target = transition.target else { return }
        let previous = document.paymentState

        document.status = target
        if target == .envoyee {
            _ = document.freezePaymentSnapshot(from: company)
        }
        prepareAccountingConversionIfNeeded()

        // Le statut change AVANT l'email : le PDF d'un brouillon porte un
        // filigrane. Sans messagerie, rien n'est parti : on revient en arrière.
        if transition == .send, !composerEmail() {
            document.restore(previous)
            saveDocument()
            return
        }
        saveDocument()

        toastCenter.show(
            transition == .send
                ? L10n.sentToast(lang)
                : L10n.statusChangedToast(lang, status: target.label(for: lang)),
            tone: target == .annulee ? .warning : .success,
            actionTitle: L10n.undo(lang)
        ) {
            document.restore(previous)
            saveDocument()
        }
    }

    private var documentDetailsSection: some View {
        SectionPanel(L10n.documentDetails(lang), systemImage: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: FacioLayout.space16) {
                enTeteSection
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: FacioLayout.space16) {
                        datesSection
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        deviseSection
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }

                    VStack(alignment: .leading, spacing: FacioLayout.space16) {
                        datesSection
                        deviseSection
                    }
                }
                accountingConversionSection
            }
        }
    }

    /// Ouvre le tiroir sous 1120 pt, avec le nombre de contrôles restants.
    private var inspectorToggle: some View {
        let remaining = readinessChecks.filter { !$0.isComplete }.count
        return Button {
            showInspectorDrawer.toggle()
        } label: {
            Label(
                remaining == 0 ? L10n.inspectorToggle(lang) : "\(L10n.inspectorToggle(lang)) (\(remaining))",
                systemImage: remaining == 0 ? "checkmark.seal" : "exclamationmark.triangle"
            )
            .labelStyle(.titleAndIcon)
        }
        .help(remaining == 0
            ? L10n.documentReadyToSend(lang)
            : L10n.readinessProgress(lang, remaining: remaining, total: readinessChecks.count))
    }

    private var documentInspector: some View {
        InspectorPanel {
            documentInspectorContent
        }
    }

    private var documentInspectorContent: some View {
        Group {
            documentReadinessSection
        }
    }

    /// Les six contrôles, satisfaits comme en échec.
    ///
    /// Le panneau n'affichait que les échecs, toujours avec la pastille vide —
    /// `ChecklistRow` sait pourtant afficher un état complété, il ne l'a jamais
    /// servi. Et la chaîne « Prêt à envoyer » existait dans le code sans être
    /// rendue nulle part.
    private var readinessChecks: [(title: String, detail: String, isComplete: Bool)] {
        [
            (L10n.clientReady(lang), L10n.missingClientHint(lang), clientIsReady),
            (L10n.linesReady(lang), L10n.missingLinesHint(lang), linesAreReady),
            (L10n.amountReady(lang), L10n.missingAmountHint(lang), amountIsReady),
            (L10n.paymentReady(lang), L10n.missingPaymentHint(lang), paymentIsReady),
            (L10n.conversionReady(lang), L10n.missingConversionHint(lang), conversionIsReady),
            // Le contrôle qui manquait : la validité d'une facture dépend des
            // mentions de l'ÉMETTEUR, que le panneau n'a jamais regardées — et
            // dont l'absence ne se découvrait qu'au refus de l'export Factur-X.
            (L10n.issuerReady(lang), L10n.missingIssuerHint(lang), issuerIsReady)
        ]
    }

    private var documentReadinessSection: some View {
        let checks = readinessChecks
        let remaining = checks.filter { !$0.isComplete }.count

        return SectionPanel(
            remaining == 0 ? L10n.documentReadyToSend(lang) : L10n.documentReadiness(lang),
            systemImage: remaining == 0 ? "checkmark.seal" : "exclamationmark.triangle"
        ) {
            VStack(alignment: .leading, spacing: FacioLayout.space12) {
                if remaining > 0 {
                    Text(L10n.readinessProgress(lang, remaining: remaining, total: checks.count))
                        .font(FacioFont.label)
                        .foregroundStyle(Color.textSecondary)
                }
                ForEach(checks, id: \.title) { check in
                    ChecklistRow(
                        title: check.title,
                        detail: check.isComplete ? nil : check.detail,
                        isComplete: check.isComplete
                    )
                }
            }
        }
    }

    private var issuerIsReady: Bool {
        let company = dataStore.companyInfo
        return [company.nom, company.adresse, company.siret]
            .allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var hasReadinessIssues: Bool {
        readinessChecks.contains { !$0.isComplete }
    }

    private var clientIsReady: Bool {
        !document.clientNom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var linesAreReady: Bool {
        document.lignes.contains {
            !$0.designation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.quantite > 0
        }
    }

    private var amountIsReady: Bool {
        document.totalTTC > 0
    }

    private var paymentIsReady: Bool {
        switch document.paymentMode {
        case .aucun:
            return true
        case .virement:
            return document.selectedPaymentBankAccount(from: company.bankAccounts) != nil
        case .crypto:
            return document.selectedPaymentWallet(from: company.wallets) != nil
        }
    }

    private var conversionIsReady: Bool {
        guard document.type == .facture else { return true }
        guard document.needsAccountingConversion(referenceCurrency: company.deviseComptable) else { return true }
        return document.accountingTotal(referenceCurrency: company.deviseComptable) != nil
    }

    // La barre d'outils portait cinq glyphes non libellés de poids égal —
    // « Dupliquer », « Aperçu », « Exporter PDF », « Facture électronique »,
    // « Envoyer par email » — dont deux faisaient doublon avec le hero, et dont
    // aucun ne portait le geste réellement attendu par l'état du document.
    // Tout est descendu dans le menu « ··· » du bandeau, libellé.

    // MARK: - En-tete

    private var enTeteSection: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space12) {
            subsectionHeader(L10n.headerSection(lang))
            // Grille adaptative : 4 colonnes en large, wrap auto 4→2→1 en se
            // réduisant. La grille égalise les largeurs, plus de frames figées.
            FormGrid(minimum: 140, maximum: 250) {
                LabeledField(L10n.type(lang)) {
                    Text(document.type.label(for: lang))
                        .font(.headline)
                        .foregroundStyle(Color.appPrimary(from: dataStore.companyInfo))
                }


                LabeledField(L10n.language(lang)) {
                    Picker(L10n.language(lang), selection: Binding(
                        get: { document.langue },
                        set: { newLang in
                            document.langue = newLang
                            saveDocument()
                        }
                    )) {
                        ForEach(AppLanguage.allCases) { l in
                            Text(l.label).tag(l)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Le statut a quitté le formulaire : il EST l'état du bandeau,
                // et chaque transition y est un bouton nommé.
            }
        }
    }

    /// En-tête d'une sous-section à l'intérieur d'un `SectionPanel` aplati.
    private func subsectionHeader(_ title: String) -> some View {
        Text(title)
            .font(FacioFont.subsectionTitle)
            .foregroundStyle(Color.textSecondary)
    }

    // MARK: - Dates

    private var datesSection: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space12) {
            subsectionHeader(L10n.datesSection(lang))
            HStack(spacing: FacioLayout.space24) {
                DatePicker(L10n.creationDate(lang), selection: Binding(
                    get: { document.dateCreation },
                    set: { document.dateCreation = $0; saveDocument() }
                ), displayedComponents: .date)
                DatePicker(L10n.dueDateLabel(lang), selection: Binding(
                    get: { document.dateEcheance },
                    set: { document.dateEcheance = $0; saveDocument() }
                ), displayedComponents: .date)
            }
            // Date d'encaissement (facture payée en une fois) : rattache le CA au
            // bon mois. Une facture soldée par versements montre son journal.
            if document.status == .payee && document.paiementsPartiels.isEmpty {
                DatePicker(L10n.paymentDate(lang), selection: Binding(
                    get: { document.datePaiement ?? document.dateCreation },
                    set: { document.datePaiement = $0; saveDocument() }
                ), displayedComponents: .date)
                .tint(.intentSuccess)
            }
        }
    }

    // MARK: - Paiements partiels

    private var partialPaymentsEditor: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space8) {
            if document.paiementsPartiels.isEmpty {
                Text(L10n.noPartialPayments(lang))
                    .font(FacioFont.caption)
                    .foregroundStyle(Color.textSecondary)
            } else {
                ForEach(document.paiementsPartiels) { payment in
                    HStack(spacing: FacioLayout.space12) {
                        DatePicker(L10n.paymentDate(lang), selection: paymentDateBinding(payment), displayedComponents: .date)
                            .labelsHidden()
                            .tint(.intentInfo)
                        HStack(spacing: FacioLayout.space8) {
                            DecimalField(
                                placeholder: "0",
                                value: paymentAmountBinding(payment),
                                maximumFractionDigits: document.currency.maximumFractionDigits,
                                format: dataStore.companyInfo.formatNombre
                            )
                            .density(.regular)
                            .facioFieldName(L10n.amount(lang))
                            .frame(maxWidth: 140)
                            Text(document.currency.label)
                                .foregroundStyle(Color.textSecondary)
                        }
                        Button(role: .destructive) {
                            document.paiementsPartiels.removeAll { $0.id == payment.id }
                            saveAfterLedgerChange()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Color.textSecondary)
                        .help(L10n.delete(lang))
                    }
                }
            }

            HStack(spacing: FacioLayout.space16) {
                Button {
                    document.paiementsPartiels.append(PartialPayment())
                    saveDocument()
                } label: {
                    Label(L10n.addPartialPayment(lang), systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .tint(.intentInfo)

                // Raccourci : une fois un premier versement saisi, régler d'un clic
                // tout le solde restant (100 %) comme dernier versement.
                if document.montantEncaisse > 0 && document.resteAPayer > 0 {
                    Button(action: payRemainingBalance) {
                        Label(
                            L10n.payRemainingBalance(
                                lang,
                                amount: document.currency.formatAccounting(document.resteAPayer, lang: dataStore.companyInfo.formatNombre)
                            ),
                            systemImage: "checkmark.circle"
                        )
                    }
                    .buttonStyle(.borderless)
                    .tint(.intentSuccess)
                }
            }

            Divider().padding(.vertical, FacioLayout.space4)

            HStack(spacing: FacioLayout.space24) {
                LabeledField(L10n.amountPaid(lang)) {
                    MoneyText(amount: document.montantEncaisse, currency: document.currency, lang: dataStore.companyInfo.formatNombre)
                }
                LabeledField(L10n.remainingToPay(lang)) {
                    MoneyText(amount: document.resteAPayer, currency: document.currency, lang: dataStore.companyInfo.formatNombre)
                        .foregroundStyle(document.resteAPayer == 0 ? Color.intentSuccess : Color.intentInfo)
                }
            }
        }
    }

    /// Règle tout le solde restant en un versement daté du jour : remplit une
    /// ligne vide si elle existe, sinon en ajoute une.
    private func payRemainingBalance() {
        let reste = document.resteAPayer
        guard reste > 0 else { return }
        if let emptyIndex = document.paiementsPartiels.lastIndex(where: { $0.montant == 0 }) {
            document.paiementsPartiels[emptyIndex].montant = reste
            document.paiementsPartiels[emptyIndex].date = Date()
        } else {
            document.paiementsPartiels.append(PartialPayment(montant: reste, date: Date()))
        }
        saveAfterLedgerChange()
    }

    /// Aligne le statut sur l'encaissement du journal. N'est appelée que depuis
    /// l'édition d'un journal existant (montant, suppression, « Payer le reste »).
    /// Une facture partielle intégralement réglée passe en « Payée » (journal daté
    /// conservé = mémoire du paiement en plusieurs fois) ; à l'inverse, une facture
    /// soldée par versements repassée sous 100 % — ou dont on a supprimé tous les
    /// versements — redevient « Partiel » (sinon elle resterait « Payée » avec un
    /// journal vide et un encaissé qui rebascule au TTC complet).
    private func reconcilePartialStatus() {
        if document.status == .partiel, document.montantEncaisse > 0, document.resteAPayer == 0 {
            document.status = .payee
        } else if document.status == .payee, document.resteAPayer > 0 || document.paiementsPartiels.isEmpty {
            document.status = .partiel
        }
    }

    private func saveAfterLedgerChange() {
        reconcilePartialStatus()
        saveDocument()
    }

    private func paymentDateBinding(_ payment: PartialPayment) -> Binding<Date> {
        Binding(
            get: { document.paiementsPartiels.first(where: { $0.id == payment.id })?.date ?? payment.date },
            set: { newValue in
                guard let index = document.paiementsPartiels.firstIndex(where: { $0.id == payment.id }) else { return }
                document.paiementsPartiels[index].date = newValue
                saveDocument()
            }
        )
    }

    private func paymentAmountBinding(_ payment: PartialPayment) -> Binding<Decimal> {
        Binding(
            get: { document.paiementsPartiels.first(where: { $0.id == payment.id })?.montant ?? payment.montant },
            set: { newValue in
                guard let index = document.paiementsPartiels.firstIndex(where: { $0.id == payment.id }) else { return }
                document.paiementsPartiels[index].montant = newValue
                saveAfterLedgerChange()
            }
        )
    }

    // MARK: - Devise & Mode de paiement

    private var deviseSection: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space12) {
            subsectionHeader(L10n.currencyPayment(lang))
            // Côte à côte, les deux menus demandent 508 pt : à la taille minimale
            // de la fenêtre, ils poussaient tout l'éditeur hors de l'écran.
            AdaptiveStack(hSpacing: FacioLayout.space24) {
                CurrencyPicker(selection: Binding(
                    get: { document.currency },
                    set: {
                        document.currency = $0
                        prepareAccountingConversionIfNeeded()
                        saveDocument()
                    }
                ))

                Picker(L10n.payment(lang), selection: Binding(
                    get: { document.paymentMode },
                    set: { document.paymentMode = $0; saveDocument() }
                )) {
                    ForEach(availablePaymentModes) { mode in
                        Text(mode.label(for: lang)).tag(mode)
                    }
                }
                // 150 pt devaient loger le libellé « Paiement » ET le menu :
                // il restait ~60 pt au menu, d'où « Virem… » alors que la carte
                // est loin d'être pleine.
                .frame(minWidth: 260, alignment: .leading)

                Spacer(minLength: 0)
            }

            if document.paymentMode == .crypto {
                HStack(spacing: FacioLayout.space16) {
                    let compatibles = Blockchain.compatibleBlockchains(for: document.currency)
                    Picker(L10n.blockchain(lang), selection: Binding(
                        get: { document.blockchain },
                        set: { document.blockchain = $0; saveDocument() }
                    )) {
                        Text(L10n.blockchainNone(lang)).tag(Blockchain?.none)
                        ForEach(compatibles) { chain in
                            Text(chain.label).tag(Blockchain?.some(chain))
                        }
                    }
                    .frame(maxWidth: 200)
                }
            }
        }
    }

    @ViewBuilder
    private var accountingConversionSection: some View {
        let referenceCurrency = company.deviseComptable
        if document.type == .facture && document.needsAccountingConversion(referenceCurrency: referenceCurrency) {
            VStack(alignment: .leading, spacing: FacioLayout.space12) {
                subsectionHeader(L10n.accountingConversion(lang))
                // AdaptiveStack (pas ViewThatFits) : le DecimalField est
                // compressible à l'infini. Empile verticalement en compact.
                AdaptiveStack(hSpacing: FacioLayout.space24) {
                    LabeledField(L10n.accountingCurrency(lang)) {
                        Text(referenceCurrency.label)
                            .font(.headline)
                    }

                    LabeledField(L10n.exchangeRate(lang)) {
                        HStack(spacing: FacioLayout.space8) {
                            Text(L10n.exchangeRatePrefix(lang, source: document.currency.label))
                                .foregroundStyle(Color.textSecondary)
                            DecimalField(
                                placeholder: L10n.exchangeRateHint(
                                    lang,
                                    source: document.currency.label,
                                    target: referenceCurrency.label
                                ),
                                value: Binding(
                                    get: {
                                        document.accountingCurrency == referenceCurrency
                                            ? document.accountingExchangeRate ?? 0
                                            : 0
                                    },
                                    set: { newValue in
                                        document.setAccountingExchangeRate(
                                            newValue > 0 ? newValue : nil,
                                            referenceCurrency: referenceCurrency
                                        )
                                        saveDocument()
                                    }
                                ),
                                maximumFractionDigits: 8,
                                format: dataStore.companyInfo.formatNombre
                            )
                            .density(.regular)
                            .frame(maxWidth: 140)
                            Text(referenceCurrency.label)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }

                    if let total = document.accountingTotal(referenceCurrency: referenceCurrency) {
                        LabeledField(L10n.accountingTotal(lang)) {
                            MoneyText(amount: total, currency: referenceCurrency, lang: dataStore.companyInfo.formatNombre)
                                .font(.headline.monospacedDigit())
                        }
                    }
                }

                if document.accountingTotal(referenceCurrency: referenceCurrency) == nil {
                    Text(L10n.exchangeRateRequiredForDashboard(lang))
                        .font(FacioFont.caption)
                        .foregroundStyle(Color.intentWarning)
                }
            }
        }
    }

    // MARK: - Client (Destinataire)

    private var clientSection: some View {
        SectionPanel(L10n.recipientSection(lang), systemImage: "person.text.rectangle") {
            VStack(alignment: .leading, spacing: FacioLayout.space12) {
                HStack {
                    Text(L10n.clientInfo(lang))
                        .font(FacioFont.fieldLabel)
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Button {
                        showClientPicker = true
                    } label: {
                        Label(L10n.clientBook(lang), systemImage: "person.crop.rectangle.stack")
                    }
                }

                clientFields
            }
        }
    }

    private var clientFields: some View {
        VStack(alignment: .leading, spacing: FacioLayout.space12) {
            // Nom et adresse restent pleine largeur, hors grille.
            LabeledField(L10n.name(lang)) {
                TextField(L10n.clientName(lang), text: Binding(
                    get: { document.clientNom },
                    set: { document.clientNom = $0; scheduleSave() }
                ))
                .facioField()
            }

            LabeledField(L10n.address(lang)) {
                TextField(L10n.address(lang), text: Binding(
                    get: { document.clientAdresse },
                    set: { document.clientAdresse = $0; scheduleSave() }
                ))
                .facioField()
            }

            // Les 5 petits champs wrappent en grille : 5→3→2→1 colonnes
            // selon la largeur disponible.
            FormGrid(minimum: 150, maximum: 280) {
                LabeledField(L10n.postalCode(lang)) {
                    TextField(L10n.postalCode(lang), text: Binding(
                        get: { document.clientCodePostal },
                        set: { document.clientCodePostal = $0; scheduleSave() }
                    ))
                    .facioField()
                }

                LabeledField(L10n.city(lang)) {
                    TextField(L10n.city(lang), text: Binding(
                        get: { document.clientVille },
                        set: { document.clientVille = $0; scheduleSave() }
                    ))
                    .facioField()
                }

                LabeledField(L10n.siret(lang)) {
                    TextField(L10n.siret(lang), text: Binding(
                        get: { document.clientSiret },
                        set: { document.clientSiret = $0; scheduleSave() }
                    ))
                    .facioField()
                }

                LabeledField(L10n.vatNumber(lang)) {
                    TextField(L10n.vatNumber(lang), text: Binding(
                        get: { document.clientTva },
                        set: { document.clientTva = $0; scheduleSave() }
                    ))
                    .facioField()
                }

                LabeledField(L10n.apeCode(lang)) {
                    TextField(L10n.apeCode(lang), text: Binding(
                        get: { document.clientApe },
                        set: { document.clientApe = $0; scheduleSave() }
                    ))
                    .facioField()
                }
            }
        }
    }

    // MARK: - Totaux

    /// Les totaux, et le journal des acomptes juste dessous.
    ///
    /// « Montant payé » et « Reste à payer » étaient nichés dans la sous-section
    /// « Dates » du panneau « Détails du document » — donc AU-DESSUS des lignes,
    /// et très loin du panneau de totaux dont ils sont l'arithmétique. L'encaissé
    /// et le reste dû n'étaient jamais visibles à côté du Total TTC.
    private var totauxSection: some View {
        VStack(alignment: .trailing, spacing: FacioLayout.space12) {
            TotalsView(document: document)

            if document.status == .partiel || (document.status == .payee && !document.paiementsPartiels.isEmpty) {
                SectionPanel(L10n.partialPayments(lang), systemImage: "circle.lefthalf.filled") {
                    partialPaymentsEditor
                }
                .frame(maxWidth: FacioLayout.totalsMaxWidth)
            }
        }
    }

    // MARK: - Notes

    private var notesSection: some View {
        SectionPanel(L10n.notes(lang), systemImage: "note.text") {
            TextEditor(text: Binding(
                get: { document.notes },
                set: { document.notes = $0; scheduleSave() }
            ))
            .accessibilityLabel(L10n.notes(lang))
            .frame(minHeight: 60, maxHeight: 120)
            .font(FacioFont.body)
            .padding(FacioLayout.space4)
        }
    }

    // MARK: - Actions

    private func dupliquer() {
        let copie = document.dupliquer()
        copie.number = DocumentNumberService.nextNumber(
            type: copie.type,
            existingDocuments: allDocuments,
            language: lang
        )
        dataStore.addDocument(copie)
        reportCopyFailures(dataStore.duplicateAttachments(from: document, to: copie))
    }

    private func convertirEnFacture() {
        let facture = document.convertirEnFacture()
        facture.number = DocumentNumberService.nextNumber(
            type: .facture,
            existingDocuments: allDocuments,
            language: lang
        )
        dataStore.addDocument(facture)
        reportCopyFailures(dataStore.duplicateAttachments(from: document, to: facture))
        onOpenDocument(facture)
        toastCenter.show(L10n.invoiceCreatedToast(lang, number: facture.number))
    }

    private func reportCopyFailures(_ result: (copied: Int, failed: Int)) {
        guard result.failed > 0 else { return }
        attachmentCopyFailures = result.failed
        showAttachmentCopyAlert = true
    }

    /// Imprime le document tel qu'il sera exporté — même générateur, donc
    /// aucun risque que la version imprimée diverge de la version envoyée.
    private func imprimer() {
        if document.trustedPaymentSnapshot == nil {
            if document.freezePaymentSnapshot(from: company) {
                saveDocument()
            }
        }

        let pdfData = PDFGenerator(document: document, company: company).generate()
        guard !pdfData.isEmpty else {
            showPDFGenerationAlert = true
            return
        }

        if ExportService.printPDF(data: pdfData, jobName: document.number) == .failed {
            showPDFGenerationAlert = true
        }
    }

    private func exporterPDF() {
        if document.trustedPaymentSnapshot == nil {
            if document.freezePaymentSnapshot(from: company) {
                saveDocument()
            }
        }

        let pdfData = PDFGenerator(document: document, company: company).generate()
        guard !pdfData.isEmpty else {
            showPDFGenerationAlert = true
            return
        }

        Task {
            let result = await ExportService.exportPDF(
                data: pdfData,
                defaultFilename: DocumentExportNaming.pdfFilename(number: document.number, clientName: document.clientNom),
                language: lang
            )
            switch result {
            case .success:
                toastCenter.show(L10n.toastPDFExported(lang), icon: "square.and.arrow.up")
            case .failed:
                showPDFExportAlert = true
            case .cancelled:
                break
            }
        }
    }

    private func exporterFacturX() {
        if document.trustedPaymentSnapshot == nil {
            if document.freezePaymentSnapshot(from: company) {
                saveDocument()
            }
        }

        switch FacturXService.generate(document: document, company: company) {
        case .notApplicable(.notAnInvoice):
            facturXAlertMessage = L10n.facturXOnlyInvoices(lang)
            showFacturXAlert = true
        case let .notApplicable(.unsupportedCurrency(currency)):
            facturXAlertMessage = L10n.facturXOnlyEUR(lang, currency: currency)
            showFacturXAlert = true
        case .notApplicable(.incomplete(.noLines)):
            facturXAlertMessage = L10n.facturXIncompleteNoLines(lang)
            showFacturXAlert = true
        case .notApplicable(.incomplete(.missingNumber)):
            facturXAlertMessage = L10n.facturXIncompleteNumber(lang)
            showFacturXAlert = true
        case .notApplicable(.incomplete(.missingClient)):
            facturXAlertMessage = L10n.facturXIncompleteClient(lang)
            showFacturXAlert = true
        case .notApplicable(.incomplete(.missingSellerVAT)):
            facturXAlertMessage = L10n.facturXMissingSellerVAT(lang)
            showFacturXAlert = true
        case .notApplicable(.incomplete(.missingSellerTaxRegistration)):
            facturXAlertMessage = L10n.facturXMissingSellerTaxRegistration(lang)
            showFacturXAlert = true
        case .notApplicable(.unsupportedExemptLine):
            facturXAlertMessage = L10n.facturXUnsupportedExemptLine(lang)
            showFacturXAlert = true
        case .notApplicable(.applicable):
            break // inatteignable
        case .failed:
            facturXAlertMessage = L10n.facturXGenerationFailed(lang)
            showFacturXAlert = true
        case let .success(data):
            Task {
                let result = await ExportService.exportPDF(
                    data: data,
                    defaultFilename: DocumentExportNaming.facturXFilename(number: document.number, clientName: document.clientNom),
                    language: lang
                )
                switch result {
                case .success:
                    toastCenter.show(L10n.toastFacturXExported(lang), icon: "checkmark.seal")
                case .failed:
                    showPDFExportAlert = true
                case .cancelled:
                    break
                }
            }
        }
    }

    private func envoyerParEmail() {
        if composerEmail() {
            toastCenter.show(L10n.toastEmailComposed(lang), icon: "paperplane")
        }
    }

    /// Ouvre l'email prérempli. `false` si rien n'a pu être préparé — l'alerte
    /// correspondante est alors déjà affichée.
    private func composerEmail() -> Bool {
        if document.trustedPaymentSnapshot == nil {
            if document.freezePaymentSnapshot(from: company) {
                saveDocument()
            }
        }

        let pdfData = PDFGenerator(document: document, company: company).generate()
        guard !pdfData.isEmpty else {
            showPDFGenerationAlert = true
            return false
        }

        let attachments = dataStore.emailAttachments(for: document)
        let result = EmailService.composeInvoiceEmail(
            document: document,
            company: company,
            pdfData: pdfData,
            attachments: attachments
        )
        switch result {
        case .composed:
            return true
        case .unavailable:
            showEmailUnavailableAlert = true
            return false
        }
    }
}
