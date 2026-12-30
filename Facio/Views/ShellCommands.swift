import SwiftUI

/// Les actions courantes dans la barre de menus, avec leurs raccourcis.
struct ShellCommands: Commands {
    let lang: AppLanguage
    let privacy: PrivacyMode

    @FocusedValue(\.shellActions) private var actions

    private static let sections: [(section: SidebarSection, key: KeyEquivalent)] = [
        (.dashboard, "1"), (.ventes, "2"), (.clients, "3"), (.temps, "4"),
    ]

    var body: some Commands {
        // Remplace « New Window » : ⌘N crée une facture, pas une seconde fenêtre.
        CommandGroup(replacing: .newItem) {
            Button(L10n.quickCreateInvoice(lang)) { actions?.newDocument(.facture) }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(actions == nil)
            Button(L10n.quickCreateQuote(lang)) { actions?.newDocument(.devis) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Button(L10n.quickCreateClient(lang)) { actions?.newClient() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(actions == nil)
        }

        CommandGroup(before: .sidebar) {
            ForEach(Self.sections, id: \.section) { item in
                Button(item.section.label(for: lang)) { actions?.show(item.section) }
                    .keyboardShortcut(item.key, modifiers: .command)
                    .disabled(actions == nil)
            }
            Divider()
            Button(L10n.commandPaletteTitle(lang)) { actions?.openCommandPalette() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(actions == nil)
            Button(privacy.hideAmounts ? L10n.privacyShow(lang) : L10n.privacyHide(lang)) { privacy.toggle() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Divider()
        }
    }
}
