import SwiftUI

/// Ce que la barre de menus peut demander à la fenêtre active. Absent quand
/// l'app est verrouillée ou sans fenêtre : les commandes se grisent.
struct ShellActions {
    let newDocument: (DocumentType) -> Void
    let newClient: () -> Void
    let show: (SidebarSection) -> Void
    let openCommandPalette: () -> Void
}

private struct ShellActionsKey: FocusedValueKey {
    typealias Value = ShellActions
}

extension FocusedValues {
    var shellActions: ShellActions? {
        get { self[ShellActionsKey.self] }
        set { self[ShellActionsKey.self] = newValue }
    }
}

struct ContentView: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(PrivacyMode.self) private var privacy
    @Environment(AppLock.self) private var appLock

    @State private var selectedSection: SidebarSection? = .dashboard
    @State private var selectedDocumentId: UUID?
    @State private var selectedTimesheetId: UUID?
    @State private var selectedClientId: UUID?
    @State private var selectedSettingsTab = 0
    @State private var showCommandPalette = false

    /// Segment en tête de la liste « Ventes ». Factures et devis partagent le
    /// même éditeur et le même modèle : deux entrées de barre latérale pour un
    /// seul `DocumentType` étaient un coût de navigation pur.
    @State private var salesType: DocumentType = .facture
    /// Entrée « Toute l'activité » en tête de la liste des périodes : c'est
    /// l'agrégation qui vivait dans une seconde section de la barre latérale.
    @State private var timeShowsAllActivity = false
    @State private var showNewPeriod = false

    private var lang: AppLanguage { dataStore.companyInfo.langueParDefaut }

    private var selectedDocument: Document? {
        guard let id = selectedDocumentId else { return nil }
        return dataStore.documents.first { $0.id == id }
    }

    private var selectedTimesheet: TimesheetPeriod? {
        guard let id = selectedTimesheetId else { return nil }
        return dataStore.timesheets.first { $0.id == id }
    }

    private var hasList: Bool { selectedSection?.hasList == true }

    var body: some View {
        // UN SEUL NavigationSplitView, quelle que soit la section.
        //
        // Le châssis instanciait deux structures différentes selon la section :
        // passer de Ventes (3 colonnes) au Tableau de bord (2 colonnes)
        // détruisait et recréait toute la fenêtre, donc les largeurs de colonnes
        // redimensionnées et l'état de repli de la barre latérale étaient perdus,
        // sans animation. C'était le défaut structurel le plus visible du produit.
        //
        // La colonne liste ne disparaît pas de la STRUCTURE : elle se replie à
        // zéro. C'est ce qui suffit à ne plus reconstruire le châssis — garder
        // une bande visible n'apportait rien, et lui réserver 44 pt privait la
        // colonne de détail d'une largeur dont « Clients » a besoin.
        NavigationSplitView {
            SidebarView(
                selection: $selectedSection,
                onOpenRunningEntry: { openRunningEntry() },
                onOpenCompanySettings: { openCompanySettings() }
            )
        } content: {
            contentColumn
                .navigationSplitViewColumnWidth(
                    min: hasList ? FacioLayout.contentColumnMin : 0,
                    ideal: hasList ? FacioLayout.contentColumnIdeal : 0,
                    max: hasList ? FacioLayout.contentColumnMax : 0
                )
        } detail: {
            detailForSection
                .frame(minWidth: FacioLayout.detailMin)
                .facioResponsiveContainer()
        }
        .navigationSplitViewStyle(.balanced)
        // Rien derrière la palette ouverte : elle porte ses propres actions.
        .focusedSceneValue(\.shellActions, showCommandPalette ? nil : ShellActions(
            newDocument: { newDocument($0) },
            newClient: { newClient() },
            show: { selectedSection = $0 },
            openCommandPalette: { showCommandPalette = true }
        ))
        .facioToastHost()
        // Les erreurs de persistance (risque de perte de données, chemin de
        // backup à noter) sont persistantes : bannière pilotée par l'état —
        // visible dès le lancement et tant que l'erreur n'est pas résolue —
        // et non un toast éphémère (hiérarchie documentée dans FacioToast).
        .overlay(alignment: .top) {
            if !dataStore.persistenceErrors.isEmpty {
                VStack(alignment: .leading, spacing: FacioLayout.space4) {
                    ForEach(dataStore.persistenceErrors.sorted(by: { $0.key < $1.key }), id: \.key) { _, message in
                        InlineWarning(text: message, tone: .danger)
                    }
                }
                .frame(maxWidth: 560)
                .padding(.top, FacioLayout.space8)
            }
        }
        .sheet(isPresented: $showCommandPalette) {
            CommandPaletteView(
                selectedSection: $selectedSection,
                selectedDocumentId: $selectedDocumentId,
                selectedTimesheetId: $selectedTimesheetId,
                selectedClientId: $selectedClientId,
                selectedSettingsTab: $selectedSettingsTab
            )
            .frame(
                minWidth: FacioLayout.sheetMinWidth, idealWidth: FacioLayout.sheetIdealWidth, maxWidth: 760,
                minHeight: FacioLayout.sheetMinHeight, idealHeight: FacioLayout.sheetIdealHeight, maxHeight: 720
            )
        }
        // Un élément NOMMÉ par action, plutôt qu'un groupe anonyme.
        //
        // Sans identifiant explicite, SwiftUI en génère un, et le pont NSToolbar
        // les réattribue d'une vue à l'autre : au changement de section, les
        // éléments de la vue quittée sont encore enregistrés quand ceux de la
        // nouvelle s'insèrent, et `-[NSToolbar _insertNewItemWithItemIdentifier:
        // atIndex:]` lève une exception qui tue l'app. C'est la cause réelle du
        // plantage « Ventes → Clients », confirmée par trois rapports système.
        //
        // Pas de garde sur le verrouillage ici : `FacioApp` ne monte plus du tout
        // cette vue quand l'app est verrouillée, donc ni ces actions ni leurs
        // raccourcis n'existent à ce moment-là.
        .toolbar {
            ToolbarItem(id: FacioToolbarID.shellNew, placement: .primaryAction) {
                newMenu
            }
            ToolbarItem(id: FacioToolbarID.shellPalette, placement: .primaryAction) {
                commandPaletteButton
            }
            ToolbarItem(id: FacioToolbarID.shellPrivacy, placement: .primaryAction) {
                privacyButton
            }
            ToolbarItem(id: FacioToolbarID.shellLock, placement: .primaryAction) {
                lockButton
            }
        }
        .onChange(of: selectedSection) { _, newSection in
            switch newSection {
            case .ventes:
                selectedTimesheetId = nil
                selectedClientId = nil
            case .temps:
                selectedDocumentId = nil
                selectedClientId = nil
            case .clients:
                selectedDocumentId = nil
                selectedTimesheetId = nil
            case .dashboard, .parametres, .none:
                selectedDocumentId = nil
                selectedTimesheetId = nil
                selectedClientId = nil
            }
        }
        .onChange(of: salesType) { _, newType in
            // Le segment change de type : on ne garde pas un document de l'autre.
            if selectedDocument?.type != newType { selectedDocumentId = nil }
        }
    }

    // MARK: - Barre d'outils

    private var newMenu: some View {
        Menu {
            Button {
                newDocument(.facture)
            } label: {
                Label(L10n.quickCreateInvoice(lang), systemImage: "doc.text")
            }
            Button {
                newDocument(.devis)
            } label: {
                Label(L10n.quickCreateQuote(lang), systemImage: "doc.text.magnifyingglass")
            }
            Divider()
            Button {
                newClient()
            } label: {
                Label(L10n.quickCreateClient(lang), systemImage: "person.crop.circle.badge.plus")
            }
            Button {
                newPeriod()
            } label: {
                Label(L10n.newPeriod(lang), systemImage: "clock.badge")
            }
        } label: {
            Label(newItemTitle, systemImage: "plus")
        } primaryAction: {
            newItem()
        }
        .help(newItemTitle)
    }

    /// Le clic direct sur « + » crée ce que liste la section affichée ; la
    /// flèche ouvre le menu complet. Un seul « + », partout à la même place.
    private var newItemTitle: String {
        switch selectedSection {
        case .ventes: salesType == .devis ? L10n.quickCreateQuote(lang) : L10n.quickCreateInvoice(lang)
        case .clients: L10n.quickCreateClient(lang)
        case .temps: L10n.newPeriod(lang)
        case .dashboard, .parametres, .none: L10n.quickCreateInvoice(lang)
        }
    }

    private func newItem() {
        switch selectedSection {
        case .ventes: newDocument(salesType)
        case .clients: newClient()
        case .temps: newPeriod()
        case .dashboard, .parametres, .none: newDocument(.facture)
        }
    }

    private var commandPaletteButton: some View {
        Button {
            showCommandPalette = true
        } label: {
            Label(L10n.commandPaletteTitle(lang), systemImage: "magnifyingglass")
        }
        // ⌘K est porté par le menu Présentation (ShellCommands).
        .help(L10n.commandPaletteTitle(lang))
    }

    /// Le libellé suit l'état : il proposait « Masquer les montants » alors
    /// qu'ils étaient déjà masqués, donc l'infobulle et VoiceOver annonçaient
    /// l'inverse de ce qui allait se produire.
    private var privacyButton: some View {
        Button {
            privacy.toggle()
        } label: {
            Label(
                privacy.hideAmounts ? L10n.privacyShow(lang) : L10n.privacyHide(lang),
                systemImage: privacy.hideAmounts ? "eye.slash" : "eye"
            )
        }
        // ⇧⌘H est porté par le menu Présentation (ShellCommands).
        .help(privacy.hideAmounts ? L10n.privacyShow(lang) : L10n.privacyHide(lang))
    }

    /// Verrouillage manuel. L'élément existe TOUJOURS et se désactive au lieu de
    /// disparaître : moins il y a d'insertions et de retraits dans la barre,
    /// moins le pont NSToolbar a d'occasions de trébucher. (La cause prouvée est
    /// la collision d'identifiants ; garder l'élément en place est une ceinture
    /// en plus des bretelles.)
    private var lockButton: some View {
        Button {
            appLock.lockNow()
        } label: {
            Label(L10n.lockNow(lang), systemImage: "lock")
        }
        // Le raccourci ⌃⌘L est porté par la commande du menu de l'app
        // (FacioApp) — le dupliquer ici le rendrait ambigu.
        .help(L10n.lockNow(lang))
        .disabled(!appLock.isEnabled)
    }

    // MARK: - Colonne liste

    @ViewBuilder
    private var contentColumn: some View {
        switch selectedSection {
        case .ventes:
            salesList
        case .temps:
            timeList
        case .clients:
            ClientListView(selectedClientId: $selectedClientId)
        case .dashboard, .parametres, .none:
            // Rien à lister : la colonne existe toujours — c'est elle qui évite
            // la reconstruction du châssis — mais elle ne prend aucune place.
            Color.clear.frame(width: 0)
        }
    }

    private var salesList: some View {
        VStack(spacing: 0) {
            Picker(L10n.sidebarSales(lang), selection: $salesType) {
                Text(L10n.sidebarInvoices(lang)).tag(DocumentType.facture)
                Text(L10n.sidebarQuotes(lang)).tag(DocumentType.devis)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, FacioLayout.space12)
            .padding(.vertical, FacioLayout.space8)

            Divider()

            DocumentListView(
                documentType: salesType,
                selectedDocumentId: $selectedDocumentId
            ) { document in
                openDocument(document)
            }
        }
    }

    private var timeList: some View {
        VStack(spacing: 0) {
            Button {
                timeShowsAllActivity = true
                selectedTimesheetId = nil
            } label: {
                HStack(spacing: FacioLayout.space8) {
                    Image(systemName: "chart.bar")
                    Text(L10n.allActivity(lang))
                    Spacer()
                }
                .font(FacioFont.rowTitle)
                .foregroundStyle(timeShowsAllActivity ? Color.accentText : Color.textPrimary)
                .padding(.horizontal, FacioLayout.space12)
                .padding(.vertical, FacioLayout.space8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(timeShowsAllActivity ? Color.surfaceSelected : Color.clear)

            Divider()

            TimesheetListView(selectedTimesheetId: $selectedTimesheetId, showNewPeriod: $showNewPeriod) { invoice in
                openInvoice(invoice)
            }
        }
        .onChange(of: selectedTimesheetId) { _, newValue in
            if newValue != nil { timeShowsAllActivity = false }
        }
    }

    // MARK: - Colonne détail

    @ViewBuilder
    private var detailForSection: some View {
        switch selectedSection {
        case .ventes:
            if let doc = selectedDocument {
                DocumentEditorView(document: doc, onOpenDocument: { openDocument($0) })
            } else {
                FacioEmptyState(
                    title: L10n.noDocumentSelected(lang),
                    systemImage: "doc.text",
                    message: L10n.selectDocumentHint(lang)
                ) {
                    FacioButton(
                        salesType == .devis ? L10n.quickCreateQuote(lang) : L10n.quickCreateInvoice(lang),
                        systemImage: "plus"
                    ) {
                        newDocument(salesType)
                    }
                }
            }
        case .temps:
            if timeShowsAllActivity {
                TimeHubView { invoice in
                    openInvoice(invoice)
                }
            } else if let ts = selectedTimesheet {
                TimesheetEditorView(timesheet: ts) { invoice in
                    openInvoice(invoice)
                }
            } else {
                FacioEmptyState(
                    title: L10n.noPeriodSelected(lang),
                    systemImage: "clock",
                    message: L10n.selectPeriodHint(lang)
                )
            }
        case .clients:
            ClientDetailPane(selectedClientId: $selectedClientId) { document in
                openDocument(document)
            }
        case .dashboard:
            DashboardView { document in
                openDocument(document)
            } onSelectTimesheet: { timesheet in
                selectedSection = .temps
                timeShowsAllActivity = false
                selectedTimesheetId = timesheet.id
            } onOpenSettings: { tab in
                selectedSection = .parametres
                selectedSettingsTab = tab
            } onNewClient: {
                newClient()
            }
        case .parametres:
            SettingsInlineView(selectedTab: $selectedSettingsTab)
        case .none:
            FacioEmptyState(
                title: L10n.selectSection(lang),
                systemImage: "square.grid.2x2"
            )
        }
    }

    // MARK: - Navigation

    private func openDocument(_ document: Document) {
        selectedSection = .ventes
        salesType = document.type
        selectedDocumentId = document.id
        selectedTimesheetId = nil
        selectedClientId = nil
    }

    private func openInvoice(_ invoice: Document) {
        openDocument(invoice)
    }

    /// Le minuteur est pilotable de partout : le clic ramène à la période qu'il
    /// alimente, quelle que soit la section où on se trouvait.
    /// Réglages ▸ Entreprise, l'onglet qui édite ce qu'affiche le bloc d'identité.
    private func openCompanySettings() {
        selectedSection = .parametres
        selectedSettingsTab = 0
    }

    private func openRunningEntry() {
        selectedSection = .temps
        timeShowsAllActivity = false
        selectedTimesheetId = dataStore.runningTimeEntryContext?.timesheet.id
    }

    private func newDocument(_ type: DocumentType) {
        let document = dataStore.createDocument(type: type)
        openDocument(document)
    }

    private func newPeriod() {
        selectedSection = .temps
        showNewPeriod = true
    }

    private func newClient() {
        let client = dataStore.createClient(name: L10n.newClient(lang))
        selectedSection = .clients
        selectedClientId = client.id
        selectedDocumentId = nil
        selectedTimesheetId = nil
    }
}

