import Foundation

// MARK: - Labels partages (utilises dans plusieurs ecrans)

extension L10n {

    // Actions
    static func new(_ l: AppLanguage) -> String { l == .fr ? "Nouveau" : "New" }
    static func add(_ l: AppLanguage) -> String { l == .fr ? "Ajouter" : "Add" }
    static func create(_ l: AppLanguage) -> String { l == .fr ? "Créer" : "Create" }
    static func delete(_ l: AppLanguage) -> String { l == .fr ? "Supprimer" : "Delete" }
    static func cancel(_ l: AppLanguage) -> String { l == .fr ? "Annuler" : "Cancel" }
    static func close(_ l: AppLanguage) -> String { l == .fr ? "Fermer" : "Close" }
    static func back(_ l: AppLanguage) -> String { l == .fr ? "Retour" : "Back" }
    static func save(_ l: AppLanguage) -> String { l == .fr ? "Enregistrer" : "Save" }
    static func duplicate(_ l: AppLanguage) -> String { l == .fr ? "Dupliquer" : "Duplicate" }
    static func download(_ l: AppLanguage) -> String { l == .fr ? "Télécharger" : "Download" }
    static func syncUpToDate(_ l: AppLanguage) -> String { l == .fr ? "Synchronisé" : "Up to date" }
    static func later(_ l: AppLanguage) -> String { l == .fr ? "Plus tard" : "Later" }
    static func understood(_ l: AppLanguage) -> String { l == .fr ? "Compris" : "Got it" }

    // Champs communs
    static func invalidNumber(_ l: AppLanguage) -> String { l == .fr ? "Nombre invalide" : "Invalid number" }
    static func name(_ l: AppLanguage) -> String { l == .fr ? "Nom" : "Name" }
    static func address(_ l: AppLanguage) -> String { l == .fr ? "Adresse" : "Address" }
    static func postalCode(_ l: AppLanguage) -> String { l == .fr ? "Code postal" : "Postal code" }
    static func city(_ l: AppLanguage) -> String { l == .fr ? "Ville" : "City" }
    static func email(_ l: AppLanguage) -> String { "Email" }
    static func phone(_ l: AppLanguage) -> String { l == .fr ? "Téléphone" : "Phone" }
    static func vatNumber(_ l: AppLanguage) -> String { l == .fr ? "Numéro TVA" : "VAT number" }
    static func apeCode(_ l: AppLanguage) -> String { l == .fr ? "Code APE" : "APE code" }

    // Labels generiques
    static func type(_ l: AppLanguage) -> String { "Type" }
    static func number(_ l: AppLanguage) -> String { l == .fr ? "Numéro" : "Number" }
    static func status(_ l: AppLanguage) -> String { l == .fr ? "Statut" : "Status" }
    static func language(_ l: AppLanguage) -> String { l == .fr ? "Langue" : "Language" }
    static func date(_ l: AppLanguage) -> String { "Date" }
    static func amount(_ l: AppLanguage) -> String { l == .fr ? "Montant" : "Amount" }
    static func notes(_ l: AppLanguage) -> String { "Notes" }
    static func blockchain(_ l: AppLanguage) -> String { "Blockchain" }
    static func contact(_ l: AppLanguage) -> String { "Contact" }
    static func logo(_ l: AppLanguage) -> String { "Logo" }
    static func iban(_ l: AppLanguage) -> String { "IBAN" }
    static func bic(_ l: AppLanguage) -> String { "BIC" }

    // Navigation
    static func selectSection(_ l: AppLanguage) -> String { l == .fr ? "Sélectionnez une section" : "Select a section" }

    // Preview / Export
    static func preview(_ l: AppLanguage) -> String { l == .fr ? "Aperçu" : "Preview" }
    static func exportPDF(_ l: AppLanguage) -> String { l == .fr ? "Exporter PDF" : "Export PDF" }
    static func exportFacturX(_ l: AppLanguage) -> String { l == .fr ? "Facture électronique" : "Electronic invoice" }
    static func exportFacturXHelp(_ l: AppLanguage) -> String { l == .fr ? "Exporter en Factur-X (PDF/A-3, XML embarqué)" : "Export as Factur-X (PDF/A-3, embedded XML)" }
    static func facturXOnlyInvoices(_ l: AppLanguage) -> String { l == .fr ? "La facture électronique Factur-X n'est disponible que pour les factures (pas les devis)." : "Factur-X e-invoicing is only available for invoices (not quotes)." }
    static func facturXOnlyEUR(_ l: AppLanguage, currency: String) -> String { l == .fr ? "Factur-X n'est disponible qu'en EUR pour le moment : indisponible en \(currency). Passez la facture en EUR." : "Factur-X is currently only available in EUR: unavailable in \(currency). Switch the invoice to EUR." }
    static func facturXTitle(_ l: AppLanguage) -> String { l == .fr ? "Facture électronique" : "Electronic invoice" }
    static func facturXIncompleteNoLines(_ l: AppLanguage) -> String { l == .fr ? "Ajoutez au moins une ligne avant de générer la facture électronique." : "Add at least one line before generating the e-invoice." }
    static func facturXIncompleteNumber(_ l: AppLanguage) -> String { l == .fr ? "Cette facture n'a pas de numéro." : "This invoice has no number." }
    static func facturXIncompleteClient(_ l: AppLanguage) -> String { l == .fr ? "Renseignez le nom du client de la facture." : "Add the invoice client's name." }
    static func facturXMissingSellerVAT(_ l: AppLanguage) -> String { l == .fr ? "Renseignez votre numéro de TVA intracommunautaire (Paramètres › Entreprise) : il est obligatoire pour une facture avec TVA." : "Add your intracommunity VAT number (Settings › Company): it is required for an invoice that charges VAT." }
    static func facturXUnsupportedExemptLine(_ l: AppLanguage) -> String { l == .fr ? "Une ligne à 0 % sur une facture avec TVA n'est pas encore prise en charge pour la facture électronique : l'exonération ne peut pas être qualifiée automatiquement. Retirez la ligne à 0 % ou appliquez-lui un taux de TVA." : "A 0% line on an invoice that charges VAT is not yet supported for e-invoicing: the exemption cannot be qualified automatically. Remove the 0% line or apply a VAT rate to it." }
    static func facturXMissingSellerTaxRegistration(_ l: AppLanguage) -> String { l == .fr ? "Renseignez votre SIRET (Paramètres › Entreprise) : il est obligatoire pour une facture en franchise de TVA (art. 293 B)." : "Add your SIRET (Settings › Company): it is required for a VAT-exempt (franchise) invoice." }
    static func facturXGenerationFailed(_ l: AppLanguage) -> String { l == .fr ? "Impossible de générer la facture électronique." : "Could not generate the e-invoice." }
    static func exportDocument(_ l: AppLanguage) -> String { l == .fr ? "Exporter le document" : "Export document" }
    static func chooseSaveLocation(_ l: AppLanguage) -> String { l == .fr ? "Choisissez où sauvegarder le fichier PDF" : "Choose where to save the PDF file" }
    static func chooseCSVSaveLocation(_ l: AppLanguage) -> String { l == .fr ? "Choisissez où sauvegarder le fichier CSV" : "Choose where to save the CSV file" }
    static func previewTitle(_ l: AppLanguage, number: String) -> String { l == .fr ? "Aperçu — \(number)" : "Preview — \(number)" }
    static func pdfGenerationError(_ l: AppLanguage) -> String { l == .fr ? "Erreur de génération" : "Generation error" }
    static func cannotGeneratePDF(_ l: AppLanguage) -> String { l == .fr ? "Impossible de générer le PDF." : "Could not generate PDF." }
    static func pdfExportError(_ l: AppLanguage) -> String { l == .fr ? "Erreur d'export PDF" : "PDF export error" }
    static func cannotExportPDF(_ l: AppLanguage) -> String {
        l == .fr ? "Impossible d'enregistrer le PDF. Vérifiez l'emplacement choisi et réessayez."
        : "Could not save the PDF. Check the selected location and try again."
    }

    // Alertes app
    static func firstLaunchTitle(_ l: AppLanguage) -> String { l == .fr ? "Bienvenue sur Facio !" : "Welcome to Facio!" }
    static func firstLaunchMessage(_ l: AppLanguage) -> String {
        l == .fr ? "Quelques étapes pour envoyer votre première facture. Vous pouvez les faire dans l'ordre que vous voulez."
        : "A few steps to send your first invoice. You can do them in any order."
    }
    static func startCompanyTitle(_ l: AppLanguage) -> String { l == .fr ? "Votre entreprise" : "Your company" }
    static func startCompanyHint(_ l: AppLanguage) -> String {
        l == .fr ? "Nom, adresse et SIRET, obligatoires sur vos factures." : "Name, address and SIRET, required on your invoices."
    }
    static func startPaymentTitle(_ l: AppLanguage) -> String { l == .fr ? "Vos coordonnées de paiement" : "Your payment details" }
    static func startPaymentHint(_ l: AppLanguage) -> String {
        l == .fr ? "L'IBAN ou le wallet où vos clients vous paient." : "The IBAN or wallet where your clients pay you."
    }
    static func startClientTitle(_ l: AppLanguage) -> String { l == .fr ? "Votre premier client" : "Your first client" }
    static func startClientHint(_ l: AppLanguage) -> String {
        l == .fr ? "Ses coordonnées seront reprises sur ses factures et devis." : "Their details are reused on their invoices and quotes."
    }
    static func startInvoiceTitle(_ l: AppLanguage) -> String { l == .fr ? "Votre première facture" : "Your first invoice" }
    static func startInvoiceHint(_ l: AppLanguage) -> String {
        l == .fr ? "Elle reste en brouillon tant que vous ne l'envoyez pas." : "It stays a draft until you send it."
    }
    static func startFillIn(_ l: AppLanguage) -> String { l == .fr ? "Renseigner" : "Fill in" }
    static func startEdit(_ l: AppLanguage) -> String { l == .fr ? "Modifier" : "Edit" }
    static func startStepDone(_ l: AppLanguage) -> String { l == .fr ? "Fait" : "Done" }
    static func startStepCount(_ l: AppLanguage, step: Int, total: Int) -> String {
        l == .fr ? "Étape \(step) sur \(total)" : "Step \(step) of \(total)"
    }
    static func startNext(_ l: AppLanguage) -> String { l == .fr ? "Suivant" : "Next" }
    static func startBackToSteps(_ l: AppLanguage) -> String { l == .fr ? "Retour aux étapes" : "Back to steps" }
    static func updateAvailableTitle(_ l: AppLanguage) -> String { l == .fr ? "Nouvelle version disponible" : "New version available" }
    static func updateAvailableMessage(_ l: AppLanguage, version: String) -> String {
        l == .fr ? "Facio \(version) est disponible. Téléchargez la dernière version sur GitHub."
        : "Facio \(version) is available. Download the latest version from GitHub."
    }
    static func moreActions(_ l: AppLanguage) -> String { l == .fr ? "Autres actions" : "More actions" }
}
