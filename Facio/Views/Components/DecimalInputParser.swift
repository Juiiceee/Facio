import Foundation

/// Lecture d'un nombre saisi : tout le texte est compris, ou rien ne l'est.
///
/// `Decimal(string:)` s'arrête au premier caractère inconnu : « 1 200,50 »
/// donnait 1, sans erreur.
enum DecimalInputParser {
    /// `nil` si la saisie n'est pas un nombre ; 0 si elle est vide.
    static func parse(_ input: String, format: AppLanguage, maximumFractionDigits: Int) -> Decimal? {
        // `isWhitespace` couvre aussi les espaces insécables U+00A0 et U+202F.
        let compact = input.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { return .zero }
        guard let normalized = normalize(compact, format: format),
              var decimal = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }

        // Même arrondi que l'affichage : la valeur enregistrée est celle qu'on lit.
        var rounded = Decimal()
        NSDecimalRound(&rounded, &decimal, maximumFractionDigits, .bankers)
        return rounded
    }

    /// Ramène la saisie à la forme « 1200.50 », ou `nil` si elle est mal formée.
    private static func normalize(_ text: String, format: AppLanguage) -> String? {
        func matches(_ pattern: String) -> Bool {
            text.range(of: pattern, options: .regularExpression) != nil
        }
        // « 1,200 » vaut mille deux cents au format anglais. Au format français,
        // un séparateur seul reste décimal, point du pavé numérique compris.
        if format == .en, matches(#"^-?[1-9][0-9]{0,2},[0-9]{3}$"#) {
            return text.replacingOccurrences(of: ",", with: "")
        }
        if matches(#"^-?([0-9]+[.,]?[0-9]*|[.,][0-9]+)$"#) {
            return text.replacingOccurrences(of: ",", with: ".")
        }
        // 1.234,56 · 1.234.567
        if matches(#"^-?[0-9]{1,3}(\.[0-9]{3})+,[0-9]*$|^-?[0-9]{1,3}(\.[0-9]{3}){2,}$"#) {
            return text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        // 1,234.56 · 1,234,567
        if matches(#"^-?[0-9]{1,3}(,[0-9]{3})+\.[0-9]*$|^-?[0-9]{1,3}(,[0-9]{3}){2,}$"#) {
            return text.replacingOccurrences(of: ",", with: "")
        }
        return nil
    }
}
