import SwiftUI

enum TimesheetHourInputMode: String, CaseIterable, Identifiable {
    case decimal
    case time

    var id: String { rawValue }
}

struct TimeFieldFocusRequest: Equatable {
    let id: UUID
    let nonce: Int
}

/// TextField pour saisir des heures en decimal ou en duree horaire explicite.
/// Les valeurs sont toujours stockees en heures decimales.
struct TimeField: View {
    let placeholder: String
    @Binding var value: Decimal
    let mode: TimesheetHourInputMode
    let lang: AppLanguage
    var focusID: UUID? = nil
    var focusRequest: TimeFieldFocusRequest? = nil

    @State private var text: String = ""
    /// Dernier texte affiché ou déjà traité : un texte différent vient d'une
    /// frappe, seul cas où le champ écrit dans `value` (comme `DecimalField`).
    @State private var handledText: String = ""
    @State private var validationError: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .frame(maxWidth: .infinity, minHeight: 20)
            .facioField(error: validationError, density: .compact)
            .contentShape(Rectangle())
            .onTapGesture {
                isFocused = true
            }
            .help(validationError ?? L10n.hourInputHelp(lang, mode: mode))
            .onAppear {
                syncTextFromValue()
            }
            .onChange(of: text) { commitTyping() }
            .onChange(of: isFocused) {
                if !isFocused {
                    finishEditing()
                } else {
                    validationError = nil
                }
            }
            .onChange(of: mode) { syncTextFromValue() }
            .onChange(of: value) {
                if !isFocused {
                    syncTextFromValue()
                }
            }
            .onChange(of: focusRequest) { _, request in
                guard let focusID, request?.id == focusID else { return }
                isFocused = true
            }
            .onSubmit {
                finishEditing()
            }
    }

    private func syncTextFromValue() {
        validationError = nil
        handledText = value == 0 ? "" : formatForDisplay(value)
        text = handledText
    }

    /// Enregistre chaque frappe valide : changer de période en cours de saisie
    /// ne perd rien.
    private func commitTyping() {
        guard text != handledText else { return }
        let typed = TimesheetHourInputParser.typedValue(text, shown: handledText, mode: mode)
        handledText = text
        validationError = nil
        if let typed, typed != value { value = typed }
    }

    /// Fin de saisie : reformate ou signale l'erreur, mais n'écrit rien.
    /// L'affichage est arrondi (7,33 pour 7 h 20) : le relire modifiait les
    /// heures d'un champ simplement traversé.
    private func finishEditing() {
        guard TimesheetHourInputParser.parse(text, mode: mode) != nil else {
            validationError = mode == .decimal
                ? L10n.hourInputInvalidDecimal(lang)
                : L10n.hourInputInvalidTime(lang)
            return
        }
        syncTextFromValue()
    }

    private func formatForDisplay(_ d: Decimal) -> String {
        TimesheetHourInputParser.format(d, mode: mode, lang: lang)
    }
}
