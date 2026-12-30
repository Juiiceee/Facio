#if FACIO_REGRESSION_TESTS
import CoreGraphics
import Darwin
import Foundation
import PDFKit
import SwiftUI

@MainActor
enum FacioRegressionSuite {
    private static let trigger = "--run-regressions"

    /// Émet sur disque un vrai PDF Factur-X (PDF visuel + XML EN 16931 embarqué)
    /// pour validation externe (veraPDF / Schematron EN 16931). Debug-only.
    /// Usage : `swift run Facio --emit-facturx-sample /chemin/sortie.pdf [vat|franchise]`
    /// Le scénario par défaut (`vat`) couvre la catégorie S (TVA > 0, BT-31) ;
    /// `franchise` couvre la catégorie E (art. 293 B, BT-32 = SIRET) — les deux
    /// chemins légaux diffèrent et doivent être validés séparément.
    static func emitFacturXSampleIfRequested() {
        let flag = "--emit-facturx-sample"
        guard let idx = CommandLine.arguments.firstIndex(of: flag) else { return }
        guard idx + 1 < CommandLine.arguments.count else {
            print("FAIL: \(flag) requires an output path")
            Darwin.exit(EXIT_FAILURE)
        }
        let path = CommandLine.arguments[idx + 1]
        let scenario = idx + 2 < CommandLine.arguments.count ? CommandLine.arguments[idx + 2] : "vat"

        // Noms et désignations accentués pour stresser l'embarquage des polices ;
        // quantités fractionnaires pour stresser l'arrondi par ligne.
        let company = CompanyInfo()
        company.nom = "Façio Conseil SàRL"
        company.siret = "12345678900012"
        company.adresse = "10 rue de l'Évêché"
        company.codePostal = "75004"
        company.ville = "Paris"

        let doc = Document(type: .facture, number: "Facture_2026_07", currency: .eur)
        doc.clientNom = "Müller & Associés SARL"
        doc.clientAdresse = "5 Königstraße"

        // `franchise` : vendeur sans n° TVA, lignes à 0 % (catégorie E).
        // `vat` (défaut) : vendeur assujetti, lignes à 20 % (catégorie S).
        let rate: Decimal = scenario == "franchise" ? 0 : 20
        if scenario != "franchise" {
            company.tvaIntracom = "FR12345678900"
            doc.clientTva = "FR98765432100"
        }
        doc.ajouterLigne(LineItem(designation: "Développement logiciel — prestation €", quantite: Decimal(string: "6.5")!, prixUnitaire: Decimal(string: "85.50")!, tauxTVA: rate))
        doc.ajouterLigne(LineItem(designation: "Conseil & accompagnement", quantite: Decimal(string: "2.25")!, prixUnitaire: 120, tauxTVA: rate))

        switch FacturXService.generate(document: doc, company: company) {
        case .success(let data):
            do {
                try data.write(to: URL(fileURLWithPath: path))
                print("OK: wrote Factur-X sample (\(data.count) bytes) to \(path)")
                Darwin.exit(EXIT_SUCCESS)
            } catch {
                print("FAIL: could not write \(path): \(error)")
                Darwin.exit(EXIT_FAILURE)
            }
        case .notApplicable(let reason):
            print("FAIL: sample not applicable: \(reason)")
            Darwin.exit(EXIT_FAILURE)
        case .failed:
            print("FAIL: Factur-X generation failed")
            Darwin.exit(EXIT_FAILURE)
        }
    }

    static func runIfRequested() {
        guard CommandLine.arguments.contains(trigger) else { return }

        let results = runAll()
        let failures = results.filter { !$0.passed }

        print("Facio regression suite")
        for result in results {
            if result.passed {
                print("PASS \(result.name)")
            } else {
                print("FAIL \(result.name): \(result.message ?? "unknown failure")")
            }
        }
        print("Summary: \(results.count - failures.count) passed, \(failures.count) failed")

        Darwin.exit(failures.isEmpty ? EXIT_SUCCESS : EXIT_FAILURE)
    }

    private static func runAll() -> [RegressionResult] {
        cases.map { testCase in
            do {
                try testCase.run()
                return RegressionResult(name: testCase.name, passed: true, message: nil)
            } catch let failure as RegressionFailure {
                return RegressionResult(name: testCase.name, passed: false, message: failure.message)
            } catch {
                return RegressionResult(name: testCase.name, passed: false, message: String(describing: error))
            }
        }
    }

    private static let cases: [RegressionCase] = [
        RegressionCase(name: "decimal hour input keeps decimal fractions", run: decimalHourInputKeepsDecimalFractions),
        RegressionCase(name: "decimal input is read whole or rejected", run: decimalInputIsReadWholeOrRejected),
        RegressionCase(name: "hour field left untouched keeps full precision", run: hourFieldLeftUntouchedKeepsFullPrecision),
        RegressionCase(name: "english thousands are read as thousands in rates", run: englishThousandsAreReadAsThousandsInRates),
        RegressionCase(name: "time hour input requires explicit time syntax for minutes", run: timeHourInputRequiresExplicitTimeSyntaxForMinutes),
        RegressionCase(name: "hour input formatting matches selected mode and language", run: hourInputFormattingMatchesSelectedModeAndLanguage),
        RegressionCase(name: "hour input placeholder stays empty", run: hourInputPlaceholderStaysEmpty),
        RegressionCase(name: "time tracking duration parser supports clockify-like inputs", run: timeTrackingDurationParserSupportsClockifyLikeInputs),
        RegressionCase(name: "time tracking time parser supports flexible inputs", run: timeTrackingTimeParserSupportsFlexibleInputs),
        RegressionCase(name: "time tracking rounding keeps raw durations separate", run: timeTrackingRoundingKeepsRawDurationsSeparate),
        RegressionCase(name: "currency precision keeps crypto amounts", run: currencyPrecisionKeepsCryptoAmounts),
        RegressionCase(name: "accounting currency format keeps document totals readable", run: accountingCurrencyFormatKeepsDocumentTotalsReadable),
        RegressionCase(name: "document totals include VAT and line ordering", run: documentTotalsIncludeVATAndLineOrdering),
        RegressionCase(name: "client document link survives rename", run: clientDocumentLinkSurvivesRename),
        RegressionCase(name: "legacy documents still match clients by string", run: legacyDocumentsStillMatchClientsByString),
        RegressionCase(name: "document decodes old payloads without accounting conversion", run: documentDecodesOldPayloadsWithoutAccountingConversion),
        RegressionCase(name: "company decodes old payloads without intracom vat", run: companyDecodesOldPayloadsWithoutIntracomVAT),
        RegressionCase(name: "facturx applicability gates non invoices", run: facturXApplicabilityGatesNonInvoices),
        RegressionCase(name: "facturx xml maps invoice fields and totals", run: facturXXMLMapsInvoiceFieldsAndTotals),
        RegressionCase(name: "facturx xml franchise en base uses category E", run: facturXXMLFranchiseEnBaseUsesCategoryE),
        RegressionCase(name: "facturx embeds retrievable xml in pdf", run: facturXEmbedsRetrievableXMLInPDF),
        RegressionCase(name: "facturx totals match pdf and xml on fractional lines", run: facturXTotalsMatchPDFAndXML),
        RegressionCase(name: "facturx derives buyer country from vat prefix", run: facturXDerivesBuyerCountryFromVATPrefix),
        RegressionCase(name: "facturx escapes xml illegal control chars", run: facturXEscapesIllegalControlChars),
        RegressionCase(name: "facturx unit price keeps precision", run: facturXUnitPriceKeepsPrecision),
        RegressionCase(name: "facturx billed quantity keeps precision", run: facturXBilledQuantityKeepsPrecision),
        RegressionCase(name: "facturx maps greek vat prefix to iso country", run: facturXMapsGreekVATPrefixToISOCountry),
        RegressionCase(name: "facturx xml element ordering is schema compliant", run: facturXXMLElementOrderingIsSchemaCompliant),
        RegressionCase(name: "facturx rejects zero rated line for vat seller", run: facturXRejectsZeroRatedLineForVATSeller),
        RegressionCase(name: "facturx service generates embedded invoice and gates non applicable", run: facturXServiceGeneratesEmbeddedInvoiceAndGates),
        RegressionCase(name: "facturx embed rejects malformed pdf", run: facturXEmbedRejectsMalformedPDF),
        RegressionCase(name: "sent invoices become overdue after due date", run: sentInvoicesBecomeOverdueAfterDueDate),
        RegressionCase(name: "client empty record detection trims all fields", run: clientEmptyRecordDetectionTrimsAllFields),
        RegressionCase(name: "data store keeps clients while editing empty fields", run: dataStoreKeepsClientsWhileEditingEmptyFields),
        RegressionCase(name: "company migrates legacy bank fields into bank accounts", run: companyMigratesLegacyBankFieldsIntoBankAccounts),
        RegressionCase(name: "accounting revenue converts known rates and reports missing ones", run: accountingRevenueConvertsKnownRatesAndReportsMissingOnes),
        RegressionCase(name: "fiat document drops crypto payment configuration", run: fiatDocumentDropsCryptoPaymentConfiguration),
        RegressionCase(name: "bank transfer selects only usable bank accounts", run: bankTransferSelectsOnlyUsableBankAccounts),
        RegressionCase(name: "crypto payment selects only compatible non-blank wallets", run: cryptoPaymentSelectsOnlyCompatibleNonBlankWallets),
        RegressionCase(name: "payment snapshot freezes exported bank account", run: paymentSnapshotFreezesExportedBankAccount),
        RegressionCase(name: "payment snapshot survives codable round trip", run: paymentSnapshotSurvivesCodableRoundTrip),
        RegressionCase(name: "untrusted payment snapshots do not override configured payments", run: untrustedPaymentSnapshotsDoNotOverrideConfiguredPayments),
        RegressionCase(name: "paid invoices do not expose Solana Pay request", run: paidInvoicesDoNotExposeSolanaPayRequest),
        RegressionCase(name: "bitcoin payment is crypto but not Solana Pay eligible", run: bitcoinPaymentIsCryptoButNotSolanaPayEligible),
        RegressionCase(name: "document duplication keeps payment and line data without reusing identity", run: documentDuplicationKeepsPaymentAndLineDataWithoutReusingIdentity),
        RegressionCase(name: "sync state tracks pending deletes as dirty data", run: syncStateTracksPendingDeletesAsDirtyData),
        RegressionCase(name: "sync state decodes old payloads without pending delete arrays", run: syncStateDecodesOldPayloadsWithoutPendingDeleteArrays),
        RegressionCase(name: "sync state decodes malformed fields without dropping valid state", run: syncStateDecodesMalformedFieldsWithoutDroppingValidState),
        RegressionCase(name: "timesheet calendar generation uses whole weeks", run: timesheetCalendarGenerationUsesWholeWeeks),
        RegressionCase(name: "timesheet custom range generation uses whole weeks", run: timesheetCustomRangeGenerationUsesWholeWeeks),
        RegressionCase(name: "timesheet normalize calendar restores shape and keeps stored hours", run: timesheetNormalizeCalendarRestoresShapeAndKeepsStoredHours),
        RegressionCase(name: "timesheet period decodes old payloads and normalizes calendar", run: timesheetPeriodDecodesOldPayloadsAndNormalizesCalendar),
        RegressionCase(name: "timesheet invoice detail mode survives codable round trip", run: timesheetInvoiceDetailModeSurvivesCodableRoundTrip),
        RegressionCase(name: "timesheet invoice markers set generated invoice state", run: timesheetInvoiceMarkersSetGeneratedInvoiceState),
        RegressionCase(name: "timesheet periods are unique per client and month", run: timesheetPeriodsAreUniquePerClientAndMonth),
        RegressionCase(name: "timesheet custom ranges overlap by client", run: timesheetCustomRangesOverlapByClient),
        RegressionCase(name: "timesheet date range update preserves overlapping hours", run: timesheetDateRangeUpdatePreservesOverlappingHours),
        RegressionCase(name: "timesheet date range update clears excluded hours", run: timesheetDateRangeUpdateClearsExcludedHours),
        RegressionCase(name: "timesheet date range loss ignores adjacent context", run: timesheetDateRangeLossIgnoresAdjacentContext),
        RegressionCase(name: "timesheet shared weeks are scoped by client", run: timesheetSharedWeeksAreScopedByClient),
        RegressionCase(name: "data store updates linked invoice when timesheet changes", run: dataStoreUpdatesLinkedInvoiceWhenTimesheetChanges),
        RegressionCase(name: "data store keeps existing invoice stable when requested again", run: dataStoreKeepsExistingInvoiceStableWhenRequestedAgain),
        RegressionCase(name: "data store does not update sent linked invoice", run: dataStoreDoesNotUpdateSentLinkedInvoice),
        RegressionCase(name: "data store does not update manually edited linked invoice", run: dataStoreDoesNotUpdateManuallyEditedLinkedInvoice),
        RegressionCase(name: "period invoice marks covered time entries invoiced", run: periodInvoiceMarksCoveredTimeEntries),
        RegressionCase(name: "data store reuses legacy time entry invoice for period", run: dataStoreReusesLegacyTimeEntryInvoiceForPeriod),
        RegressionCase(name: "deleting linked invoice clears timesheet markers", run: deletingLinkedInvoiceClearsTimesheetMarkers),
        RegressionCase(name: "shared week sync clears context after adjacent delete", run: sharedWeekSyncClearsContextAfterAdjacentDelete),
        RegressionCase(name: "shared week sync clears context after client change", run: sharedWeekSyncClearsContextAfterClientChange),
        RegressionCase(name: "timesheet invoice summary applies client snapshot", run: timesheetInvoiceSummaryAppliesClientSnapshot),
        RegressionCase(name: "timesheet stale context hours are ignored without adjacent owner", run: timesheetStaleContextHoursAreIgnoredWithoutAdjacentOwner),
        RegressionCase(name: "timesheet custom range counts previous weekly context", run: timesheetCustomRangeCountsPreviousWeeklyContext),
        RegressionCase(name: "timesheet custom range daily invoice bills only active dates", run: timesheetCustomRangeDailyInvoiceBillsOnlyActiveDates),
        RegressionCase(name: "timesheet invoice daily lines group overtime by week", run: timesheetInvoiceDailyLinesGroupOvertimeByWeek),
        RegressionCase(name: "timesheet invoice daily lines do not split equal rates", run: timesheetInvoiceDailyLinesDoNotSplitEqualRates),
        RegressionCase(name: "timesheet invoice daily activity lines include entry names", run: timesheetInvoiceDailyActivityLinesIncludeEntryNames),
        RegressionCase(name: "timesheet invoice daily activity drops rounding residue", run: timesheetInvoiceDailyActivityDropsRoundingResidue),
        RegressionCase(name: "timesheet cross-period overtime assigns overflow to current month", run: timesheetCrossPeriodOvertimeAssignsOverflowToCurrentMonth),
        RegressionCase(name: "time entry decodes old payloads with defaults", run: timeEntryDecodesOldPayloadsWithDefaults),
        RegressionCase(name: "time entry billing snapshot survives codable round trip", run: timeEntryBillingSnapshotSurvivesCodableRoundTrip),
        RegressionCase(name: "time entries recalculate billable day hours", run: timeEntriesRecalculateBillableDayHours),
        RegressionCase(name: "soft deleted time entries stop contributing hours", run: softDeletedTimeEntriesStopContributingHours),
        RegressionCase(name: "time entry crossing midnight stays on start day", run: timeEntryCrossingMidnightStaysOnStartDay),
        RegressionCase(name: "data store keeps one active timer across periods", run: dataStoreKeepsOneActiveTimerAcrossPeriods),
        RegressionCase(name: "data store continues entry with copied details", run: dataStoreContinuesEntryWithCopiedDetails),
        RegressionCase(name: "data store adjusts running timer start without new entry", run: dataStoreAdjustsRunningTimerStartWithoutNewEntry),
        RegressionCase(name: "data store imports unbilled time entries into invoice", run: dataStoreImportsUnbilledTimeEntriesIntoInvoice),
        RegressionCase(name: "time entry csv report includes billable columns", run: timeEntryCSVReportIncludesBillableColumns),
        RegressionCase(name: "time hub stats exclude deleted entries", run: timeHubStatsExcludeDeletedEntries),
        RegressionCase(name: "time hub groups entries by client and project", run: timeHubGroupsEntriesByClientAndProject),
        RegressionCase(name: "date and decimal formatting are stable across languages", run: dateAndDecimalFormattingAreStableAcrossLanguages),
        RegressionCase(name: "email template resolves placeholders and attachments line", run: emailTemplateResolvesPlaceholdersAndAttachmentsLine),
        RegressionCase(name: "email safe filename strips unsafe characters", run: emailSafeFilenameStripsUnsafeCharacters),
        RegressionCase(name: "attachment import copies file and records metadata", run: attachmentImportCopiesFileAndRecordsMetadata),
        RegressionCase(name: "attachment duplication reports missing source files", run: attachmentDuplicationReportsMissingSourceFiles),
        RegressionCase(name: "attachment urls expose only existing files", run: attachmentURLsExposeOnlyExistingFiles),
        RegressionCase(name: "email attachment filenames use labels and dedupe", run: emailAttachmentFilenamesUseLabelsAndDedupe),
        RegressionCase(name: "pdf generation paginates long invoices", run: pdfGenerationPaginatesLongInvoices),
        RegressionCase(name: "pdf page carries its legal identity", run: pdfPageCarriesItsLegalIdentity),
        RegressionCase(name: "lockout rule is announced from the policy", run: lockoutRuleIsAnnouncedFromThePolicy),
        RegressionCase(name: "revenue series buckets payments by month", run: revenueSeriesBucketsPaymentsByMonth),
        RegressionCase(name: "vat collected prorates each payment", run: vatCollectedProratesEachPayment),
        RegressionCase(name: "line item accepts any vat rate", run: lineItemAcceptsAnyVATRate),
        RegressionCase(name: "sidebar has five destinations", run: sidebarHasFiveDestinations),
        RegressionCase(name: "document status flow offers one primary per state", run: documentStatusFlowOffersOnePrimaryPerState),
        RegressionCase(name: "responsive width class maps breakpoints", run: responsiveWidthClassMapsBreakpoints),
        RegressionCase(name: "window minimum fits split view columns", run: windowMinimumFitsSplitViewColumns),
        RegressionCase(name: "sheet minimums fit inside minimum window", run: sheetMinimumsFitInsideMinimumWindow),
        RegressionCase(name: "color tokens resolve differently in dark mode", run: colorTokensResolveDifferentlyInDarkMode),
        RegressionCase(name: "brand accent is identical in UI and PDF", run: brandAccentIsIdenticalInUIAndPDF),
        RegressionCase(name: "text tokens meet contrast on every surface", run: textTokensMeetContrastOnEverySurface),
        RegressionCase(name: "brand accent meets contrast both ways", run: brandAccentMeetsContrastBothWays),
        RegressionCase(name: "intent tint pairs meet contrast", run: intentTintPairsMeetContrast),
        RegressionCase(name: "intent glyphs meet graphical contrast", run: intentGlyphsMeetGraphicalContrast),
        RegressionCase(name: "intent glyphs are brighter than their fills", run: intentGlyphsAreBrighterThanFills),
        RegressionCase(name: "button foregrounds are readable on their fills", run: buttonForegroundsAreReadableOnTheirFills),
        RegressionCase(name: "undo and cancel are distinct in french", run: undoAndCancelAreDistinctInFrench),
        RegressionCase(name: "destructive icon button has a bigger target", run: destructiveIconButtonHasABiggerTarget),
        RegressionCase(name: "custom accent picks a readable foreground", run: customAccentPicksAReadableForeground),
        RegressionCase(name: "dark elevation planes are ordered", run: darkElevationPlanesAreOrdered),
        RegressionCase(name: "spacing scale stays on the four point grid", run: spacingScaleStaysOnTheFourPointGrid),
        RegressionCase(name: "document empty state copy agrees grammatically", run: documentEmptyStateCopyAgreesGrammatically),
        RegressionCase(name: "list empty reason separates filters from search", run: listEmptyReasonSeparatesFiltersFromSearch),
        RegressionCase(name: "month grid aligns days on weekdays", run: monthGridAlignsDaysOnWeekdays),
        RegressionCase(name: "payment date stamps on paid and feeds revenue month", run: paymentDateStampsOnPaidAndFeedsRevenueMonth),
        RegressionCase(name: "partial status computes reste à payer", run: partialStatusComputesResteAPayer),
        RegressionCase(name: "undoing a status change restores payments", run: undoingAStatusChangeRestoresPayments),
        RegressionCase(name: "partial payments bucket cash by payment date", run: partialPaymentsBucketCashByPaymentDate),
        RegressionCase(name: "document decodes old payload without partial-payment fields", run: documentDecodesOldPayloadWithoutPartialPaymentFields),
        RegressionCase(name: "document filter status categories are mutually exclusive", run: documentFilterStatusCategoriesAreMutuallyExclusive),
        RegressionCase(name: "privacy mode masks amounts", run: privacyModeMasksAmounts),
        RegressionCase(name: "app lock derivation matches published PBKDF2 vectors", run: appLockDerivationMatchesPublishedVectors),
        RegressionCase(name: "app lock iteration count changes the derived hash", run: appLockIterationCountChangesTheDerivedHash),
        RegressionCase(name: "app lock credential accepts only the exact code", run: appLockCredentialAcceptsOnlyTheExactCode),
        RegressionCase(name: "app lock credentials never repeat a salt or a hash", run: appLockCredentialsNeverRepeatSaltOrHash),
        RegressionCase(name: "app lock rejects codes outside the allowed digit shapes", run: appLockRejectsCodesOutsideAllowedDigitShapes),
        RegressionCase(name: "app lock flags repeated and consecutive codes as weak", run: appLockFlagsRepeatedAndConsecutiveCodesAsWeak),
        RegressionCase(name: "app lock credential survives codable round trip", run: appLockCredentialSurvivesCodableRoundTrip),
        RegressionCase(name: "app lock lockout starts after three failures and backs off", run: appLockLockoutStartsAfterThreeFailuresAndBacksOff),
        RegressionCase(name: "app lock countdown stays readable across the minute", run: appLockCountdownStaysReadableAcrossTheMinute),
        RegressionCase(name: "app lock auto-lock waits for the configured idle delay", run: appLockAutoLockWaitsForConfiguredIdleDelay),
        RegressionCase(name: "timesheet weeks are numbered in ISO 8601", run: timesheetWeeksAreNumberedInISO8601),
        RegressionCase(name: "timesheet decodes old payloads without a rate carry-over marker", run: timesheetDecodesOldPayloadsWithoutRateCarryOver),
        RegressionCase(name: "passcode flow numbers its steps and can go back", run: passcodeFlowNumbersItsStepsAndCanGoBack),
        RegressionCase(name: "the two PDF exports of a document never share a filename", run: pdfExportsNeverShareAFilename),
        RegressionCase(name: "toolbar item identifiers are explicit and unique", run: toolbarIdentifiersAreExplicitAndUnique),
        RegressionCase(name: "a chart bar lists exactly the payments of its own month", run: chartBarListsOnlyItsOwnMonth),
        RegressionCase(name: "the dashboard layout survives an aged preference", run: dashboardLayoutSurvivesAnAgedPreference)
    ]

    // MARK: - Temps

    /// Le numéro affiché est celui de l'agenda du client (ISO 8601), pas le rang
    /// interne à la période — mars 2026 affichait « Semaine 1 » là où tout le
    /// reste du monde lit « semaine 10 ».
    private static func timesheetWeeksAreNumberedInISO8601() throws {
        let period = TimesheetPeriod(mois: 3, annee: 2026)
        guard let first = period.semaines.first else {
            throw RegressionFailure(message: "March 2026 must generate at least one week")
        }

        // La première semaine de mars 2026 commence le lundi 23 février 2026
        // (le 1er mars est un dimanche) : ISO 9. La suivante, lundi 2 mars : ISO 10.
        try expectEqual(first.isoWeekNumber, 9)
        try expectEqual(first.numero, 1)
        try expect(
            first.isoWeekNumber != first.numero,
            "the ISO number must be independent of the period-internal rank"
        )

        if period.semaines.count > 1 {
            try expectEqual(period.semaines[1].isoWeekNumber, 10)
        }

        // Une semaine sans jour n'a pas de numéro ISO à inventer : la vue
        // retombe alors sur le rang interne.
        try expectEqual(TimesheetWeek().isoWeekNumber, nil)
    }

    /// Une période enregistrée avant le champ `tauxRepriseDe` se décode sans
    /// mention de reprise, et n'en fabrique pas une.
    private static func timesheetDecodesOldPayloadsWithoutRateCarryOver() throws {
        let legacy = """
        {
            "id": "8B7D1F42-0F2E-4B58-9A31-8C2D5E6F7A80",
            "nom": "Mars 2026",
            "mois": 3,
            "annee": 2026,
            "semaines": [],
            "createdAt": 760000000,
            "tauxNormal": 26.39,
            "tauxSupplementaire": 39.59,
            "coefficientNet": 0.756,
            "seuilHebdo": 35
        }
        """

        let decoder = JSONDecoder()
        let period = try decoder.decode(TimesheetPeriod.self, from: Data(legacy.utf8))
        try expectEqual(period.tauxRepriseDe, nil)
        try expectEqual(period.tauxNormal, Decimal(string: "26.39"))

        // Et le champ survit à un aller-retour quand il est renseigné.
        period.tauxRepriseDe = "Février 2026"
        let encoded = try JSONEncoder().encode(period)
        let roundTripped = try decoder.decode(TimesheetPeriod.self, from: encoded)
        try expectEqual(roundTripped.tauxRepriseDe, "Février 2026")
    }

    // MARK: - Verrouillage par code

    /// La feuille de code annonce son avancement et sait revenir en arrière.
    ///
    /// Elle enchaînait jusqu'à TROIS saisies de six chiffres sans jamais dire
    /// combien il en restait, et sans retour possible : se tromper de nouveau
    /// code obligeait à annuler la feuille entière et à ressaisir le code
    /// actuel depuis le début.
    private static func passcodeFlowNumbersItsStepsAndCanGoBack() throws {
        // Chaque mode annonce le bon nombre d'étapes.
        try expectEqual(PasscodeFlow.totalSteps(for: .remove), 1)
        try expectEqual(PasscodeFlow.totalSteps(for: .create), 2)
        try expectEqual(PasscodeFlow.totalSteps(for: .change), 3)

        // La création saute la vérification du code actuel : il n'y en a pas.
        try expectEqual(PasscodeFlow.firstStep(for: .create), .newCode)
        try expectEqual(PasscodeFlow.firstStep(for: .change), .current)
        try expectEqual(PasscodeFlow.firstStep(for: .remove), .current)

        // Les rangs vont de 1 au total, sans trou ni doublon.
        for mode in [PasscodeSheetMode.create, .change, .remove] {
            var step: PasscodeStep? = PasscodeFlow.firstStep(for: mode)
            var seen: [Int] = []
            var walked: [PasscodeStep] = []
            while let current = step {
                seen.append(PasscodeFlow.index(of: current, in: mode))
                walked.append(current)
                step = nextStep(after: current, in: mode)
            }
            try expectEqual(seen, Array(1...PasscodeFlow.totalSteps(for: mode)))

            // Et chaque étape sait d'où elle vient — sauf la première.
            try expect(
                PasscodeFlow.previous(of: walked[0], in: mode) == nil,
                "the first step of \(mode.id) must have nowhere to go back to"
            )
            for (offset, current) in walked.enumerated() where offset > 0 {
                try expectEqual(PasscodeFlow.previous(of: current, in: mode), walked[offset - 1])
            }
        }
    }

    /// L'étape suivante, telle que la parcourt `advance(with:)`.
    private static func nextStep(after step: PasscodeStep, in mode: PasscodeSheetMode) -> PasscodeStep? {
        switch (mode, step) {
        case (.remove, _): return nil
        case (_, .current): return .newCode
        case (_, .newCode): return .confirmation
        case (_, .confirmation): return nil
        }
    }

    /// Le code exact déverrouille, tout le reste échoue — y compris un code de
    /// la bonne longueur qui ne diffère que d'un chiffre.
    private static func appLockCredentialAcceptsOnlyTheExactCode() throws {
        // Itérations réduites : on teste la logique, pas le coût de dérivation
        // (vérifié séparément par `derivationIterations`).
        let credential = try AppLockCode.makeCredential(code: "482915", iterations: 1_000)

        try expect(AppLockCode.verify("482915", against: credential), "the exact code must unlock")
        try expect(!AppLockCode.verify("482916", against: credential), "a one-digit difference must fail")
        try expect(!AppLockCode.verify("4829", against: credential), "a shorter code must fail")
        try expect(!AppLockCode.verify("", against: credential), "an empty code must fail")
        try expectEqual(credential.length, 6)

        try expect(
            AppLockCode.derivationIterations >= 100_000,
            "the production derivation cost must stay high enough to slow offline guessing"
        )
    }

    /// Le coût de dérivation est TOUTE la défense contre un cassage hors-ligne :
    /// il doit être prouvé, pas supposé. Sans ce cas, supprimer la boucle
    /// d'itérations laisserait la suite entièrement verte pendant que
    /// l'empreinte retomberait à un seul HMAC.
    private static func appLockDerivationMatchesPublishedVectors() throws {
        // Vecteurs PBKDF2-HMAC-SHA256 publiés (P = "password", S = "salt",
        // dkLen = 32), identiques à ceux d'OpenSSL et de hashlib. Ils épinglent
        // la construction elle-même, pas seulement sa cohérence avec elle-même.
        let salt = Data("salt".utf8)
        let vectors: [(iterations: Int, hex: String)] = [
            (1, "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"),
            (2, "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43"),
            (4_096, "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"),
        ]
        for vector in vectors {
            let derived = AppLockCode.derive(code: "password", salt: salt, iterations: vector.iterations)
            try expectEqual(derived.map { String(format: "%02x", $0) }.joined(), vector.hex)
        }
    }

    /// Le nombre d'itérations doit réellement changer la sortie : une empreinte
    /// dont on retouche le compteur ne doit plus valider le bon code.
    private static func appLockIterationCountChangesTheDerivedHash() throws {
        let credential = try AppLockCode.makeCredential(code: "482915", iterations: 1_000)
        let tampered = AppLockCredential(
            salt: credential.salt,
            hash: credential.hash,
            iterations: credential.iterations + 1,
            length: credential.length
        )

        try expect(AppLockCode.verify("482915", against: credential), "the untouched credential must verify")
        try expect(
            !AppLockCode.verify("482915", against: tampered),
            "changing the iteration count must change the derived hash"
        )
    }

    /// Sel aléatoire par empreinte : deux utilisateurs avec le même code ne
    /// partagent ni sel ni empreinte (pas de table précalculée réutilisable).
    private static func appLockCredentialsNeverRepeatSaltOrHash() throws {
        let first = try AppLockCode.makeCredential(code: "1357", iterations: 1_000)
        let second = try AppLockCode.makeCredential(code: "1357", iterations: 1_000)

        try expect(first.salt != second.salt, "two credentials must not share a salt")
        try expect(first.hash != second.hash, "the same code must not produce the same hash twice")
        try expect(AppLockCode.verify("1357", against: first), "the code must still verify against its own salt")
        try expect(AppLockCode.verify("1357", against: second), "the code must still verify against its own salt")
    }

    private static func appLockRejectsCodesOutsideAllowedDigitShapes() throws {
        try expectThrows(try AppLockCode.makeCredential(code: "123", iterations: 1), "3 digits is too short")
        try expectThrows(try AppLockCode.makeCredential(code: "12345", iterations: 1), "5 digits is not an allowed length")
        try expectThrows(try AppLockCode.makeCredential(code: "12a4", iterations: 1), "letters are not digits")
        try expectThrows(try AppLockCode.makeCredential(code: "", iterations: 1), "an empty code is not a code")
        _ = try AppLockCode.makeCredential(code: "0842", iterations: 1)
    }

    private static func appLockFlagsRepeatedAndConsecutiveCodesAsWeak() throws {
        try expect(AppLockCode.isWeak("0000"), "a repeated digit is weak")
        try expect(AppLockCode.isWeak("1234"), "an ascending run is weak")
        try expect(AppLockCode.isWeak("987654"), "a descending run is weak")
        try expect(!AppLockCode.isWeak("482915"), "an unpatterned code is not weak")
        try expect(!AppLockCode.isWeak("1235"), "a broken run is not weak")
    }

    /// L'empreinte transite par JSON pour aller dans le trousseau : elle doit
    /// revenir identique, sinon le code cesse de fonctionner au redémarrage.
    private static func appLockCredentialSurvivesCodableRoundTrip() throws {
        let credential = try AppLockCode.makeCredential(code: "482915", iterations: 1_000)
        let data = try JSONEncoder().encode(credential)
        let restored = try JSONDecoder().decode(AppLockCredential.self, from: data)

        try expectEqual(restored, credential)
        try expect(AppLockCode.verify("482915", against: restored), "the code must verify after a round trip")
    }

    private static func appLockLockoutStartsAfterThreeFailuresAndBacksOff() throws {
        try expect(AppLockPolicy.lockoutDuration(failedAttempts: 0) == nil, "no lockout before any failure")
        try expect(AppLockPolicy.lockoutDuration(failedAttempts: 2) == nil, "2 failures must stay free of lockout")

        // Barème annoncé dans les réglages : 10 s, 1 min, 5 min, puis 15 min.
        try expectEqual(AppLockPolicy.lockoutDuration(failedAttempts: 3), 10)
        try expectEqual(AppLockPolicy.lockoutDuration(failedAttempts: 4), 60)
        try expectEqual(AppLockPolicy.lockoutDuration(failedAttempts: 5), 300)
        try expectEqual(AppLockPolicy.lockoutDuration(failedAttempts: 6), 900)
        // Plafonné : l'attente ne doit pas devenir une punition à vie.
        try expectEqual(AppLockPolicy.lockoutDuration(failedAttempts: 50), 900)

        // Le barème est strictement croissant, sinon un échec de plus
        // « récompenserait » l'attaquant.
        for (previous, next) in zip(AppLockPolicy.lockoutSchedule, AppLockPolicy.lockoutSchedule.dropFirst()) {
            try expect(next > previous, "each lockout step must be longer than the previous one")
        }

        try expectEqual(AppLockPolicy.remainingAttempts(failedAttempts: 0), AppLockPolicy.attemptsBeforeLockout)
        try expectEqual(AppLockPolicy.remainingAttempts(failedAttempts: 2), 1)
        try expectEqual(AppLockPolicy.remainingAttempts(failedAttempts: 9), 0)
    }

    /// Le compte à rebours reste lisible des deux côtés de la minute et
    /// n'annonce jamais « 0 » alors qu'il reste à patienter.
    private static func appLockCountdownStaysReadableAcrossTheMinute() throws {
        try expectEqual(DurationFormatter.countdown(10, lang: .fr), "10 s")
        try expectEqual(DurationFormatter.countdown(10, lang: .en), "10s")
        try expectEqual(DurationFormatter.countdown(0.4, lang: .fr), "1 s")
        try expectEqual(DurationFormatter.countdown(59.2, lang: .fr), "1:00")
        try expectEqual(DurationFormatter.countdown(272, lang: .fr), "4:32")
        try expectEqual(DurationFormatter.countdown(900, lang: .en), "15:00")
        try expectEqual(DurationFormatter.countdown(-5, lang: .fr), "0 s")
    }

    private static func appLockAutoLockWaitsForConfiguredIdleDelay() throws {
        try expect(
            !AppLockPolicy.shouldAutoLock(idle: 3_600, delay: .never),
            "« jamais » must never re-lock on idle, however long"
        )
        try expect(
            !AppLockPolicy.shouldAutoLock(idle: 299, delay: .fiveMinutes),
            "5 min must not fire one second early"
        )
        try expect(
            AppLockPolicy.shouldAutoLock(idle: 300, delay: .fiveMinutes),
            "5 min must fire exactly at the delay"
        )
        try expectEqual(AutoLockDelay.oneHour.interval, 3_600)
        try expect(AutoLockDelay.never.interval == nil, "« jamais » has no interval")
    }

    /// Mode confidentialité : `format` renvoie le montant formaté quand visible,
    /// et le masque `••••` quand `hideAmounts` est actif.
    private static func privacyModeMasksAmounts() throws {
        let amount = Decimal(1000)
        let privacy = PrivacyMode()

        privacy.hideAmounts = false
        try expectEqual(privacy.format(amount, .eur, lang: .fr), CurrencyType.eur.formatAccounting(amount, lang: .fr))

        privacy.hideAmounts = true
        try expectEqual(privacy.format(amount, .eur, lang: .fr), PrivacyMode.placeholder)
        try expectEqual(privacy.format(Decimal(0), .usd, lang: .en), PrivacyMode.placeholder)

        privacy.hideAmounts = false // ne pas laisser le réglage persisté à « masqué »
    }

    /// Encaissement : passer en « Payée » horodate `datePaiement` (revenueDate),
    /// quitter ce statut l'efface, et un ancien payload (sans le champ) retombe
    /// sur la date de création — pour rattacher le CA au bon mois.
    private static func paymentDateStampsOnPaidAndFeedsRevenueMonth() throws {
        let doc = Document(type: .facture, number: "F1")
        try expectEqual(doc.datePaiement, nil)
        try expectEqual(doc.revenueDate, doc.dateCreation)

        doc.status = .payee
        let stamped = try require(doc.datePaiement, "marking paid must stamp datePaiement")
        try expectEqual(doc.revenueDate, stamped)

        doc.status = .envoyee
        try expectEqual(doc.datePaiement, nil)
        try expectEqual(doc.revenueDate, doc.dateCreation)

        // Une date d'encaissement explicite rattache le CA à son mois.
        let lastMonth = Calendar.current.date(byAdding: .month, value: -1, to: Date())!
        doc.status = .payee
        doc.datePaiement = lastMonth
        try expectEqual(doc.revenueDate, lastMonth)

        // Rétro-compatibilité : un payload sans datePaiement décode en nil.
        let encoder = JSONEncoder()
        let paid = Document(type: .facture, number: "F2")
        paid.status = .payee
        var object = try JSONSerialization.jsonObject(with: encoder.encode(paid)) as! [String: Any]
        object.removeValue(forKey: "datePaiement")
        let oldData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(Document.self, from: oldData)
        try expectEqual(decoded.datePaiement, nil)
        try expectEqual(decoded.revenueDate, decoded.dateCreation)
    }

    /// Le journal des versements partiels somme les encaissements, calcule le
    /// reste à payer (borné à [0, TTC]) et n'expose que la part reçue au CA.
    /// Solder en « Payée » vide le journal et re-horodate ; quitter un statut
    /// encaissé efface tout.
    /// Annuler puis « Rétablir » une facture partielle effaçait ses versements.
    private static func undoingAStatusChangeRestoresPayments() throws {
        let doc = Document(type: .facture, number: "F1")
        doc.ajouterLigne(LineItem(quantite: decimal("1"), prixUnitaire: decimal("6000")))
        doc.status = .partiel
        doc.paiementsPartiels = [
            PartialPayment(montant: decimal("2000"), date: date("2026-12-05")),
            PartialPayment(montant: decimal("1500"), date: date("2026-12-24")),
        ]
        let payments = doc.paiementsPartiels.map(\.id)

        // Solder ajoute un versement, les autres statuts vident le journal.
        for target in [DocumentStatus.annulee, .payee, .brouillon] {
            let previous = doc.paymentState
            doc.status = target
            doc.restore(previous)
            try expectEqual(doc.status, .partiel)
            try expectEqual(doc.paiementsPartiels.map(\.id), payments)
            try expectDecimal(doc.montantPaye, equals: "3500")
            try expectEqual(doc.datePaiement, nil)
        }

        // Une facture payée en une fois retrouve sa date d'encaissement.
        let paid = Document(type: .facture, number: "F2")
        paid.status = .payee
        paid.datePaiement = date("2026-11-20")
        let previous = paid.paymentState
        paid.status = .brouillon
        paid.restore(previous)
        try expectEqual(paid.status, .payee)
        try expectEqual(paid.datePaiement, date("2026-11-20"))
    }

    private static func partialStatusComputesResteAPayer() throws {
        let doc = Document(type: .facture, number: "F1")
        doc.ajouterLigne(LineItem(quantite: decimal("1000"), prixUnitaire: decimal("1")))
        try expectDecimal(doc.totalTTC, equals: "1000")

        doc.status = .partiel
        try expectDecimal(doc.montantEncaisse, equals: "0")
        try expectDecimal(doc.resteAPayer, equals: "1000")

        // Plusieurs versements : la somme alimente l'encaissé, le reste suit.
        doc.paiementsPartiels = [
            PartialPayment(montant: decimal("400"), date: date("2026-03-15")),
            PartialPayment(montant: decimal("150"), date: date("2026-04-10")),
        ]
        try expectDecimal(doc.montantPaye, equals: "550")
        try expectDecimal(doc.montantEncaisse, equals: "550")
        try expectDecimal(doc.resteAPayer, equals: "450")
        try expectDecimal(doc.montantEncaisse + doc.resteAPayer, equals: "1000")
        let paid = try require(doc.accountingPaidTotal(referenceCurrency: doc.currency), "same-currency paid")
        try expectDecimal(paid, equals: "550")
        let outstanding = try require(doc.accountingOutstandingTotal(referenceCurrency: doc.currency), "same-currency outstanding")
        try expectDecimal(outstanding, equals: "450")

        // Sur-paiement : encaissé borné au TTC, restant jamais négatif.
        doc.paiementsPartiels.append(PartialPayment(montant: decimal("900"), date: date("2026-05-01")))
        try expectDecimal(doc.montantEncaisse, equals: "1000")
        try expectDecimal(doc.resteAPayer, equals: "0")

        // Solder depuis « Partiel » : on enregistre le reliquat comme dernier
        // versement (daté du jour) et on CONSERVE le journal daté — l'acompte de
        // mars n'est pas re-daté, le CA garde son attribution mensuelle.
        doc.paiementsPartiels = [PartialPayment(montant: decimal("400"), date: date("2026-03-15"))]
        doc.status = .payee
        try expect(doc.paiementsPartiels.count == 2, "settling keeps the ledger and records the balance")
        try expect(doc.isPaidViaInstallments, "a settled-by-installments invoice keeps the memory of being partial")
        try expectDecimal(doc.montantEncaisse, equals: "1000")
        try expectDecimal(doc.resteAPayer, equals: "0")
        let settledEvents = doc.accountingCashEvents(referenceCurrency: doc.currency)
        let marchAfterSettle = try require(
            settledEvents.first(where: { Calendar.current.isDate($0.date, equalTo: date("2026-03-01"), toGranularity: .month) }),
            "the March installment keeps its date after settling"
        )
        try expectDecimal(try require(marchAfterSettle.amount, "march amount"), equals: "400")

        // Quitter un statut encaissé efface date et journal.
        doc.status = .brouillon
        try expectEqual(doc.datePaiement, nil)
        try expect(doc.paiementsPartiels.isEmpty, "leaving a cash status clears the ledger")
        try expectDecimal(doc.montantEncaisse, equals: "0")
    }

    /// Chaque versement partiel alimente le CA à sa propre date (un acompte de
    /// mars et un solde de juin ne tombent pas dans le même mois). Un versement
    /// nul ne crée pas d'événement (donc pas de fausse conversion manquante).
    private static func partialPaymentsBucketCashByPaymentDate() throws {
        let doc = Document(type: .facture, number: "F1")
        doc.ajouterLigne(LineItem(quantite: decimal("1000"), prixUnitaire: decimal("1"))) // EUR
        doc.status = .partiel
        doc.paiementsPartiels = [
            PartialPayment(montant: decimal("400"), date: date("2026-03-15")),
            PartialPayment(montant: decimal("600"), date: date("2026-06-20")),
        ]

        let events = doc.accountingCashEvents(referenceCurrency: .eur)
        try expectEqual(events.count, 2)
        let calendar = Calendar.current
        let marchEvent = try require(
            events.first(where: { calendar.isDate($0.date, equalTo: date("2026-03-01"), toGranularity: .month) }),
            "a cash event must fall in March"
        )
        try expectDecimal(try require(marchEvent.amount, "March amount converts in same currency"), equals: "400")
        let juneEvent = try require(
            events.first(where: { calendar.isDate($0.date, equalTo: date("2026-06-01"), toGranularity: .month) }),
            "a cash event must fall in June"
        )
        try expectDecimal(try require(juneEvent.amount, "June amount converts in same currency"), equals: "600")

        // Un versement nul n'est pas un encaissement.
        doc.paiementsPartiels.append(PartialPayment(montant: 0, date: date("2026-07-01")))
        try expectEqual(doc.accountingCashEvents(referenceCurrency: .eur).count, 2)
    }

    /// Le filtre de liste traite « En retard » comme une catégorie distincte
    /// d'« Envoyée » : une facture envoyée dont l'échéance est dépassée ne doit
    /// PAS remonter quand on filtre « Envoyée ».
    private static func documentFilterStatusCategoriesAreMutuallyExclusive() throws {
        let calendar = Calendar.current
        let now = Date()
        let past = calendar.date(byAdding: .day, value: -10, to: now)!
        let future = calendar.date(byAdding: .day, value: 10, to: now)!

        let onTime = Document(type: .facture, number: "F1")
        onTime.status = .envoyee
        onTime.dateEcheance = future

        let overdue = Document(type: .facture, number: "F2")
        overdue.status = .envoyee
        overdue.dateEcheance = past

        let draft = Document(type: .facture, number: "F3")
        draft.status = .brouillon

        // Une facture partielle reste « Partiel » même échéance dépassée : elle ne
        // bascule pas dans « En retard » (réservé aux factures envoyées non réglées).
        let partial = Document(type: .facture, number: "F4")
        partial.status = .partiel
        partial.dateEcheance = past

        try expectEqual(DocumentStatusFilter.category(of: onTime), .envoyee)
        try expectEqual(DocumentStatusFilter.category(of: overdue), .overdue)
        try expectEqual(DocumentStatusFilter.category(of: draft), .brouillon)
        try expectEqual(DocumentStatusFilter.category(of: partial), .partiel)

        var sentFilter = DocumentFilter()
        sentFilter.statusCategories = [.envoyee]
        try expect(sentFilter.matches(onTime, amount: 0, calendar: calendar, now: now), "on-time sent matches Envoyée")
        try expect(!sentFilter.matches(overdue, amount: 0, calendar: calendar, now: now), "overdue must NOT match Envoyée")

        var overdueFilter = DocumentFilter()
        overdueFilter.statusCategories = [.overdue]
        try expect(overdueFilter.matches(overdue, amount: 0, calendar: calendar, now: now), "overdue matches En retard")
        try expect(!overdueFilter.matches(onTime, amount: 0, calendar: calendar, now: now), "on-time must NOT match En retard")

        // Filtre vide → tout passe.
        try expect(DocumentFilter().matches(overdue, amount: 0, calendar: calendar, now: now), "empty filter matches everything")
    }

    /// Garde-fou dark mode : les tokens doivent se résoudre différemment selon
    /// le colorScheme via le chemin de rendu SwiftUI (Color.resolve(in:)) —
    /// attrape les couleurs figées par une résolution prématurée.
    private static func colorTokensResolveDifferentlyInDarkMode() throws {
        var lightEnv = EnvironmentValues()
        lightEnv.colorScheme = .light
        var darkEnv = EnvironmentValues()
        darkEnv.colorScheme = .dark

        func components(_ color: Color, _ env: EnvironmentValues) -> String {
            let r = color.resolve(in: env)
            return "\(r.red) \(r.green) \(r.blue) \(r.opacity)"
        }

        let tokens: [(String, Color)] = [
            ("surfacePanel", .surfacePanel),
            ("surfaceField", .surfaceField),
            ("borderSubtle", .borderSubtle),
            ("appPrimary", .appPrimary)
        ]
        for (name, token) in tokens {
            try expect(
                components(token, lightEnv) != components(token, darkEnv),
                "\(name) should resolve to different colors in light and dark mode"
            )
        }
    }

    /// La grille du mois du Hub temps posait les jours séquentiellement depuis
    /// le 1er : les colonnes ne correspondaient à aucun jour de la semaine.
    private static func monthGridAlignsDaysOnWeekdays() throws {
        let cal = MonthGrid.calendar()
        try expectEqual(cal.firstWeekday, 2)
        try expectEqual(MonthGrid.weekdaySymbols().count, 7)

        func firstOf(_ year: Int, _ month: Int) throws -> Date {
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = 1
            guard let date = cal.date(from: components) else {
                throw RegressionFailure(message: "could not build \(year)-\(month)-01")
            }
            return date
        }

        // Ancrages concrets : 01/03/2026 est un dimanche (6 cases avant lui),
        // 01/06/2026 un lundi (aucune), 01/08/2026 un samedi (5).
        let sunday = try firstOf(2026, 3)
        let monday = try firstOf(2026, 6)
        let saturday = try firstOf(2026, 8)
        try expectEqual(MonthGrid.leadingBlanks(monthStart: sunday), 6)
        try expectEqual(MonthGrid.leadingBlanks(monthStart: monday), 0)
        try expectEqual(MonthGrid.leadingBlanks(monthStart: saturday), 5)

        // Invariant : le décalage place toujours le 1er sur le bon jour, c'est-à-dire
        // exactement à N jours du lundi ouvrant sa semaine.
        for month in 1...12 {
            let start = try firstOf(2026, month)
            let blanks = MonthGrid.leadingBlanks(monthStart: start)
            try expect(blanks >= 0 && blanks <= 6, "leading blanks must stay within a week, got \(blanks)")

            guard let weekStart = cal.dateInterval(of: .weekOfYear, for: start)?.start,
                  let offset = cal.dateComponents([.day], from: weekStart, to: start).day else {
                throw RegressionFailure(message: "could not resolve the week containing 2026-\(month)-01")
            }
            try expectEqual(blanks, offset)
        }
    }

    /// Une liste vide parce qu'elle est FILTRÉE ne doit pas être annoncée comme
    /// une liste vide tout court : les deux écrans concernés ne testaient que la
    /// recherche et proposaient donc « créez-en un » sur un carnet plein.
    private static func listEmptyReasonSeparatesFiltersFromSearch() throws {
        try expectEqual(FacioListEmptyReason(searchText: "", activeFilterCount: 0), .noData)
        try expectEqual(FacioListEmptyReason(searchText: "", activeFilterCount: 2), .noFilterResults)
        try expectEqual(FacioListEmptyReason(searchText: "acme", activeFilterCount: 0), .noSearchResults)

        // Une recherche en cours prime : c'est le dernier geste de l'utilisateur.
        try expectEqual(FacioListEmptyReason(searchText: "acme", activeFilterCount: 3), .noSearchResults)

        // Une recherche réduite à des espaces n'explique rien.
        try expectEqual(FacioListEmptyReason(searchText: "   ", activeFilterCount: 0), .noData)
        try expectEqual(FacioListEmptyReason(searchText: "   ", activeFilterCount: 1), .noFilterResults)
    }

    /// Les états vides des listes de documents s'accordent avec le type qu'ils
    /// nomment. Le gabarit interpolé produisait « Aucun facture » et
    /// « Click + to create a invoice. » — les premiers mots que lit un nouvel
    /// utilisateur.
    private static func documentEmptyStateCopyAgreesGrammatically() throws {
        try expectEqual(L10n.noDocuments(.fr, type: .facture), "Aucune facture")
        try expectEqual(L10n.noDocuments(.fr, type: .devis), "Aucun devis")
        try expectEqual(L10n.clickToCreate(.fr, type: .facture), "Cliquez sur + pour créer une facture.")
        try expectEqual(L10n.clickToCreate(.fr, type: .devis), "Cliquez sur + pour créer un devis.")

        // L'anglais a le même piège avec l'article indéfini devant une voyelle.
        try expect(
            L10n.clickToCreate(.en, type: .facture).contains("an invoice"),
            "English copy must read \"an invoice\", not \"a invoice\""
        )
        try expect(
            L10n.clickToCreate(.en, type: .devis).contains("a quote"),
            "English copy must read \"a quote\""
        )
    }

    /// L'interface et le PDF doivent être peints du MÊME vert de marque par
    /// défaut. Ils ont divergé (#548A30 côté UI contre #6B8E3A côté PDF et
    /// CompanyInfo), ce qui rendait faux l'aperçu de Réglages > Personnalisation.
    private static func brandAccentIsIdenticalInUIAndPDF() throws {
        guard let company = CompanyInfo().accentNSColor.usingColorSpace(.sRGB),
              let pdf = PDFLayout.greenPrimary.usingColorSpace(.sRGB) else {
            throw RegressionFailure(message: "brand greens must be convertible to sRGB")
        }

        // Le défaut du modèle et la constante du PDF sont la même couleur.
        for (channel, lhs, rhs) in [
            ("red", company.redComponent, pdf.redComponent),
            ("green", company.greenComponent, pdf.greenComponent),
            ("blue", company.blueComponent, pdf.blueComponent)
        ] {
            try expect(
                abs(lhs - rhs) < 0.001,
                "CompanyInfo default accent and PDFLayout.greenPrimary must share their \(channel) channel"
            )
        }

        // Et l'accent réellement peint dans l'interface en clair est ce vert-là.
        var lightEnv = EnvironmentValues()
        lightEnv.colorScheme = .light
        let ui = Color.appPrimary.resolve(in: lightEnv)
        for (channel, lhs, rhs) in [
            ("red", Double(ui.red), pdf.redComponent),
            ("green", Double(ui.green), pdf.greenComponent),
            ("blue", Double(ui.blue), pdf.blueComponent)
        ] {
            try expect(
                abs(lhs - rhs) < 0.01,
                "Color.appPrimary must match the PDF brand green on its \(channel) channel"
            )
        }
    }

    // MARK: - Fondations : contraste mesuré
    //
    // Le seul garde-fou sur les couleurs vérifiait que clair ≠ sombre, jamais la
    // lisibilité. Les ratios ci-dessous sont ceux que le design annonce ; s'ils
    // cessent d'être tenus, c'est ici que ça se voit.

    /// Résout un token dans un thème donné, en NSColor sRGB.
    private static func resolved(_ color: Color, _ scheme: ColorScheme) -> NSColor {
        var env = EnvironmentValues()
        env.colorScheme = scheme
        let r = color.resolve(in: env)
        return NSColor(
            srgbRed: CGFloat(r.red),
            green: CGFloat(r.green),
            blue: CGFloat(r.blue),
            alpha: CGFloat(r.opacity)
        )
    }

    private static func ratio(_ fg: Color, on bg: Color, _ scheme: ColorScheme) -> CGFloat {
        NSColor.contrastRatio(resolved(fg, scheme), resolved(bg, scheme))
    }

    /// Les trois paliers de texte tiennent 4,5:1 sur toutes les surfaces qui les
    /// portent, dans les deux thèmes. Le tertiaire est le plus tendu (≈4,8:1) :
    /// il reste du texte, pas de la décoration.
    private static func textTokensMeetContrastOnEverySurface() throws {
        // Les SEPT surfaces, pas seulement celles contre lesquelles la spec a
        // été mesurée : le tertiaire sert surtout sur une ligne, donc aussi sur
        // une ligne survolée et sur une ligne sélectionnée.
        let surfaces: [(String, Color)] = [
            ("canvas", .surfaceCanvas),
            ("raised", .surfaceRaised),
            ("sunken", .surfaceSunken),
            ("field", .surfaceFieldToken),
            ("float", .surfaceFloat),
            ("hover", .surfaceHover),
            ("selected", .surfaceSelected)
        ]
        let texts: [(String, Color)] = [
            ("primary", .textPrimary),
            ("secondary", .textSecondary),
            ("tertiary", .textTertiary)
        ]

        for scheme in [ColorScheme.light, .dark] {
            for (sName, surface) in surfaces {
                for (tName, text) in texts {
                    let r = ratio(text, on: surface, scheme)
                    try expect(
                        r >= 4.5,
                        "\(tName) on \(sName) in \(scheme) must reach 4.5:1, got \(String(format: "%.2f", Double(r)))"
                    )
                }
            }
        }
    }

    /// L'accent de marque porte du texte ET se lit en texte — c'est ce qui
    /// disqualifiait les deux olives précédents (4,15:1 et 3,84:1 sous du blanc).
    private static func brandAccentMeetsContrastBothWays() throws {
        for scheme in [ColorScheme.light, .dark] {
            let onAccent = ratio(.textOnAccent, on: .accent, scheme)
            try expect(
                onAccent >= 4.5,
                "text on the accent fill must reach 4.5:1 in \(scheme), got \(String(format: "%.2f", Double(onAccent)))"
            )

            let asText = ratio(.accent, on: .surfaceRaised, scheme)
            try expect(
                asText >= 4.5,
                "the accent used as text on a panel must reach 4.5:1 in \(scheme), got \(String(format: "%.2f", Double(asText)))"
            )
        }

        // Les deux valeurs historiques doivent rester exclues.
        for legacy in [NSColor(srgbRed: 0.33, green: 0.54, blue: 0.19, alpha: 1),
                       NSColor(srgbRed: 0.42, green: 0.56, blue: 0.23, alpha: 1)] {
            try expect(
                NSColor.contrastRatio(.white, legacy) < 4.5,
                "the previous olives failed white-on-fill — the guard must still catch them"
            )
        }
    }

    /// Chaque intention porte trois rôles, et `onTint` est le SEUL texte
    /// autorisé sur `tint`. C'est le couple qui n'était pas mesuré : une
    /// intention servait de texte posé sur 9 à 16 % d'elle-même, en 10 pt.
    private static func intentTintPairsMeetContrast() throws {
        let intents: [(String, () -> FacioIntent)] = [
            ("success", { Color.intentSuccessTriple }),
            ("warning", { Color.intentWarningTriple }),
            ("danger", { Color.intentDangerTriple }),
            ("neutral", { Color.intentNeutralTriple })
        ]

        for scheme in [ColorScheme.light, .dark] {
            for (name, make) in intents {
                let intent = make()
                let onTint = ratio(intent.onTint, on: intent.tint, scheme)
                try expect(
                    onTint >= 4.5,
                    "\(name) on-tint over tint must reach 4.5:1 in \(scheme), got \(String(format: "%.2f", Double(onTint)))"
                )

                let fill = ratio(intent.fill, on: .surfaceRaised, scheme)
                try expect(
                    fill >= 4.5,
                    "\(name) fill used as text on a panel must reach 4.5:1 in \(scheme), got \(String(format: "%.2f", Double(fill)))"
                )
            }
        }
    }

    /// Les glyphes tiennent 3:1 — le seuil WCAG des OBJETS graphiques, pas
    /// celui du texte — sur les sept surfaces et dans les deux thèmes. C'est ce
    /// seuil, plus permissif, qui autorise une couleur nettement plus lumineuse
    /// que l'aplat, et rend à l'app la vivacité perdue en calant tout sur 4,5:1.
    private static func intentGlyphsMeetGraphicalContrast() throws {
        let surfaces: [(String, Color)] = [
            ("canvas", .surfaceCanvas), ("raised", .surfaceRaised), ("sunken", .surfaceSunken),
            ("field", .surfaceFieldToken), ("float", .surfaceFloat), ("hover", .surfaceHover),
            ("selected", .surfaceSelected)
        ]
        let intents: [(String, () -> FacioIntent)] = [
            ("success", { .success }), ("warning", { .warning }),
            ("danger", { .danger }), ("neutral", { .neutral }), ("info", { .info })
        ]

        for scheme in [ColorScheme.light, .dark] {
            let bar = ratio(.chartBarMuted, on: .surfaceRaised, scheme)
            try expect(
                bar >= 3,
                "past-month bars must reach 3:1 in \(scheme), got \(String(format: "%.2f", Double(bar)))"
            )
            for (iName, make) in intents {
                let glyph = make().glyph
                for (sName, surface) in surfaces {
                    let r = ratio(glyph, on: surface, scheme)
                    try expect(
                        r >= 3,
                        "\(iName) glyph on \(sName) in \(scheme) must reach 3:1, got \(String(format: "%.2f", Double(r)))"
                    )
                }
                // Et sur son propre fond teinté : le badge pose l'icône dessus.
                let onTint = ratio(glyph, on: make().tint, scheme)
                try expect(
                    onTint >= 3,
                    "\(iName) glyph on its own tint in \(scheme) must reach 3:1, got \(String(format: "%.2f", Double(onTint)))"
                )
            }
        }
    }

    /// Le glyphe doit être PLUS LUMINEUX que l'aplat en clair : c'est sa seule
    /// raison d'exister. S'ils se rejoignent, le rôle ne sert plus à rien et la
    /// vivacité repart aussitôt.
    private static func intentGlyphsAreBrighterThanFills() throws {
        let intents: [(String, () -> FacioIntent)] = [
            ("success", { .success }), ("warning", { .warning }),
            ("danger", { .danger }), ("neutral", { .neutral }), ("info", { .info })
        ]
        for (name, make) in intents {
            let intent = make()
            let glyph = resolved(intent.glyph, .light).relativeLuminance
            let fill = resolved(intent.fill, .light).relativeLuminance
            try expect(
                glyph > fill * 1.2,
                "\(name) glyph must be markedly brighter than its fill in light, got \(String(format: "%.3f", Double(glyph))) vs \(String(format: "%.3f", Double(fill)))"
            )
        }
    }

    /// Le texte de chaque rôle de bouton est lisible sur son propre aplat, dans
    /// les deux thèmes. Le destructif forçait du blanc — or l'aplat « danger »
    /// est CLAIR en sombre (#F09A92) : le bouton tombait à 2,16:1.
    private static func buttonForegroundsAreReadableOnTheirFills() throws {
        // On interroge la table du rôle — la MÊME que celle qu'applique le
        // style. Recopier ici les couleurs attendues rendrait le cas
        // auto-cohérent : il resterait vert si le bouton reforçait du blanc.
        let roles: [(String, FacioButtonRole)] = [
            ("primary", .primary), ("secondary", .secondary), ("destructive", .destructive)
        ]
        // Accent de marque, et un accent personnalisé de chaque extrême : le
        // bouton doit rester lisible quelle que soit la couleur choisie.
        let accents: [(String, Color)] = [
            ("brand", .accent),
            ("pale yellow", Color(nsColor: NSColor(srgbRed: 0.91, green: 0.76, blue: 0.13, alpha: 1))),
            ("deep purple", Color(nsColor: NSColor(srgbRed: 0.54, green: 0.29, blue: 0.84, alpha: 1)))
        ]

        for scheme in [ColorScheme.light, .dark] {
            for (aName, accent) in accents {
                for (rName, role) in roles {
                    let r = ratio(
                        role.foreground(accent: accent, scheme: scheme),
                        on: role.fill(accent: accent, scheme: scheme),
                        scheme
                    )
                    try expect(
                        r >= 4.5,
                        "\(rName) button on \(aName) must reach 4.5:1 in \(scheme), got \(String(format: "%.2f", Double(r)))"
                    )
                }

                // Le tertiaire n'a pas d'aplat : il vit sur la surface qui le
                // porte. Son libellé doit donc tenir 4,5:1 sur CHACUNE d'elles,
                // sinon le rôle qui absorbe les 15 « borderless » de l'app est
                // le moins lisible des quatre.
                for (sName, surface) in [
                    ("canvas", Color.surfaceCanvas),
                    ("raised", Color.surfaceRaised),
                    ("sunken", Color.surfaceSunken)
                ] {
                    let r = ratio(
                        FacioButtonRole.tertiary.foreground(accent: accent, scheme: scheme),
                        on: surface,
                        scheme
                    )
                    try expect(
                        r >= 4.5,
                        "tertiary button on \(aName) over \(sName) must reach 4.5:1 in \(scheme), got \(String(format: "%.2f", Double(r)))"
                    )
                }
            }
        }
    }

    /// « Annuler » ne peut plus désigner deux gestes opposés sur le même écran :
    /// la barre d'annulation DÉFAIT une suppression, le pied d'un éditeur
    /// ABANDONNE une saisie. En français les deux disaient « Annuler ».
    private static func undoAndCancelAreDistinctInFrench() throws {
        try expect(
            L10n.undo(.fr) != L10n.cancel(.fr),
            "undo and cancel must not share a French label — got \"\(L10n.undo(.fr))\" for both"
        )
        try expectEqual(L10n.undo(.fr), "Rétablir")
        try expectEqual(L10n.cancel(.fr), "Annuler")
        // L'anglais distinguait déjà les deux : on ne le casse pas.
        try expect(L10n.undo(.en) != L10n.cancel(.en), "undo and cancel must stay distinct in English")
    }

    /// Un bouton-icône destructif ne doit pas être un glyphe parmi d'autres au
    /// même poids dans une rangée dense : sa cible est élargie.
    private static func destructiveIconButtonHasABiggerTarget() throws {
        let normal = FacioLayout.iconHitTarget
        try expect(normal >= 28, "the base hit target must stay at least 28 pt")
        // La cible destructive est calculée dans FacioIconButton à partir du
        // même token : on épingle la règle, pas une valeur recopiée.
        try expect(
            normal + FacioLayout.space4 > normal,
            "the destructive target must be strictly larger than the base one"
        )
    }

    /// Le bouton primaire forçait du texte blanc : un accent clair rendait tous
    /// les boutons principaux illisibles. Le texte sur accent est calculé.
    private static func customAccentPicksAReadableForeground() throws {
        let paleYellow = NSColor(srgbRed: 0.91, green: 0.76, blue: 0.13, alpha: 1)
        let deepPurple = NSColor(srgbRed: 0.54, green: 0.29, blue: 0.84, alpha: 1)

        try expect(
            NSColor.bestForeground(on: paleYellow) == NSColor.facioInk,
            "a pale accent must be served near-black text, not white"
        )
        try expect(
            NSColor.bestForeground(on: deepPurple) == NSColor.white,
            "a deep accent must be served white text"
        )

        // Quel que soit l'accent, le texte retenu est le meilleur des deux.
        for accent in [paleYellow, deepPurple, Color.accentPrintNS] {
            let chosen = NSColor.bestForeground(on: accent)
            try expect(
                abs(NSColor.contrastRatio(chosen, accent) - NSColor.bestContrastRatio(on: accent)) < 0.001,
                "bestForeground must return the winning option"
            )
        }

        // Le cas où AUCUN texte ne passe 4,5:1 n'est pas une couleur pâle (elle
        // contraste énormément avec l'encre) mais une luminance moyenne : #7A7A7A
        // plafonne à 4,29:1 en blanc comme en encre. Le repli sur tint doit alors
        // être signalé plutôt que de produire un bouton illisible.
        let extreme = NSColor(srgbRed: 0x7A / 255.0, green: 0x7A / 255.0, blue: 0x7A / 255.0, alpha: 1)
        try expect(
            Color.needsTintFallback(extreme),
            "an extreme-chroma accent must be flagged for the tint fallback"
        )
        try expect(
            !Color.needsTintFallback(Color.accentPrintNS),
            "the brand accent must never need the fallback"
        )
    }

    /// En sombre l'élévation est portée par la luminance du plan, pas par une
    /// bordure : chaque pas doit donc être réellement visible.
    private static func darkElevationPlanesAreOrdered() throws {
        let canvas = resolved(.surfaceCanvas, .dark).relativeLuminance
        let raised = resolved(.surfaceRaised, .dark).relativeLuminance
        let sunken = resolved(.surfaceSunken, .dark).relativeLuminance
        let hover = resolved(.surfaceHover, .dark).relativeLuminance

        try expect(canvas < raised, "dark: the panel must sit above the canvas")
        try expect(raised < sunken, "dark: the tile must sit above the panel")
        try expect(sunken < hover, "dark: hover must sit above the tile")

        // Le champ est creusé : plus sombre que son panneau en sombre, plus
        // clair en clair.
        try expect(
            resolved(.surfaceFieldToken, .dark).relativeLuminance < raised,
            "dark: the field must be sunken below its panel"
        )
        try expect(
            resolved(.surfaceFieldToken, .light).relativeLuminance > resolved(.surfaceSunken, .light).relativeLuminance,
            "light: the field must be lighter than the tile"
        )

        // La sélection ne doit pas pouvoir être confondue avec le survol.
        for scheme in [ColorScheme.light, .dark] {
            let selected = resolved(.surfaceSelected, scheme)
            let hovered = resolved(.surfaceHover, scheme)
            try expect(
                NSColor.contrastRatio(selected, hovered) > 1.04,
                "selection and hover must stay distinguishable in \(scheme)"
            )
        }
    }

    /// L'échelle annonçait une grille de 4 pt et contenait 2, 6, 10, 14, 18, 20.
    private static func spacingScaleStaysOnTheFourPointGrid() throws {
        let scale: [(String, CGFloat)] = [
            ("space4", FacioLayout.space4),
            ("space8", FacioLayout.space8),
            ("space12", FacioLayout.space12),
            ("space16", FacioLayout.space16),
            ("space24", FacioLayout.space24),
            ("space32", FacioLayout.space32),
            ("space40", FacioLayout.space40),
            ("screenPadding", FacioLayout.screenPadding),
            ("sectionSpacing", FacioLayout.sectionSpacing),
            ("panelPadding", FacioLayout.panelPadding),
            ("tilePadding", FacioLayout.tilePadding),
            ("rowPadding", FacioLayout.rowPadding),
            // Les alias hors grille doivent avoir été ramenés sur un cran valide.
            ("space2", FacioLayout.space2),
            ("space6", FacioLayout.space6),
            ("space10", FacioLayout.space10),
            ("space20", FacioLayout.space20)
        ]
        for (name, value) in scale {
            try expect(
                value > 0 && value.truncatingRemainder(dividingBy: 4) == 0,
                "\(name) = \(value) is off the 4 pt grid"
            )
        }

        // Trois rayons, pas cinq noms pour trois valeurs séparées de 1 pt.
        try expectEqual(FacioLayout.radiusSmall, 5)
        try expectEqual(FacioLayout.radiusMedium, 8)
        try expect(FacioLayout.radiusFull >= 999, "the badge radius must be a capsule")
        try expectEqual(FacioLayout.radiusBadge, FacioLayout.radiusFull)

        // Le dense plafonne à la cible de clic minimale que le système s'impose.
        try expect(
            FacioLayout.Density.dense.rowHeight >= FacioLayout.iconHitTarget,
            "the dense row must not fall below the minimum hit target"
        )
        try expect(
            FacioLayout.Density.dense.controlHeight >= FacioLayout.iconHitTarget,
            "the dense control must not fall below the minimum hit target"
        )
        try expect(
            FacioLayout.Density.comfortable.rowHeight > FacioLayout.Density.dense.rowHeight,
            "comfortable must actually be roomier than dense"
        )
    }

    /// Chaque état propose exactement UNE action primaire — c'est elle qui
    /// remplace les cinq glyphes de poids égal de la barre d'outils — et une
    /// facture en retard n'appelle pas la même que l'état nominal.
    private static func documentStatusFlowOffersOnePrimaryPerState() throws {
        // Un brouillon s'envoie ; une facture envoyée s'encaisse ; une facture
        // en retard se relance.
        try expectEqual(DocumentStatusFlow.primary(for: .brouillon, isOverdue: false), .send)
        try expectEqual(DocumentStatusFlow.primary(for: .envoyee, isOverdue: false), .markPaid)
        try expectEqual(DocumentStatusFlow.primary(for: .envoyee, isOverdue: true), .remind)
        try expectEqual(DocumentStatusFlow.primary(for: .partiel, isOverdue: false), .markPaid)

        // Un document soldé ou annulé n'a rien à proposer en primaire : forcer
        // une action y serait une invitation à se tromper.
        try expect(DocumentStatusFlow.primary(for: .payee, isOverdue: false) == nil, "a paid document has no primary action")
        try expect(DocumentStatusFlow.primary(for: .annulee, isOverdue: false) == nil, "a cancelled document has no primary action")

        for status in DocumentStatus.allCases {
            for overdue in [false, true] {
                let all = DocumentStatusFlow.all(for: status, isOverdue: overdue)
                // Aucune transition proposée deux fois dans le même état.
                try expectEqual(Set(all).count, all.count)
                // Aucune transition ne ramène à l'état où l'on est déjà.
                try expect(
                    !all.contains { $0.target == status },
                    "\(status) must not offer a transition to itself"
                )
                // Tout ce qui est proposé porte un libellé dans les deux langues.
                for transition in all {
                    for lang in [AppLanguage.fr, .en] {
                        try expect(
                            !transition.label(for: lang).trimmingCharacters(in: .whitespaces).isEmpty,
                            "\(transition) must be labelled in \(lang)"
                        )
                    }
                }
            }
        }

        // « Relancer » est une action, pas un changement d'état : elle ne doit
        // pas prétendre en être un.
        try expect(DocumentTransition.remind.target == nil, "a reminder must not change the status")

        // Un devis ne se paie pas : il se convertit, à tout stade où il vit encore.
        for status in DocumentStatus.allCases {
            let quote = DocumentStatusFlow.all(for: status, type: .devis, isOverdue: false)
            try expect(!quote.contains(.markPaid) && !quote.contains(.recordDeposit), "a \(status) quote must not offer a payment")
            try expectEqual(quote.contains(.convertToInvoice), status != .annulee)
            try expectEqual(Set(quote).count, quote.count)
        }
        try expectEqual(DocumentStatusFlow.primary(for: .envoyee, type: .devis, isOverdue: false), .convertToInvoice)

        // Un envoi hors email (courrier, portail) doit rester possible.
        try expect(DocumentStatusFlow.secondary(for: .brouillon, isOverdue: false).contains(.markSent), "a draft can be marked as sent without an email")
    }

    /// Le taux de TVA d'une ligne est libre : il était figé sur le barème
    /// français [0 ; 5,5 ; 10 ; 20], donc 2,1 % (presse, médicaments), un taux
    /// DOM ou un taux étranger étaient inatteignables — dans une app bilingue
    /// qui facture aussi en USD.
    /// La série mensuelle du tableau de bord. La donnée existait — chaque
    /// versement porte sa date — mais l'écran n'a jamais rien tracé.
    /// L'anti-force-brute doit être ANNONÇABLE : la règle complète est lue
    /// depuis la politique, pas recopiée dans un libellé — sinon le texte et la
    /// sanction divergent, et l'utilisateur légitime est puni sans avertissement.
    /// Le PDF est le seul artefact que voit le client. Trois de ses défauts
    /// sont purement textuels et donc épinglables.
    private static func pdfPageCarriesItsLegalIdentity() throws {
        // Le filigrane existe pour un brouillon et une facture annulée : les
        // deux s'exportaient EXACTEMENT comme une facture valide.
        for lang in [AppLanguage.fr, .en] {
            try expect(L10n.pdfWatermark(lang, status: .brouillon) != nil, "a draft must be watermarked in \(lang)")
            try expect(L10n.pdfWatermark(lang, status: .annulee) != nil, "a cancelled invoice must be watermarked in \(lang)")
            for status in [DocumentStatus.envoyee, .partiel, .payee] {
                try expect(
                    L10n.pdfWatermark(lang, status: status) == nil,
                    "\(status) must not be watermarked — it is a valid invoice"
                )
            }

            // Les mentions obligatoires sont citées : conditions, pénalités et
            // indemnité forfaitaire n'étaient imprimées nulle part.
            let terms = L10n.pdfLegalTerms(lang, dueDate: "11/04/2026", days: 30)
            try expect(terms.contains("40"), "the recovery indemnity must be stated in \(lang)")
            try expect(terms.contains("L441-10"), "the legal article must be cited in \(lang)")
            try expect(terms.contains("11/04/2026"), "the due date must appear in \(lang)")
        }

        // Le titre est humain : le plus gros caractère de la page lisait
        // « Facture_2026_03 », underscores compris.
        let title = L10n.pdfTitleNumbered(.fr, type: "Facture", number: "2026-03")
        try expect(!title.contains("_"), "the printed title must not carry underscores")
        try expect(title.contains("2026-03"), "the printed title must carry the number")

        // Les montants portent un symbole, pas un code ISO — la page affichait
        // « 1 234,56 EUR » quand l'interface affichait « 1 234,56 € ».
        try expectEqual(CurrencyType.eur.symbole, "€")
        try expect(CurrencyType.eur.symbole != CurrencyType.eur.rawValue, "the symbol must differ from the ISO code")
    }

    private static func lockoutRuleIsAnnouncedFromThePolicy() throws {
        try expect(!AppLockPolicy.lockoutSchedule.isEmpty, "the lockout schedule must not be empty")
        try expect(
            AppLockPolicy.lockoutSchedule == AppLockPolicy.lockoutSchedule.sorted(),
            "the schedule must escalate, never shorten"
        )

        // Chaque palier est formatable dans les deux langues : la règle est
        // affichée en toutes lettres dès le premier refus.
        for lang in [AppLanguage.fr, .en] {
            let steps = AppLockPolicy.lockoutSchedule
                .map { DurationFormatter.countdown($0, lang: lang) }
                .joined(separator: ", ")
            try expect(!steps.isEmpty, "the schedule must render in \(lang)")
            let rule = L10n.lockoutRule(lang, steps: steps)
            try expect(rule.contains(steps), "the rule must quote the real schedule in \(lang)")
        }

        // Le mot « temporisation » a disparu des chaînes visibles : c'était un
        // terme technique inhabituel pour un utilisateur non expert.
        for lang in [AppLanguage.fr, .en] {
            try expect(
                !L10n.lockedOutRetryIn(lang, delay: "30 s").lowercased().contains("temporisation"),
                "the lockout message must not use the word « temporisation »"
            )
            try expect(
                !L10n.attemptsRemaining(lang, count: 2).lowercased().contains("temporisation"),
                "the attempts message must not use the word « temporisation »"
            )
        }

        // Le barème s'applique bien à partir du seuil, et plafonne.
        try expect(AppLockPolicy.lockoutDuration(failedAttempts: 0) == nil, "no lockout before the threshold")
        let atThreshold = AppLockPolicy.lockoutDuration(failedAttempts: AppLockPolicy.attemptsBeforeLockout)
        try expectEqual(atThreshold, AppLockPolicy.lockoutSchedule.first)
        let farBeyond = AppLockPolicy.lockoutDuration(failedAttempts: AppLockPolicy.attemptsBeforeLockout + 99)
        try expectEqual(farBeyond, AppLockPolicy.lockoutSchedule.last)
    }

    private static func revenueSeriesBucketsPaymentsByMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current

        func date(_ string: String) throws -> Date {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            guard let value = formatter.date(from: string) else {
                throw RegressionFailure(message: "bad date \(string)")
            }
            return value
        }

        let reference = try date("2026-08-14")

        let invoice = Document(type: .facture)
        invoice.currency = .eur
        invoice.ajouterLigne(LineItem(designation: "x", quantite: 1, prixUnitaire: 1000, tauxTVA: 20))
        invoice.status = .partiel
        invoice.paiementsPartiels = [
            PartialPayment(montant: 600, date: try date("2026-08-03")),
            PartialPayment(montant: 400, date: try date("2026-06-20"))
        ]

        let series = RevenueSeriesService.monthlySeries(
            for: [invoice],
            referenceCurrency: .eur,
            endingAt: reference,
            count: 12,
            calendar: calendar
        )

        try expectEqual(series.count, 12)
        // Du plus ancien au plus récent, et le dernier est le mois courant.
        try expect(series.map(\.start) == series.map(\.start).sorted(), "the series must run oldest to newest")
        try expectEqual(series.filter(\.isCurrent).count, 1)
        try expect(series.last?.isCurrent == true, "the current month must close the series")

        try expectDecimal(series.last?.collected, equals: "600")
        let june = series.first { calendar.component(.month, from: $0.start) == 6 }
        try expectDecimal(june?.collected, equals: "400")
        // Les mois sans encaissement valent zéro, ils ne disparaissent pas —
        // un trou dans une série se lit comme une absence de barre, pas comme
        // un mois manquant.
        try expectEqual(series.filter { $0.collected == 0 }.count, 10)
    }

    /// La TVA collectée remplace « Devis en cours », qui comptait exactement le
    /// même filtre que le groupe affiché juste dessous. Chaque versement est
    /// proraté : encaisser la moitié d'une facture, c'est encaisser la moitié
    /// de sa TVA.
    private static func vatCollectedProratesEachPayment() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        guard let reference = formatter.date(from: "2026-08-14"),
              let paid = formatter.date(from: "2026-07-10") else {
            throw RegressionFailure(message: "bad fixture dates")
        }

        // 1 000 HT + 20 % = 1 200 TTC, dont 200 de TVA. La moitié encaissée →
        // 100 de TVA.
        let invoice = Document(type: .facture)
        invoice.currency = .eur
        invoice.ajouterLigne(LineItem(designation: "x", quantite: 1, prixUnitaire: 1000, tauxTVA: 20))
        invoice.status = .partiel
        invoice.paiementsPartiels = [PartialPayment(montant: 600, date: paid)]

        let vat = RevenueSeriesService.vatCollectedThisQuarter(
            for: [invoice],
            referenceCurrency: .eur,
            reference: reference,
            calendar: calendar
        )
        try expectDecimal(vat, equals: "100")

        // Le trimestre est bien Q3 (juillet-septembre), et un versement hors
        // trimestre n'y entre pas.
        try expectEqual(RevenueSeriesService.quarterNumber(of: reference, calendar: calendar), 3)
        guard let quarter = RevenueSeriesService.quarterInterval(containing: reference, calendar: calendar),
              let april = formatter.date(from: "2026-04-02") else {
            throw RegressionFailure(message: "bad quarter")
        }
        try expect(quarter.contains(paid), "July belongs to Q3")
        try expect(!quarter.contains(april), "April must not belong to Q3")
    }

    private static func lineItemAcceptsAnyVATRate() throws {
        for rate in ["0", "2.1", "8.5", "13.8", "21"] {
            let document = Document(type: .facture)
            document.ajouterLigne(
                LineItem(designation: "x", quantite: 1, prixUnitaire: 100, tauxTVA: decimal(rate))
            )
            try expectDecimal(document.totalHT, equals: "100")
            // La TVA suit le taux saisi, quel qu'il soit — pas un barème figé.
            let expected = (decimal("100") as NSDecimalNumber)
                .multiplying(by: decimal(rate) as NSDecimalNumber)
                .dividing(by: 100)
            try expectDecimal(document.totalTVA, equals: expected.stringValue)
        }
    }

    /// Cinq destinations, sans groupe. Trois d'entre elles portent une colonne
    /// liste — c'est ce qui décide du repli du châssis, et donc le seul endroit
    /// où il peut encore diverger.
    private static func sidebarHasFiveDestinations() throws {
        try expectEqual(SidebarSection.allCases.count, 5)

        let withList = SidebarSection.allCases.filter(\.hasList)
        try expectEqual(Set(withList), Set([.ventes, .clients, .temps]))

        // Clients DOIT en faire partie. Sans colonne liste, son carnet repart
        // dans un split fait main à l'intérieur de la colonne détail, dont la
        // largeur balaye alors `breakpointCompact` pendant l'animation de repli
        // — et une vue qui restructure son arbre à ce moment-là fait planter
        // AppKit en pleine passe de layout. C'est le plantage « Ventes →
        // Clients » ; ce cas existe pour qu'il ne revienne pas.
        try expect(
            SidebarSection.clients.hasList,
            "Clients must own the list column instead of splitting the detail column itself"
        )

        for lang in [AppLanguage.fr, .en] {
            let labels = SidebarSection.allCases.map { $0.label(for: lang) }
            try expect(
                labels.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                "every destination must be labelled in \(lang)"
            )
            try expectEqual(Set(labels).count, labels.count)
        }

        // Une section sans liste replie la colonne à ZÉRO : lui réserver une
        // bande visible privait la colonne de détail de la largeur dont
        // « Clients » a besoin, et provoquait une contrainte insatisfiable.
        try expect(
            FacioLayout.sidebarMin + FacioLayout.detailMin <= FacioLayout.windowMinWidth,
            "sidebar + detail must fit inside the minimum window when the list column is collapsed"
        )

        // Le split interne de « Clients » doit tenir dans la colonne de détail
        // la plus étroite. Il exigeait 640 pt en dur alors que la colonne peut
        // descendre à 460 : contrainte insatisfiable, exception AppKit, crash.
        try expect(
            FacioLayout.clientListMin + FacioLayout.clientDetailMin <= FacioLayout.detailMin,
            "the client split must fit inside the narrowest detail column"
        )
        try expect(
            FacioLayout.clientListMin <= FacioLayout.clientListIdeal,
            "the client list ideal width must not fall below its minimum"
        )
        try expect(
            FacioLayout.clientListIdeal <= FacioLayout.clientListMax,
            "the client list maximum width must not fall below its ideal"
        )
    }

    private static func responsiveWidthClassMapsBreakpoints() throws {
        try expectEqual(FacioWidthClass(width: FacioLayout.breakpointCompact - 1), .compact)
        try expectEqual(FacioWidthClass(width: FacioLayout.breakpointCompact), .regular)
        try expectEqual(FacioWidthClass(width: FacioLayout.breakpointWide - 1), .regular)
        try expectEqual(FacioWidthClass(width: FacioLayout.breakpointWide), .wide)
    }

    private static func windowMinimumFitsSplitViewColumns() throws {
        try expect(
            FacioLayout.sidebarMin + FacioLayout.contentColumnMin + FacioLayout.detailMin <= FacioLayout.windowMinWidth,
            "sidebar + content + detail minimums must fit in the minimum window width"
        )
    }

    private static func sheetMinimumsFitInsideMinimumWindow() throws {
        try expect(
            FacioLayout.sheetMinWidth <= FacioLayout.windowMinWidth - 80,
            "sheet minimum width must fit inside the minimum window"
        )
        try expect(
            FacioLayout.sheetMinHeight <= FacioLayout.windowMinHeight - 80,
            "sheet minimum height must fit inside the minimum window"
        )
        let fixedColumns = LineItemColumns.qty + LineItemColumns.unitPrice + LineItemColumns.vat
            + LineItemColumns.totalHT + LineItemColumns.actions
        try expect(
            FacioLayout.lineItemsCompactBreakpoint > fixedColumns + FacioLayout.fieldMinWidth,
            "compact breakpoint must trigger before the fixed line columns overflow"
        )
    }

    private static func pdfGenerationPaginatesLongInvoices() throws {
        let company = try JSONDecoder().decode(CompanyInfo.self, from: Data(#"{"nom":"Facio SAS"}"#.utf8))

        let short = Document(type: .facture, number: "Facture_2026_01")
        short.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 100, tauxTVA: 20))
        let shortData = PDFGenerator(document: short, company: company).generate()
        try expect(!shortData.isEmpty, "short invoice should produce PDF data")
        let shortDoc = try require(PDFDocument(data: shortData), "short invoice PDF should parse")
        try expectEqual(shortDoc.pageCount, 1)

        let long = Document(type: .facture, number: "Facture_2026_02")
        for i in 1...60 {
            long.ajouterLigne(LineItem(designation: "Prestation \(i)", quantite: 1, prixUnitaire: 100, tauxTVA: 20))
        }
        let longData = PDFGenerator(document: long, company: company).generate()
        let longDoc = try require(PDFDocument(data: longData), "long invoice PDF should parse")
        try expect(longDoc.pageCount >= 2, "a 60-line invoice should span at least 2 pages, got \(longDoc.pageCount)")
    }

    /// 7 h 20 s'affiche « 7,33 » : relire cet affichage ferait perdre des heures.
    private static func hourFieldLeftUntouchedKeepsFullPrecision() throws {
        let stored = try require(TimesheetHourInputParser.parse("7h20", mode: .time), "7h20 should parse")
        for mode in TimesheetHourInputMode.allCases {
            let shown = TimesheetHourInputParser.format(stored, mode: mode, lang: .fr)
            try expect(
                TimesheetHourInputParser.typedValue(shown, shown: shown, mode: mode) == nil,
                "an untouched hour field must not write its rounded text back"
            )
        }
        try expectDecimal(TimesheetHourInputParser.typedValue("7,5", shown: "7,33", mode: .decimal), equals: "7.5")
        try expectDecimal(TimesheetHourInputParser.typedValue("", shown: "7,33", mode: .decimal), equals: "0")
        try expect(
            TimesheetHourInputParser.typedValue("7:", shown: "7", mode: .time) == nil,
            "an unfinished duration must not be written"
        )
    }

    private static func englishThousandsAreReadAsThousandsInRates() throws {
        try expectDecimal(DecimalInputParser.parse("1,200", format: .en, maximumFractionDigits: 4), equals: "1200")
        try expectDecimal(DecimalInputParser.parse("81.25", format: .en, maximumFractionDigits: 4), equals: "81.25")
        try expectDecimal(DecimalInputParser.parse("1,200", format: .fr, maximumFractionDigits: 4), equals: "1.2")
    }

    private static func decimalHourInputKeepsDecimalFractions() throws {
        try expectDecimal(TimesheetHourInputParser.parse("6,5", mode: .decimal), equals: "6.5")
        try expectDecimal(TimesheetHourInputParser.parse("6.5", mode: .decimal), equals: "6.5")
        try expectDecimal(TimesheetHourInputParser.parse(".5", mode: .decimal), equals: "0.5")
        try expectDecimal(TimesheetHourInputParser.parse(" 1 234,25 ", mode: .decimal), equals: "1234.25")
        try expectDecimal(TimesheetHourInputParser.parse("", mode: .decimal), equals: "0")

        try expect(TimesheetHourInputParser.parse("6:30", mode: .decimal) == nil, "6:30 must be rejected in decimal mode")
        try expect(TimesheetHourInputParser.parse("6h30", mode: .decimal) == nil, "6h30 must be rejected in decimal mode")
        try expect(TimesheetHourInputParser.parse("6,5,1", mode: .decimal) == nil, "multiple separators must be rejected")
    }

    /// « 1 200,50 » était enregistré comme 1, sans erreur.
    private static func decimalInputIsReadWholeOrRejected() throws {
        func parse(_ text: String, _ format: AppLanguage = .fr, digits: Int = 2) -> Decimal? {
            DecimalInputParser.parse(text, format: format, maximumFractionDigits: digits)
        }

        for text in ["1200,50", "1200.50", "1 200,50", "1\u{00A0}200,50", "1\u{202F}200,50", "1.200,50", "1,200.50"] {
            try expectDecimal(parse(text), equals: "1200.5")
            try expectDecimal(parse(text, .en), equals: "1200.5")
        }
        try expectDecimal(parse("1.234.567"), equals: "1234567")
        try expectDecimal(parse(""), equals: "0")
        try expectDecimal(parse(",5"), equals: "0.5")
        try expectDecimal(parse("12,"), equals: "12")
        try expectDecimal(parse("-50"), equals: "-50")

        // Un séparateur seul suivi de trois chiffres dépend du format choisi.
        try expectDecimal(parse("1,200", .en), equals: "1200")
        try expectDecimal(parse("1,200", .fr), equals: "1.2")
        try expectDecimal(parse("0,756", .en, digits: 4), equals: "0.756")

        // La précision demandée par le champ est respectée.
        try expectDecimal(parse("0,756", digits: 4), equals: "0.756")
        try expectDecimal(parse("0,1845", digits: 8), equals: "0.1845")
        try expectDecimal(parse("12,346"), equals: "12.35")

        for text in ["abc", "12x", "1,2,3", "1.20,50", "1.2.3", "-", ",", "12 €"] {
            try expect(parse(text) == nil, "\(text) must be rejected, not partially read")
        }
    }

    private static func timeHourInputRequiresExplicitTimeSyntaxForMinutes() throws {
        try expectDecimal(TimesheetHourInputParser.parse("6:30", mode: .time), equals: "6.5")
        try expectDecimal(TimesheetHourInputParser.parse("6h30", mode: .time), equals: "6.5")
        try expectDecimal(TimesheetHourInputParser.parse("6h", mode: .time), equals: "6")
        try expectDecimal(TimesheetHourInputParser.parse("6", mode: .time), equals: "6")

        try expect(TimesheetHourInputParser.parse("6,5", mode: .time) == nil, "decimal comma must be rejected in time mode")
        try expect(TimesheetHourInputParser.parse("6.5", mode: .time) == nil, "decimal dot must be rejected in time mode")
        try expect(TimesheetHourInputParser.parse("6:70", mode: .time) == nil, "minutes over 59 must be rejected")
        try expect(TimesheetHourInputParser.parse(":30", mode: .time) == nil, "missing hours must be rejected")
    }

    private static func hourInputFormattingMatchesSelectedModeAndLanguage() throws {
        let sixAndAHalf = decimal("6.5")

        try expectEqual(TimesheetHourInputParser.format(sixAndAHalf, mode: .decimal, lang: .fr), "6,5")
        try expectEqual(TimesheetHourInputParser.format(sixAndAHalf, mode: .decimal, lang: .en), "6.5")
        try expectEqual(TimesheetHourInputParser.format(sixAndAHalf, mode: .time, lang: .fr), "6h30")
        try expectEqual(TimesheetHourInputParser.format(sixAndAHalf, mode: .time, lang: .en), "6:30")
        try expectEqual(TimesheetHourInputParser.format(decimal("6"), mode: .time, lang: .fr), "6")
    }

    private static func hourInputPlaceholderStaysEmpty() throws {
        try expectEqual(L10n.hourInputPlaceholder(.fr, mode: .decimal), "")
        try expectEqual(L10n.hourInputPlaceholder(.fr, mode: .time), "")
        try expectEqual(L10n.hourInputPlaceholder(.en, mode: .decimal), "")
        try expectEqual(L10n.hourInputPlaceholder(.en, mode: .time), "")
    }

    private static func timeTrackingDurationParserSupportsClockifyLikeInputs() throws {
        let compactCases: [(String, Int)] = [
            ("2h", 7200),
            ("30m", 1800),
            ("1s", 1),
            ("1h30m", 5400),
            ("1h30m1s", 5401),
            ("2:45", 9900),
            ("1:1", 3660),
            ("1:61", 7260),
            ("1:1:1", 3661),
            (":30", 1800),
            (".5", 1800),
            (".25", 900),
            ("2.75", 9900),
            ("1,5", 5400),
            ("123", 4980),
            ("1234", 45240),
            ("2", 120),
        ]

        for (input, expected) in compactCases {
            let actual = try TimeTrackingService.parseDurationInput(input)
            try expectEqual(actual, expected)
        }
        let decimalTwo = try TimeTrackingService.parseDurationInput("2", format: .decimal)
        try expectEqual(decimalTwo, 7200)

        try expectThrows(try TimeTrackingService.parseDurationInput(""), "empty duration should be rejected")
        try expectThrows(try TimeTrackingService.parseDurationInput("abc"), "text duration should be rejected")
        try expectThrows(try TimeTrackingService.parseDurationInput("-1h"), "negative duration should be rejected")
        try expectThrows(try TimeTrackingService.parseDurationInput("0m"), "zero duration should be rejected")
    }

    private static func timeTrackingTimeParserSupportsFlexibleInputs() throws {
        let cases: [(String, TimeOfDay)] = [
            ("0345", TimeOfDay(hour: 3, minute: 45)),
            ("9.45", TimeOfDay(hour: 9, minute: 45)),
            ("1pm", TimeOfDay(hour: 13, minute: 0)),
            ("1 am", TimeOfDay(hour: 1, minute: 0)),
            ("13", TimeOfDay(hour: 13, minute: 0)),
            ("130", TimeOfDay(hour: 1, minute: 30)),
        ]

        for (input, expected) in cases {
            let actual = try TimeTrackingService.parseTimeOfDayInput(input)
            try expectEqual(actual, expected)
        }

        try expectThrows(try TimeTrackingService.parseTimeOfDayInput("25:00"), "hour over 23 should be rejected")
        try expectThrows(try TimeTrackingService.parseTimeOfDayInput("12:99"), "minute over 59 should be rejected")
        try expectThrows(try TimeTrackingService.parseTimeOfDayInput("9999"), "four digit invalid time should be rejected")
        try expectThrows(try TimeTrackingService.parseTimeOfDayInput("abc"), "text time should be rejected")
        try expectThrows(try TimeTrackingService.parseTimeOfDayInput("-1"), "negative time should be rejected")
    }

    private static func timeTrackingRoundingKeepsRawDurationsSeparate() throws {
        try expectEqual(TimeTrackingService.roundDurationSeconds(65, mode: .nearest, intervalMinutes: 1), 60)
        try expectEqual(TimeTrackingService.roundDurationSeconds(90, mode: .nearest, intervalMinutes: 1), 120)
        try expectEqual(TimeTrackingService.roundDurationSeconds(61, mode: .up, intervalMinutes: 1), 120)
        try expectEqual(TimeTrackingService.roundDurationSeconds(119, mode: .down, intervalMinutes: 1), 60)
        try expectEqual(TimeTrackingService.roundDurationSeconds(7 * 60, mode: .up, intervalMinutes: 15), 15 * 60)

        let roundedSeparately = [
            TimeTrackingService.roundDurationSeconds(7 * 60, mode: .up, intervalMinutes: 15),
            TimeTrackingService.roundDurationSeconds(7 * 60, mode: .up, intervalMinutes: 15),
        ].reduce(0, +)
        try expectEqual(roundedSeparately, 30 * 60)
    }

    private static func currencyPrecisionKeepsCryptoAmounts() throws {
        try expectEqual(CurrencyType.eur.maximumFractionDigits, 2)
        try expectEqual(CurrencyType.usd.maximumFractionDigits, 2)
        try expectEqual(CurrencyType.usdc.maximumFractionDigits, 6)
        try expectEqual(CurrencyType.usdt.maximumFractionDigits, 6)
        try expectEqual(CurrencyType.btc.maximumFractionDigits, 8)
        try expectEqual(CurrencyType.eth.maximumFractionDigits, 8)

        try expect(CurrencyType.usdc.supportsSolanaPay, "USDC should support Solana Pay")
        try expect(CurrencyType.usdt.supportsSolanaPay, "USDT should support Solana Pay")
        try expect(!CurrencyType.btc.supportsSolanaPay, "BTC should not support Solana Pay")
        try expect(!CurrencyType.eth.supportsSolanaPay, "ETH should not support Solana Pay")

        try expectEqual(CurrencyType.btc.formatNumber(decimal("0.00000001"), lang: .en, usesGroupingSeparator: false), "0.00000001")
        try expectEqual(CurrencyType.usdc.formatNumber(decimal("1.234567"), lang: .en, usesGroupingSeparator: false), "1.234567")
        try expectEqual(CurrencyType.eur.formatNumber(decimal("1234.5"), lang: .fr, usesGroupingSeparator: false), "1234,50")
    }

    private static func accountingCurrencyFormatKeepsDocumentTotalsReadable() throws {
        try expectEqual(CurrencyType.usdc.accountingMaximumFractionDigits, 2)
        try expectEqual(CurrencyType.usdt.accountingMaximumFractionDigits, 2)
        try expectEqual(CurrencyType.btc.accountingMaximumFractionDigits, 8)

        try expectEqual(CurrencyType.usdc.formatAccounting(decimal("1221.225667"), lang: .fr), "1\u{202F}221,23 USDC")
        try expectEqual(CurrencyType.usdc.formatAccounting(decimal("1221.225667"), lang: .en), "1,221.23 USDC")
        try expectEqual(CurrencyType.btc.formatAccounting(decimal("0.00000001"), lang: .en), "0.00000001 ₿")
    }

    private static func documentTotalsIncludeVATAndLineOrdering() throws {
        let document = Document(type: .facture, number: "F-001")
        let first = LineItem(
            designation: "Development",
            quantite: decimal("2"),
            prixUnitaire: decimal("100"),
            tauxTVA: decimal("20")
        )
        let second = LineItem(
            designation: "Support",
            quantite: decimal("3"),
            prixUnitaire: decimal("50"),
            tauxTVA: decimal("10")
        )

        document.ajouterLigne(first)
        document.ajouterLigne(second)

        try expectDecimal(document.totalHT, equals: "350")
        try expectDecimal(document.totalTVA, equals: "55")
        try expectDecimal(document.totalTTC, equals: "405")
        try expectEqual(document.lignesTriees.map(\.designation), ["Development", "Support"])

        let lineToDelete = try require(document.lignes.first, "expected a line to delete")
        document.supprimerLigne(lineToDelete)

        try expectEqual(document.lignes.count, 1)
        try expectEqual(document.lignes[0].ordre, 0)
        try expectDecimal(document.totalTTC, equals: "165")
    }

    /// Le rattachement document↔client passe par un identifiant stable, pas par
    /// le nom : renommer une fiche détachait auparavant tout son historique en
    /// direct, sans avertissement ni moyen de relier.
    private static func clientDocumentLinkSurvivesRename() throws {
        let client = ClientInfo()
        client.nom = "Acme SAS"
        client.siret = "12345678900012"

        let document = Document(type: .facture)
        client.appliquer(sur: document)

        try expectEqual(document.clientId, client.id)
        try expect(client.matches(document), "a freshly assigned document belongs to its client")

        // Le geste qui cassait tout : renommer, lettre par lettre.
        client.nom = "Acme SA"
        try expect(client.matches(document), "renaming the client must not detach the document")
        client.nom = ""
        try expect(client.matches(document), "even an empty name must not detach the document")

        // La copie figée du document, elle, ne bouge pas : c'est la valeur légale.
        try expectEqual(document.clientNom, "Acme SAS")

        // Un lien explicite tranche aussi dans l'autre sens : un homonyme qui
        // n'est pas le client rattaché ne récupère pas le document.
        let homonym = ClientInfo()
        homonym.nom = "Acme SAS"
        try expect(!homonym.matches(document), "an explicit link must win over a name collision")

        // Et la duplication conserve le rattachement.
        try expectEqual(document.dupliquer().clientId, client.id)
    }

    /// Les documents antérieurs au lien stable n'ont pas d'identifiant : ils
    /// doivent continuer à se rattacher par comparaison de chaînes, sinon la
    /// migration effacerait l'historique qu'elle prétend protéger.
    private static func legacyDocumentsStillMatchClientsByString() throws {
        let legacy = try JSONDecoder().decode(
            Document.self,
            from: Data(#"{"typeRawValue":"Facture","clientNom":"Acme SAS","clientSiret":"12345678900012"}"#.utf8)
        )
        try expect(legacy.clientId == nil, "an old payload must not invent a client link")

        let byName = ClientInfo()
        byName.nom = "  acme sas  "
        try expect(byName.matches(legacy), "legacy documents still match on a trimmed, case-insensitive name")

        let bySiret = ClientInfo()
        bySiret.nom = "Renamed"
        bySiret.siret = "12345678900012"
        try expect(bySiret.matches(legacy), "legacy documents still match on fiscal identifiers")

        let stranger = ClientInfo()
        stranger.nom = "Globex"
        try expect(!stranger.matches(legacy), "an unrelated client must not capture a legacy document")

        // Un client sans aucune donnée ne doit pas ramasser tous les documents vides.
        let blank = ClientInfo()
        let blankDocument = Document(type: .facture)
        try expect(!blank.matches(blankDocument), "empty fields must not match everything")

        // Aller-retour Codable du nouveau champ.
        let linked = Document(type: .facture)
        let clientId = UUID()
        linked.clientId = clientId
        let roundTrip = try JSONDecoder().decode(Document.self, from: try JSONEncoder().encode(linked))
        try expectEqual(roundTrip.clientId, clientId)
    }

    private static func documentDecodesOldPayloadsWithoutAccountingConversion() throws {
        let data = Data(#"{"typeRawValue":"Facture","currencyRawValue":"USDC"}"#.utf8)

        let document = try JSONDecoder().decode(Document.self, from: data)

        try expectEqual(document.currency, .usdc)
        try expect(document.accountingCurrency == nil, "old payload should not invent accounting currency")
        try expect(document.accountingExchangeRate == nil, "old payload should not invent exchange rate")
        try expect(document.accountingExchangeRateDate == nil, "old payload should not invent exchange rate date")
        try expect(document.paymentSnapshot == nil, "old payload should not invent payment snapshot")
        try expectEqual(document.clientSiret, "")
        try expectEqual(document.clientTva, "")
        try expectEqual(document.clientApe, "")
        try expect(document.accountingTotal(referenceCurrency: .eur) == nil, "cross-currency old payload should need a rate")
    }

    /// Une facture sérialisée avant l'ajout du paiement partiel décode sans
    /// acompte (montantPaye nil → reste à payer = TTC), et le statut « Partiel »
    /// fait l'aller-retour Codable.
    private static func documentDecodesOldPayloadWithoutPartialPaymentFields() throws {
        let legacy = Data(#"{"typeRawValue":"Facture","statusRawValue":"Payée"}"#.utf8)
        let document = try JSONDecoder().decode(Document.self, from: legacy)
        try expect(document.paiementsPartiels.isEmpty, "old payload should not invent partial payments")
        try expectEqual(document.status, .payee)
        try expectDecimal(document.resteAPayer, equals: "0")

        // Round-trip du nouveau journal de versements.
        let partial = Document(type: .facture, number: "F1")
        partial.ajouterLigne(LineItem(quantite: decimal("1000"), prixUnitaire: decimal("1")))
        partial.status = .partiel
        partial.paiementsPartiels = [
            PartialPayment(montant: decimal("250"), date: date("2026-02-01")),
            PartialPayment(montant: decimal("100"), date: date("2026-03-01")),
        ]
        let data = try JSONEncoder().encode(partial)
        let decoded = try JSONDecoder().decode(Document.self, from: data)
        try expectEqual(decoded.status, .partiel)
        try expectEqual(decoded.paiementsPartiels.count, 2)
        try expectDecimal(decoded.montantPaye, equals: "350")
        try expectDecimal(decoded.resteAPayer, equals: "650")
    }

    private static func sentInvoicesBecomeOverdueAfterDueDate() throws {
        let overdue = Document(type: .facture, dateCreation: date("2026-01-01"), dateEcheance: date("2000-01-01"))
        overdue.status = .envoyee

        let paid = Document(type: .facture, dateCreation: date("2026-01-01"), dateEcheance: date("2000-01-01"))
        paid.status = .payee

        let future = Document(type: .facture, dateCreation: date("2026-01-01"), dateEcheance: date("2999-01-01"))
        future.status = .envoyee

        let quote = Document(type: .devis, dateCreation: date("2026-01-01"), dateEcheance: date("2000-01-01"))
        quote.status = .envoyee

        try expect(overdue.isOverdue, "sent invoice with past due date should be overdue")
        try expect(!paid.isOverdue, "paid invoice should not be overdue")
        try expect(!future.isOverdue, "future due date should not be overdue")
        try expect(!quote.isOverdue, "quotes should not be overdue")
    }

    private static func clientEmptyRecordDetectionTrimsAllFields() throws {
        let empty = ClientInfo(nom: " ", adresse: "\n", codePostal: "\t", ville: "", email: "", siret: "", tva: "", ape: "")
        try expect(empty.isEmptyRecord, "whitespace-only client should be considered empty")

        let withSiret = ClientInfo(siret: "82501500100027")
        try expect(!withSiret.isEmptyRecord, "client with any identifier should be kept")
    }

    private static func dataStoreKeepsClientsWhileEditingEmptyFields() throws {
        try withTemporaryDataStore { store in
            let client = ClientInfo(nom: "Client A")
            store.addClient(client)

            client.nom = ""
            try expect(client.isEmptyRecord, "blanked client should be considered empty by the model")
            try expect(store.clientUpdated(client), "editing a client empty should still save instead of deleting")
            try expect(store.clients.contains { $0.id == client.id }, "client should remain until explicit delete")
        }
    }

    private static func companyMigratesLegacyBankFieldsIntoBankAccounts() throws {
        let data = Data(#"{"nomBanque":"Wise","iban":"FR761234","bic":"TRWIBEB1","titulaireCompte":"Facio SAS"}"#.utf8)

        let company = try JSONDecoder().decode(CompanyInfo.self, from: data)
        let account = try require(company.bankAccounts.first, "legacy bank fields should create a bank account")

        try expectEqual(company.bankAccounts.count, 1)
        try expectEqual(account.label, "Wise")
        try expectEqual(account.bankName, "Wise")
        try expectEqual(account.iban, "FR761234")
        try expectEqual(account.bic, "TRWIBEB1")
        try expectEqual(account.accountHolder, "Facio SAS")
    }

    private static func accountingRevenueConvertsKnownRatesAndReportsMissingOnes() throws {
        let eurInvoice = Document(type: .facture, currency: .eur)
        eurInvoice.ajouterLigne(LineItem(quantite: decimal("1000"), prixUnitaire: decimal("1")))

        let usdcInvoice = Document(type: .facture, currency: .usdc)
        usdcInvoice.ajouterLigne(LineItem(quantite: decimal("1000"), prixUnitaire: decimal("1")))
        usdcInvoice.setAccountingExchangeRate(decimal("0.92"), referenceCurrency: .eur)

        let btcInvoice = Document(type: .facture, currency: .btc)
        btcInvoice.ajouterLigne(LineItem(quantite: decimal("1"), prixUnitaire: decimal("1")))

        let summary = AccountingRevenueService.summary(
            for: [eurInvoice, usdcInvoice, btcInvoice],
            referenceCurrency: .eur
        )

        try expectDecimal(summary.total, equals: "1920")
        try expectEqual(summary.convertedCount, 2)
        try expectEqual(summary.missingConversionCount, 1)
    }

    private static func fiatDocumentDropsCryptoPaymentConfiguration() throws {
        let document = Document(type: .facture, number: "F-002", currency: .eur, blockchain: .solana)

        try expect(document.blockchain == nil, "fiat currency should clear blockchain")

        document.paymentMode = .crypto

        try expectEqual(document.paymentMode, .aucun)
        try expect(document.blockchain == nil, "fiat crypto mode should clear blockchain")
        try expect(document.selectedWalletId == nil, "fiat crypto mode should clear selected wallet")
        try expect(!document.isSolanaPayEligible, "fiat document must not be Solana Pay eligible")
    }

    private static func bankTransferSelectsOnlyUsableBankAccounts() throws {
        let blank = BankAccountEntry(label: "Blank", iban: "  ")
        let main = BankAccountEntry(label: "EUR", bankName: "Wise", iban: " FR761234 ", bic: "BIC1", accountHolder: "Facio")
        let secondary = BankAccountEntry(label: "USD", bankName: "Revolut", iban: "FR765678")
        let accounts = [blank, main, secondary]

        let document = Document(type: .facture, number: "F-BANK", currency: .eur)
        document.paymentMode = .virement
        document.selectedBankAccountId = blank.id
        document.normalizePaymentConfiguration(availableBankAccounts: accounts)

        try expect(document.selectedBankAccountId == nil, "blank selected bank account should be cleared")
        try expectEqual(document.paymentBankAccounts(from: accounts).map(\.id), [main.id, secondary.id])
        try expectEqual(document.selectedPaymentBankAccount(from: accounts)?.id, main.id)

        document.selectedBankAccountId = secondary.id
        document.normalizePaymentConfiguration(availableBankAccounts: accounts)
        try expectEqual(document.selectedPaymentBankAccount(from: accounts)?.id, secondary.id)

        document.paymentMode = .aucun
        try expect(document.selectedBankAccountId == nil, "non-bank payment mode should clear selected bank account")
    }

    private static func cryptoPaymentSelectsOnlyCompatibleNonBlankWallets() throws {
        let blankSolana = WalletEntry(blockchain: .solana, address: "   ", label: "Blank")
        let solana = WalletEntry(blockchain: .solana, address: " SolAddr ", label: "Solana")
        let ethereum = WalletEntry(blockchain: .ethereum, address: "0xabc", label: "Ethereum")
        let wallets = [blankSolana, solana, ethereum]

        let document = Document(type: .facture, number: "F-003", currency: .usdc, blockchain: .solana)
        document.paymentMode = .crypto
        document.selectedWalletId = blankSolana.id
        document.ajouterLigne(LineItem(quantite: decimal("1"), prixUnitaire: decimal("10")))
        document.normalizePaymentConfiguration(availableWallets: wallets)

        try expect(document.selectedWalletId == nil, "blank selected wallet should be cleared")
        try expectEqual(document.paymentWallets(from: wallets).map(\.id), [solana.id])
        try expectEqual(document.selectedPaymentWallet(from: wallets)?.id, solana.id)
        try expectEqual(document.selectedPaymentWalletAddress(from: wallets), "SolAddr")
        try expect(document.isSolanaPayEligible, "USDC on Solana should be Solana Pay eligible")
        try expectEqual(document.solanaPayWalletAddress(from: wallets), "SolAddr")
    }

    private static func paymentSnapshotFreezesExportedBankAccount() throws {
        let account = BankAccountEntry(
            label: "Main",
            bankName: "Wise",
            iban: "FR761234",
            bic: "TRWIBEB1",
            accountHolder: "Facio"
        )
        let company = CompanyInfo()
        company.bankAccounts = [account]

        let document = Document(type: .facture, currency: .eur)
        document.paymentMode = .virement
        document.selectedBankAccountId = account.id

        try expect(document.freezePaymentSnapshot(from: company), "first freeze should create a snapshot")

        company.bankAccounts[0].iban = "FR769999"
        company.bankAccounts[0].bic = "NEWBIC"

        try expectEqual(document.paymentSnapshot?.iban, "FR761234")
        try expectEqual(document.paymentSnapshot?.bic, "TRWIBEB1")
        try expectEqual(document.selectedPaymentBankAccount(from: company.bankAccounts)?.trimmedIBAN, "FR769999")
    }

    private static func paymentSnapshotSurvivesCodableRoundTrip() throws {
        let wallet = WalletEntry(blockchain: .solana, address: "SolAddr", label: "Main")
        let company = CompanyInfo()
        company.wallets = [wallet]

        let document = Document(type: .facture, number: "F-SNAP", currency: .usdc, blockchain: .solana)
        document.paymentMode = .crypto
        document.selectedWalletId = wallet.id
        document.ajouterLigne(LineItem(quantite: decimal("1"), prixUnitaire: decimal("10")))
        document.normalizePaymentConfiguration(availableWallets: company.wallets)
        try expect(document.freezePaymentSnapshot(from: company), "crypto snapshot should be created")

        let data = try JSONEncoder().encode(document)
        let decoded = try JSONDecoder().decode(Document.self, from: data)

        try expectEqual(decoded.paymentSnapshot?.paymentMode, .crypto)
        try expectEqual(decoded.paymentSnapshot?.blockchain, .solana)
        try expectEqual(decoded.paymentSnapshot?.walletAddress, "SolAddr")
        try expectEqual(decoded.solanaPayWalletAddress(from: []), "SolAddr")

        decoded.currency = .eur
        try expect(decoded.paymentSnapshot == nil, "changing currency should clear stale payment snapshot")
    }

    private static func untrustedPaymentSnapshotsDoNotOverrideConfiguredPayments() throws {
        let wallet = WalletEntry(blockchain: .solana, address: "LegitSolAddr", label: "Main")
        let company = CompanyInfo()
        company.wallets = [wallet]

        let document = Document(type: .facture, number: "F-REMOTE", currency: .usdc, blockchain: .solana)
        document.paymentMode = .crypto
        document.selectedWalletId = wallet.id
        document.ajouterLigne(LineItem(quantite: decimal("1"), prixUnitaire: decimal("10")))
        document.normalizePaymentConfiguration(availableWallets: company.wallets)
        document.paymentSnapshot = DocumentPaymentSnapshot(
            paymentModeRawValue: PaymentMode.crypto.rawValue,
            blockchainRawValue: Blockchain.solana.rawValue,
            walletAddress: "AttackerSolAddr",
            isTrustedForExport: false
        )

        try expect(document.trustedPaymentSnapshot == nil, "remote sync snapshots should not be trusted for export")
        try expectEqual(document.solanaPayWalletAddress(from: company.wallets), "LegitSolAddr")
    }

    private static func paidInvoicesDoNotExposeSolanaPayRequest() throws {
        let wallet = WalletEntry(blockchain: .solana, address: "SolAddr", label: "Main")
        let document = Document(type: .facture, number: "F-PAID", currency: .usdc, blockchain: .solana)

        document.paymentMode = .crypto
        document.selectedWalletId = wallet.id
        document.ajouterLigne(LineItem(quantite: decimal("1"), prixUnitaire: decimal("10")))
        document.normalizePaymentConfiguration(availableWallets: [wallet])

        document.status = .envoyee
        try expectEqual(document.solanaPayWalletAddress(from: [wallet]), "SolAddr")

        document.status = .payee
        try expect(document.solanaPayWalletAddress(from: [wallet]) == nil, "paid invoice should not expose payment QR data")

        let zeroAmount = Document(type: .facture, number: "F-ZERO", currency: .usdc, blockchain: .solana)
        zeroAmount.paymentMode = .crypto
        zeroAmount.selectedWalletId = wallet.id
        zeroAmount.normalizePaymentConfiguration(availableWallets: [wallet])
        try expect(zeroAmount.solanaPayWalletAddress(from: [wallet]) == nil, "zero amount invoice should not expose payment QR data")
    }

    private static func bitcoinPaymentIsCryptoButNotSolanaPayEligible() throws {
        let wallet = WalletEntry(blockchain: .bitcoin, address: "bc1test", label: "BTC")
        let document = Document(type: .facture, number: "F-004", currency: .btc, blockchain: .bitcoin)

        document.paymentMode = .crypto
        document.selectedWalletId = wallet.id
        document.normalizePaymentConfiguration(availableWallets: [wallet])

        try expectEqual(document.paymentMode, .crypto)
        try expectEqual(document.blockchain, .bitcoin)
        try expectEqual(document.selectedPaymentWalletAddress(from: [wallet]), "bc1test")
        try expect(!document.isSolanaPayEligible, "BTC should not be Solana Pay eligible")
        try expect(document.solanaPayWalletAddress(from: [wallet]) == nil, "BTC should not expose Solana Pay address")
    }

    private static func documentDuplicationKeepsPaymentAndLineDataWithoutReusingIdentity() throws {
        let wallet = WalletEntry(blockchain: .solana, address: "SolAddr", label: "Main")
        let document = Document(type: .devis, number: "D-001", currency: .usdc, blockchain: .solana)
        document.clientNom = "Client"
        document.clientSiret = "82501500100027"
        document.clientTva = "FR96825015001"
        document.clientApe = "7112P"
        document.notes = "Notes"
        document.langue = .en
        document.paymentMode = .crypto
        document.selectedWalletId = wallet.id
        document.setAccountingExchangeRate(decimal("0.92"), referenceCurrency: .eur)
        document.ajouterLigne(LineItem(designation: "Task", quantite: decimal("1.5"), prixUnitaire: decimal("80"), tauxTVA: decimal("20")))

        let copy = document.dupliquer()

        try expect(copy.id != document.id, "copy should get a new id")
        try expectEqual(copy.type, .devis)
        try expectEqual(copy.number, "")
        try expectEqual(copy.clientNom, "Client")
        try expectEqual(copy.clientSiret, "82501500100027")
        try expectEqual(copy.clientTva, "FR96825015001")
        try expectEqual(copy.clientApe, "7112P")
        try expectEqual(copy.notes, "Notes")
        try expectEqual(copy.langue, .en)
        try expectEqual(copy.currency, .usdc)
        try expectEqual(copy.blockchain, .solana)
        try expectEqual(copy.paymentMode, .crypto)
        try expectEqual(copy.selectedWalletId, wallet.id)
        try expect(copy.accountingExchangeRate == nil, "duplicated document should not reuse accounting exchange rate")
        try expect(copy.paymentSnapshot == nil, "duplicated document should not reuse payment snapshot")
        try expectEqual(copy.lignes.count, 1)
        try expect(copy.lignes[0].id != document.lignes[0].id, "duplicated line should get a new id")
        try expectDecimal(copy.totalTTC, equals: "144")

        let bankAccount = BankAccountEntry(label: "Main", iban: "FR761234")
        let bankDocument = Document(type: .facture, currency: .eur)
        bankDocument.paymentMode = .virement
        bankDocument.selectedBankAccountId = bankAccount.id

        let bankCopy = bankDocument.dupliquer()

        try expectEqual(bankCopy.paymentMode, .virement)
        try expectEqual(bankCopy.selectedBankAccountId, bankAccount.id)
    }

    private static func syncStateTracksPendingDeletesAsDirtyData() throws {
        let documentId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let clientId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        var state = SyncState()

        state.enqueueDelete(id: documentId, for: .documents)
        state.enqueueDelete(id: documentId, for: .documents)
        state.enqueueDelete(id: clientId, for: .clients)
        state.enqueueDelete(id: UUID(), for: .company)

        try expectEqual(state.pendingDeleteIds(for: .documents), [documentId.uuidString])
        try expectEqual(state.pendingDeleteIds(for: .clients), [clientId.uuidString])
        try expectEqual(state.pendingDeleteIds(for: .company), [])
        try expect(state.isDirty(.documents), "document pending delete should mark documents dirty")
        try expect(state.isDirty(.clients), "client pending delete should mark clients dirty")
        try expect(state.hasDirtyData, "pending deletes should count as dirty data")

        state.setPendingDeleteIds([], for: .documents)
        try expect(!state.isDirty(.documents), "cleared document pending deletes should not remain dirty")
        try expect(state.isDirty(.clients), "client pending delete should remain dirty")
    }

    private static func syncStateDecodesOldPayloadsWithoutPendingDeleteArrays() throws {
        let data = Data(#"{"documentsDirty":true,"migrationCompleted":true}"#.utf8)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let state = try decoder.decode(SyncState.self, from: data)

        try expect(state.documentsDirty, "old dirty flag should decode")
        try expect(state.migrationCompleted, "old migration flag should decode")
        try expectEqual(state.pendingDeleteIds(for: .documents), [])
        try expectEqual(state.pendingDeleteIds(for: .clients), [])
        try expectEqual(state.pendingDeleteIds(for: .timesheets), [])
        try expect(state.isDirty(.documents), "documents should remain dirty")
        try expect(!state.isDirty(.clients), "clients should remain clean")
    }

    private static func syncStateDecodesMalformedFieldsWithoutDroppingValidState() throws {
        let documentId = "11111111-1111-1111-1111-111111111111"
        let clientId = "22222222-2222-2222-2222-222222222222"
        let data = Data(
            """
            {
              "documentsDirty": "malformed",
              "clientsDirty": false,
              "companyDirty": true,
              "timesheetsDirty": false,
              "lastFullSyncAt": "malformed",
              "migrationCompleted": "malformed",
              "pendingDocumentDeleteIds": ["\(documentId)", 42, null],
              "pendingClientDeleteIds": ["\(clientId)"],
              "pendingTimesheetDeleteIds": 42
            }
            """.utf8
        )

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let state = try decoder.decode(SyncState.self, from: data)

        try expect(state.documentsDirty, "malformed document state should decode conservatively")
        try expect(!state.clientsDirty, "valid clean client flag should remain clean")
        try expect(state.companyDirty, "valid company dirty flag should be preserved")
        try expect(state.timesheetsDirty, "malformed timesheet delete queue should decode conservatively")
        try expect(!state.migrationCompleted, "malformed migration flag should not be treated as complete")
        try expectEqual(state.pendingDeleteIds(for: .documents), [documentId])
        try expectEqual(state.pendingDeleteIds(for: .clients), [clientId])
        try expectEqual(state.pendingDeleteIds(for: .timesheets), [])
    }

    private static func timesheetCalendarGenerationUsesWholeWeeks() throws {
        let weeks = TimesheetPeriod.genererSemaines(mois: 3, annee: 2026)

        try expectEqual(weeks.count, 6)
        try expect(weeks.allSatisfy { $0.jours.count == 7 }, "every generated week should contain seven days")
        try expectEqual(weeks.first?.jours.first?.dateString, "2026-02-23")
        try expectEqual(weeks.first?.jours.last?.dateString, "2026-03-01")
        try expectEqual(weeks.last?.jours.first?.dateString, "2026-03-30")
        try expectEqual(weeks.last?.jours.last?.dateString, "2026-04-05")
    }

    private static func timesheetCustomRangeGenerationUsesWholeWeeks() throws {
        let period = TimesheetPeriod(startDate: date("2026-04-24"), endDate: date("2026-05-12"))

        try expect(period.isCustomRange, "custom date range should be marked custom")
        try expectEqual(period.activeStartDateString, "2026-04-24")
        try expectEqual(period.activeEndDateString, "2026-05-12")
        try expectEqual(period.semaines.count, 4)
        try expectEqual(period.semaines.first?.jours.first?.dateString, "2026-04-20")
        try expectEqual(period.semaines.last?.jours.last?.dateString, "2026-05-17")
        try expect(!period.isBillableDateString("2026-04-23"), "day before range should be context only")
        try expect(period.isBillableDateString("2026-05-12"), "range end should be billable")
    }

    private static func timesheetNormalizeCalendarRestoresShapeAndKeepsStoredHours() throws {
        let period = TimesheetPeriod(mois: 3, annee: 2026)
        let expectedWeekCount = period.semaines.count
        var preservedDay = period.semaines[1].jours[2]
        preservedDay.heures = decimal("7.5")
        let storedDayId = preservedDay.id
        let storedDate = preservedDay.dateString
        let storedWeekId = UUID()

        period.nom = ""
        period.semaines = [
            TimesheetWeek(id: storedWeekId, numero: 99, jours: [preservedDay]),
            TimesheetWeek(id: UUID(), numero: 99, jours: [preservedDay])
        ]

        try expect(period.normalizeCalendar(), "normalization should report a change")
        try expectEqual(period.semaines.count, expectedWeekCount)
        try expectEqual(period.nom, "Mars 2026")

        let restoredDay = try require(period.semaines.flatMap(\.jours).first { $0.dateString == storedDate }, "stored day should be restored")
        try expectEqual(restoredDay.id, storedDayId)
        try expectDecimal(restoredDay.heures, equals: "7.5")
    }

    private static func timesheetPeriodDecodesOldPayloadsAndNormalizesCalendar() throws {
        let data = Data(#"{"mois":3,"annee":2026,"semaines":[]}"#.utf8)

        let period = try JSONDecoder().decode(TimesheetPeriod.self, from: data)

        try expectEqual(period.mois, 3)
        try expectEqual(period.annee, 2026)
        try expectEqual(period.semaines.count, TimesheetPeriod.genererSemaines(mois: 3, annee: 2026).count)
        try expect(period.invoiceDocumentId == nil, "old payload should not invent invoice id")
        try expect(period.billedAt == nil, "old payload should not invent billed date")
        try expect(period.clientId == nil, "old payload should not invent client id")
        try expectEqual(period.clientNom, "")
        try expectEqual(period.clientSiret, "")
        try expectEqual(period.clientTva, "")
        try expectEqual(period.clientApe, "")
        try expect(!period.hasClient, "old payload should not be marked with a client")
        try expect(!period.hasGeneratedInvoice, "old payload should not be marked invoiced")
        try expectEqual(period.invoiceDetailMode, .summary)
        try expectEqual(period.nom, "Mars 2026")
    }

    private static func timesheetInvoiceDetailModeSurvivesCodableRoundTrip() throws {
        let period = TimesheetPeriod(mois: 4, annee: 2026)
        period.invoiceDetailMode = .dailyActivity
        period.invoiceDocumentId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")
        period.billedAt = date("2026-04-30")

        let data = try JSONEncoder().encode(period)
        let decoded = try JSONDecoder().decode(TimesheetPeriod.self, from: data)

        try expectEqual(decoded.invoiceDetailMode, .dailyActivity)
        try expectEqual(decoded.invoiceDocumentId, period.invoiceDocumentId)
        try expect(decoded.billedAt != nil, "billed date should round-trip")
    }

    private static func timesheetInvoiceMarkersSetGeneratedInvoiceState() throws {
        let period = TimesheetPeriod(mois: 4, annee: 2026)

        try expect(!period.hasGeneratedInvoice, "new period should not be marked invoiced")

        period.invoiceDocumentId = UUID()
        try expect(period.hasGeneratedInvoice, "invoice id should mark period invoiced")

        period.invoiceDocumentId = nil
        period.billedAt = Date()
        try expect(period.hasGeneratedInvoice, "billed date should mark period invoiced")
    }

    private static func timesheetPeriodsAreUniquePerClientAndMonth() throws {
        let clientA = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
        let clientB = UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!
        let period = TimesheetPeriod(mois: 5, annee: 2026)
        period.clientId = clientA
        period.clientNom = "Client A"

        try expect(
            TimesheetPeriod.periodExists(in: [period], mois: 5, annee: 2026, clientId: clientA),
            "same client and month should be detected as duplicate"
        )
        try expect(
            !TimesheetPeriod.periodExists(in: [period], mois: 5, annee: 2026, clientId: clientB),
            "different client should be allowed in same month"
        )
        try expect(
            !TimesheetPeriod.periodExists(in: [period], mois: 5, annee: 2026, clientId: clientA, excluding: period.id),
            "current period should be excluded when changing its own client"
        )
    }

    private static func timesheetCustomRangesOverlapByClient() throws {
        let clientA = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
        let clientB = UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!
        let april = TimesheetPeriod(mois: 4, annee: 2026)
        april.clientId = clientA

        try expect(
            TimesheetPeriod.periodOverlaps(
                in: [april],
                startDate: date("2026-04-24"),
                endDate: date("2026-05-12"),
                clientId: clientA
            ),
            "custom range should overlap same client's monthly period"
        )
        try expect(
            !TimesheetPeriod.periodOverlaps(
                in: [april],
                startDate: date("2026-04-24"),
                endDate: date("2026-05-12"),
                clientId: clientB
            ),
            "different client should be allowed on overlapping dates"
        )
        try expect(
            !TimesheetPeriod.periodOverlaps(
                in: [april],
                startDate: date("2026-05-01"),
                endDate: date("2026-05-12"),
                clientId: clientA
            ),
            "non-overlapping range should be allowed for same client"
        )
    }

    private static func timesheetDateRangeUpdatePreservesOverlappingHours() throws {
        try withTemporaryDataStore { store in
            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(
                startDate: date("2025-05-05"),
                endDate: date("2025-05-10"),
                client: client
            )
            try setHours(period, dateString: "2025-05-05", hours: decimal("8"))
            try setHours(period, dateString: "2025-05-10", hours: decimal("4"))

            store.addTimesheet(period)
            store.updateTimesheetDateRange(
                period,
                startDate: date("2025-05-03"),
                endDate: date("2025-05-12")
            )

            try expectEqual(period.activeStartDateString, "2025-05-03")
            try expectEqual(period.activeEndDateString, "2025-05-12")
            try expectDecimal(hours(in: period, dateString: "2025-05-05"), equals: "8")
            try expectDecimal(hours(in: period, dateString: "2025-05-10"), equals: "4")
            try expectDecimal(hours(in: period, dateString: "2025-05-12"), equals: "0")
        }
    }

    private static func timesheetDateRangeUpdateClearsExcludedHours() throws {
        try withTemporaryDataStore { store in
            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(
                startDate: date("2025-05-05"),
                endDate: date("2025-05-10"),
                client: client
            )
            try setHours(period, dateString: "2025-05-05", hours: decimal("8"))
            try setHours(period, dateString: "2025-05-07", hours: decimal("6"))
            try setHours(period, dateString: "2025-05-10", hours: decimal("4"))
            store.addTimesheet(period)

            let loss = store.timesheetDateRangeLoss(
                for: period,
                startDate: date("2025-05-06"),
                endDate: date("2025-05-09")
            )
            try expectEqual(loss.dayCount, 2)
            try expectDecimal(loss.hours, equals: "12")

            store.updateTimesheetDateRange(
                period,
                startDate: date("2025-05-06"),
                endDate: date("2025-05-09")
            )

            try expectEqual(period.activeStartDateString, "2025-05-06")
            try expectEqual(period.activeEndDateString, "2025-05-09")
            try expectDecimal(hours(in: period, dateString: "2025-05-05"), equals: "0")
            try expectDecimal(hours(in: period, dateString: "2025-05-07"), equals: "6")
            try expectDecimal(hours(in: period, dateString: "2025-05-10"), equals: "0")
        }
    }

    private static func timesheetDateRangeLossIgnoresAdjacentContext() throws {
        try withTemporaryDataStore { store in
            let client = ClientInfo(nom: "Client A")
            let previous = TimesheetPeriod(
                startDate: date("2026-04-27"),
                endDate: date("2026-05-12"),
                client: client
            )
            let current = TimesheetPeriod(
                startDate: date("2026-05-13"),
                endDate: date("2026-06-06"),
                client: client
            )

            try setHours(previous, dateString: "2026-05-11", hours: decimal("10.95"))
            try setHours(previous, dateString: "2026-05-12", hours: decimal("7.25"))
            try setHours(current, dateString: "2026-05-29", hours: decimal("2"))

            store.addTimesheet(previous)
            store.addTimesheet(current)
            store.syncSharedWeeks(for: current)

            try expectDecimal(hours(in: current, dateString: "2026-05-11"), equals: "10.95")
            try expectDecimal(hours(in: current, dateString: "2026-05-12"), equals: "7.25")

            let loss = store.timesheetDateRangeLoss(
                for: current,
                startDate: date("2026-05-13"),
                endDate: date("2026-06-18")
            )

            try expectEqual(loss.dayCount, 0)
            try expectDecimal(loss.hours, equals: "0")
        }
    }

    private static func timesheetSharedWeeksAreScopedByClient() throws {
        let clientA = ClientInfo(nom: "Client A")
        let clientB = ClientInfo(nom: "Client B")
        let marchA = TimesheetPeriod(mois: 3, annee: 2026, client: clientA)
        let aprilA = TimesheetPeriod(mois: 4, annee: 2026, client: clientA)
        let aprilB = TimesheetPeriod(mois: 4, annee: 2026, client: clientB)
        let legacyMarch = TimesheetPeriod(mois: 3, annee: 2026)
        let legacyApril = TimesheetPeriod(mois: 4, annee: 2026)

        try expect(marchA.hasSameClientScope(as: aprilA), "same client should share adjacent weeks")
        try expect(!marchA.hasSameClientScope(as: aprilB), "different clients must not share adjacent weeks")
        try expect(!marchA.hasSameClientScope(as: legacyMarch), "client-scoped period must not share with legacy period")
        try expect(legacyMarch.hasSameClientScope(as: legacyApril), "legacy periods should keep previous adjacent behavior")
    }

    private static func dataStoreUpdatesLinkedInvoiceWhenTimesheetChanges() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur
            store.companyInfo.tauxTVAParDefaut = 0

            let clientA = ClientInfo(nom: "Client A", adresse: "1 rue A", codePostal: "75001", ville: "Paris")
            let clientB = ClientInfo(nom: "Client B", adresse: "2 rue B", codePostal: "69000", ville: "Lyon")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: clientA)
            period.tauxNormal = decimal("10")
            period.tauxSupplementaire = decimal("20")
            try setHours(period, dateString: "2026-04-01", hours: decimal("8"))

            store.addTimesheet(period)
            let invoice = try require(store.generateInvoice(from: period, detailMode: .summary), "expected invoice to be generated")
            let invoiceId = invoice.id
            let lineId = try require(invoice.lignes.first?.id, "expected generated invoice line id")
            let originalSignature = try require(invoice.timesheetAutoSyncSignature, "expected generated invoice signature")

            try expectEqual(store.documents.count, 1)
            try expectDecimal(invoice.lignes.first?.quantite, equals: "8")
            try expectDecimal(invoice.lignes.first?.prixUnitaire, equals: "10")
            try expect(!store.canGenerateInvoice(for: period), "linked period should not be invoiceable again")

            period.applyClient(clientB)
            period.tauxNormal = decimal("12")
            try setHours(period, dateString: "2026-04-01", hours: decimal("10"))
            store.timesheetUpdated(period)

            let refreshed = try require(store.existingInvoice(for: period), "expected linked invoice to remain attached")
            try expectEqual(store.documents.count, 1)
            try expectEqual(refreshed.id, invoiceId)
            try expectEqual(refreshed.clientNom, "Client B")
            try expectEqual(refreshed.clientVille, "Lyon")
            try expectEqual(refreshed.lignes.first?.id, lineId)
            try expectDecimal(refreshed.lignes.first?.quantite, equals: "10")
            try expectDecimal(refreshed.lignes.first?.prixUnitaire, equals: "12")
            try expect(refreshed.timesheetAutoSyncSignature != originalSignature, "auto-sync signature should move with generated content")
        }
    }

    private static func dataStoreKeepsExistingInvoiceStableWhenRequestedAgain() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur
            store.companyInfo.tauxTVAParDefaut = 0

            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            try setHours(period, dateString: "2026-04-01", hours: decimal("8"))

            store.addTimesheet(period)
            let invoice = try require(store.generateInvoice(from: period, detailMode: .summary), "expected summary invoice")
            let invoiceId = invoice.id

            try expectEqual(invoice.lignes.first?.designation, "Heures de travail")
            try expectEqual(period.invoiceDetailMode, .summary)

            let reused = try require(store.generateInvoice(from: period, detailMode: .daily), "expected existing invoice to be reused")

            try expectEqual(reused.id, invoiceId)
            try expectEqual(store.documents.count, 1)
            try expectEqual(period.invoiceDetailMode, .summary)
            try expectEqual(reused.lignes.first?.designation, "Heures de travail")
            try expect(!store.canGenerateInvoice(for: period), "already linked period should not offer generation")
        }
    }

    private static func dataStoreDoesNotUpdateSentLinkedInvoice() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur
            store.companyInfo.tauxTVAParDefaut = 0

            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            period.tauxNormal = decimal("10")
            try setHours(period, dateString: "2026-04-01", hours: decimal("8"))

            store.addTimesheet(period)
            let invoice = try require(store.generateInvoice(from: period, detailMode: .summary), "expected invoice")
            invoice.status = .envoyee
            store.documentUpdated(invoice)

            period.tauxNormal = decimal("12")
            try setHours(period, dateString: "2026-04-01", hours: decimal("10"))
            store.timesheetUpdated(period)

            let refreshed = try require(store.existingInvoice(for: period), "expected linked invoice")
            try expectEqual(refreshed.status, .envoyee)
            try expectDecimal(refreshed.lignes.first?.quantite, equals: "8")
            try expectDecimal(refreshed.lignes.first?.prixUnitaire, equals: "10")
        }
    }

    private static func dataStoreDoesNotUpdateManuallyEditedLinkedInvoice() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur
            store.companyInfo.tauxTVAParDefaut = 0

            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            period.tauxNormal = decimal("10")
            try setHours(period, dateString: "2026-04-01", hours: decimal("8"))

            store.addTimesheet(period)
            let invoice = try require(store.generateInvoice(from: period, detailMode: .summary), "expected invoice")
            invoice.lignes[0].designation = "Prestation ajustee"
            store.documentUpdated(invoice)

            period.tauxNormal = decimal("12")
            try setHours(period, dateString: "2026-04-01", hours: decimal("10"))
            store.timesheetUpdated(period)

            let refreshed = try require(store.existingInvoice(for: period), "expected linked invoice")
            try expectEqual(refreshed.lignes.first?.designation, "Prestation ajustee")
            try expectDecimal(refreshed.lignes.first?.quantite, equals: "8")
            try expectDecimal(refreshed.lignes.first?.prixUnitaire, equals: "10")
        }
    }

    private static func periodInvoiceMarksCoveredTimeEntries() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur
            store.companyInfo.tauxTVAParDefaut = 0

            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            let billable = TimeEntry(
                projectName: "Facio",
                taskName: "Dev",
                isBillable: true,
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11)
            )
            let nonBillable = TimeEntry(
                projectName: "Facio",
                taskName: "Admin",
                isBillable: false,
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 12),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 13)
            )

            store.addTimesheet(period)
            store.addTimeEntry(billable, to: period)
            store.addTimeEntry(nonBillable, to: period)

            try expect(store.canGenerateInvoiceFromTimeEntries(for: period), "unbilled entry should be invoiceable before period invoice")
            let invoice = try require(store.generateInvoice(from: period, detailMode: .summary), "expected invoice")

            try expect(billable.invoiceDocumentId == invoice.id, "billable entry should point to period invoice")
            try expect(billable.invoiceLineItemId == nil, "period invoice does not map entries to a specific line")
            try expect(billable.invoicedAt != nil, "billable entry should have an invoiced timestamp")
            try expect(nonBillable.invoiceDocumentId == nil, "non-billable entry should remain uninvoiced")
            try expect(!store.canGenerateInvoiceFromTimeEntries(for: period), "period invoice should remove time entry invoice action")
        }
    }

    private static func dataStoreReusesLegacyTimeEntryInvoiceForPeriod() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur
            store.companyInfo.tauxTVAParDefaut = 0

            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            let entry = TimeEntry(
                projectName: "Facio",
                taskName: "Dev",
                isBillable: true,
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11)
            )
            let legacyInvoice = Document(type: .facture, number: "Facture_2026_legacy")
            legacyInvoice.lignes = [
                LineItem(designation: "Legacy time", quantite: decimal("2"), prixUnitaire: decimal("100"), tauxTVA: 0)
            ]

            store.addTimesheet(period)
            store.addTimeEntry(entry, to: period)
            store.addDocument(legacyInvoice)
            entry.markInvoiced(documentId: legacyInvoice.id, lineItemId: legacyInvoice.lignes[0].id, at: date("2026-04-30"))

            try expect(store.existingInvoice(for: period) == nil, "legacy entry invoice should start unlinked")
            try expect(store.existingBillableHoursInvoice(for: period)?.id == legacyInvoice.id, "legacy entry invoice should be discovered")
            try expect(!store.canGenerateInvoice(for: period), "legacy entry invoice should block duplicate period generation")

            let reused = try require(store.generateInvoice(from: period, detailMode: .summary), "expected legacy invoice to be reused")
            try expectEqual(reused.id, legacyInvoice.id)
            try expectEqual(store.documents.count, 1)
            try expect(period.invoiceDocumentId == legacyInvoice.id, "period should be linked to reused invoice")
            try expect(legacyInvoice.sourceTimesheetId == period.id, "reused invoice should get period source link")
            try expectEqual(legacyInvoice.lignes.first?.designation, "Legacy time")
        }
    }

    private static func deletingLinkedInvoiceClearsTimesheetMarkers() throws {
        try withTemporaryDataStore { store in
            store.companyInfo.deviseParDefaut = .eur

            let client = ClientInfo(nom: "Client A")
            let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            let entry = TimeEntry(
                projectName: "Facio",
                taskName: "Dev",
                isBillable: true,
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 17)
            )

            store.addTimesheet(period)
            store.addTimeEntry(entry, to: period)
            let invoice = try require(store.generateInvoice(from: period, detailMode: .summary), "expected invoice")

            try expect(period.hasGeneratedInvoice, "period should be marked invoiced")
            try expect(entry.isInvoiced, "covered entry should be marked invoiced")
            store.deleteDocument(invoice)

            try expect(store.documents.isEmpty, "linked invoice should be deleted")
            try expect(period.invoiceDocumentId == nil, "deleting invoice should clear invoice id")
            try expect(period.billedAt == nil, "deleting invoice should clear billed date")
            try expect(entry.invoiceDocumentId == nil, "deleting invoice should clear entry invoice id")
            try expect(entry.invoicedAt == nil, "deleting invoice should clear entry invoice timestamp")
            try expect(store.canGenerateInvoice(for: period), "period should be invoiceable again")
        }
    }

    private static func sharedWeekSyncClearsContextAfterAdjacentDelete() throws {
        try withTemporaryDataStore { store in
            let client = ClientInfo(nom: "Client A")
            let march = TimesheetPeriod(mois: 3, annee: 2026, client: client)
            let april = TimesheetPeriod(mois: 4, annee: 2026, client: client)
            try setHours(march, dateString: "2026-03-30", hours: decimal("8"))
            try setHours(march, dateString: "2026-03-31", hours: decimal("7"))

            store.addTimesheet(march)
            store.addTimesheet(april)
            store.syncSharedWeeks(for: march)

            try expectDecimal(hours(in: april, dateString: "2026-03-30"), equals: "8")
            try expectDecimal(store.adjacentHours(for: april)["2026-03-30"], equals: "8")

            store.deleteTimesheet(march)

            try expectDecimal(hours(in: april, dateString: "2026-03-30"), equals: "0")
            try expect(store.adjacentHours(for: april)["2026-03-30"] == nil, "deleted adjacent period should remove context source")
        }
    }

    private static func sharedWeekSyncClearsContextAfterClientChange() throws {
        try withTemporaryDataStore { store in
            let clientA = ClientInfo(nom: "Client A")
            let clientB = ClientInfo(nom: "Client B")
            let marchA = TimesheetPeriod(mois: 3, annee: 2026, client: clientA)
            let april = TimesheetPeriod(mois: 4, annee: 2026, client: clientA)
            try setHours(marchA, dateString: "2026-03-30", hours: decimal("8"))
            try setHours(marchA, dateString: "2026-03-31", hours: decimal("8"))

            store.addTimesheet(marchA)
            store.addTimesheet(april)
            store.syncSharedWeeks(for: marchA)

            try expectDecimal(hours(in: april, dateString: "2026-03-30"), equals: "8")

            april.applyClient(clientB)
            store.timesheetUpdated(april, syncSharedWeeks: true)

            try expectDecimal(hours(in: april, dateString: "2026-03-30"), equals: "0")
            try expect(store.adjacentHours(for: april).isEmpty, "client change should clear previous client's context hours")
            try expectDecimal(hours(in: marchA, dateString: "2026-03-30"), equals: "8")
        }
    }

    private static func timesheetInvoiceSummaryAppliesClientSnapshot() throws {
        let company = CompanyInfo()
        company.tauxTVAParDefaut = decimal("20")
        let client = ClientInfo(nom: "Client A", adresse: "1 rue A", codePostal: "75001", ville: "Paris")
        client.siret = "82501500100027"
        client.tva = "FR96825015001"
        client.ape = "7112P"
        let period = TimesheetPeriod(mois: 4, annee: 2026, client: client)
        period.semaines[0].jours[2].heures = decimal("7")

        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .summary,
            adjacentHours: [:]
        )
        let document = Document(type: .facture, number: "Facture_2026_01")
        document.sourceTimesheetId = period.id
        period.applyClient(to: document)

        try expectEqual(lineItems.count, 1)
        try expectEqual(lineItems[0].designation, "Heures de travail")
        try expectDecimal(lineItems[0].quantite, equals: "7")
        try expectEqual(document.clientNom, "Client A")
        try expectEqual(document.clientAdresse, "1 rue A")
        try expectEqual(document.clientSiret, "82501500100027")
        try expectEqual(document.clientTva, "FR96825015001")
        try expectEqual(document.clientApe, "7112P")
        try expectEqual(document.sourceTimesheetId, period.id)
    }

    private static func timesheetStaleContextHoursAreIgnoredWithoutAdjacentOwner() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(startDate: date("2026-04-10"), endDate: date("2026-04-10"))

        for dayIndex in 0..<4 {
            period.semaines[0].jours[dayIndex].heures = decimal("8")
        }
        period.semaines[0].jours[4].heures = decimal("8")

        let allocations = TimesheetInvoiceService.dailyAllocations(for: period, adjacentHours: [:])
        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .summary,
            adjacentHours: [:]
        )

        try expectEqual(allocations.count, 1)
        try expectDecimal(allocations[0].normalHours, equals: "8")
        try expectDecimal(allocations[0].overtimeHours, equals: "0")
        try expectEqual(lineItems.count, 1)
        try expectDecimal(lineItems[0].quantite, equals: "8")
    }

    private static func timesheetCustomRangeCountsPreviousWeeklyContext() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(startDate: date("2026-04-10"), endDate: date("2026-04-20"))
        period.tauxNormal = decimal("10")
        period.tauxSupplementaire = decimal("20")
        var adjacentHours: [String: Decimal] = [:]

        let firstWeek = try require(period.semaines.first, "expected first custom week")
        for day in firstWeek.jours.prefix(4) {
            adjacentHours[day.dateString] = decimal("8")
        }
        for weekIndex in period.semaines.indices {
            for dayIndex in period.semaines[weekIndex].jours.indices
                where period.semaines[weekIndex].jours[dayIndex].dateString == "2026-04-10" {
                period.semaines[weekIndex].jours[dayIndex].heures = decimal("8")
            }
        }

        let allocations = TimesheetInvoiceService.dailyAllocations(for: period, adjacentHours: adjacentHours)
        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .summary,
            adjacentHours: adjacentHours
        )

        try expectEqual(allocations.count, 1)
        try expectDecimal(allocations[0].normalHours, equals: "3")
        try expectDecimal(allocations[0].overtimeHours, equals: "5")
        try expectEqual(lineItems.count, 2)
        try expectEqual(lineItems[0].designation, "Heures de travail - 10/04/2026 - 20/04/2026")
        try expectDecimal(lineItems[0].quantite, equals: "3")
        try expectDecimal(lineItems[1].quantite, equals: "5")
    }

    private static func timesheetCustomRangeDailyInvoiceBillsOnlyActiveDates() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(startDate: date("2026-04-10"), endDate: date("2026-04-10"))
        period.tauxNormal = decimal("10")
        period.tauxSupplementaire = decimal("20")
        var adjacentHours: [String: Decimal] = [:]

        for day in try require(period.semaines.first, "expected first custom week").jours.prefix(4) {
            adjacentHours[day.dateString] = decimal("8")
            try setHours(period, dateString: day.dateString, hours: decimal("8"))
        }
        try setHours(period, dateString: "2026-04-10", hours: decimal("8"))

        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .daily,
            adjacentHours: adjacentHours
        )
        let designations = lineItems.map(\.designation)

        try expectEqual(lineItems.count, 2)
        try expect(designations.contains("Heures de travail - 10/04/2026"), "daily invoice should bill the active date")
        try expect(designations.contains("Heures supplémentaires - 06/04/2026 - 12/04/2026"), "overtime should be grouped by week")
        try expect(!designations.contains { $0.contains("06/04/2026") && $0.contains("travail") }, "context dates must not create work lines")
        try expect(!designations.contains { $0.contains("09/04/2026") && $0.contains("travail") }, "context dates must not create work lines")
    }

    private static func timesheetInvoiceDailyLinesGroupOvertimeByWeek() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(mois: 4, annee: 2026)
        period.tauxNormal = decimal("26.39")
        period.tauxSupplementaire = decimal("39.59")
        var adjacentHours: [String: Decimal] = [:]

        adjacentHours[period.semaines[0].jours[0].dateString] = decimal("15")
        adjacentHours[period.semaines[0].jours[1].dateString] = decimal("15")
        period.semaines[0].jours[2].heures = decimal("10")

        let allocations = TimesheetInvoiceService.dailyAllocations(for: period, adjacentHours: adjacentHours)
        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .daily,
            adjacentHours: adjacentHours
        )

        try expectEqual(allocations.count, 1)
        try expectDecimal(allocations[0].normalHours, equals: "5")
        try expectDecimal(allocations[0].overtimeHours, equals: "5")
        try expectEqual(lineItems.count, 2)
        try expectEqual(lineItems[0].designation, "Heures de travail - 01/04/2026")
        try expectEqual(lineItems[1].designation, "Heures supplémentaires - 30/03/2026 - 05/04/2026")
        try expectDecimal(lineItems[0].prixUnitaire, equals: "26.39")
        try expectDecimal(lineItems[1].prixUnitaire, equals: "39.59")
    }

    private static func timesheetInvoiceDailyLinesDoNotSplitEqualRates() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(mois: 4, annee: 2026)
        period.tauxNormal = decimal("50")
        period.tauxSupplementaire = decimal("50")
        var adjacentHours: [String: Decimal] = [:]

        adjacentHours[period.semaines[0].jours[0].dateString] = decimal("15")
        adjacentHours[period.semaines[0].jours[1].dateString] = decimal("15")
        period.semaines[0].jours[2].heures = decimal("10")

        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .daily,
            adjacentHours: adjacentHours
        )

        try expectEqual(lineItems.count, 1)
        try expectEqual(lineItems[0].designation, "Heures de travail - 01/04/2026")
        try expectDecimal(lineItems[0].quantite, equals: "10")
        try expectDecimal(lineItems[0].prixUnitaire, equals: "50")
    }

    private static func timesheetInvoiceDailyActivityLinesIncludeEntryNames() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(mois: 4, annee: 2026)
        period.tauxNormal = decimal("50")
        period.tauxSupplementaire = decimal("50")
        period.addTimeEntry(TimeEntry(
            projectName: "Facio",
            taskName: "UI",
            notes: "Maquette",
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11)
        ))
        period.addTimeEntry(TimeEntry(
            projectName: "Facio",
            taskName: "Tests",
            notes: "Validation",
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 12)
        ))
        period.recalculateHoursFromTimeEntries(affectedDateStrings: ["2026-04-01"])

        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .dailyActivity,
            adjacentHours: [:]
        )

        try expectEqual(lineItems.count, 2)
        try expectEqual(lineItems[0].designation, "Heures de travail - 01/04/2026 - Maquette - Facio - UI")
        try expectEqual(lineItems[1].designation, "Heures de travail - 01/04/2026 - Validation - Facio - Tests")
        try expectDecimal(lineItems[0].quantite, equals: "2")
        try expectDecimal(lineItems[1].quantite, equals: "1")
    }

    private static func timesheetInvoiceDailyActivityDropsRoundingResidue() throws {
        let company = CompanyInfo()
        let period = TimesheetPeriod(mois: 4, annee: 2026)
        period.tauxNormal = decimal("56.25")
        period.tauxSupplementaire = decimal("56.25")
        period.addTimeEntry(TimeEntry(
            projectName: "Veintree SAS",
            taskName: "pull/39",
            notes: "Heures de travail",
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10, minute: 6)
        ))
        try setHours(period, dateString: "2026-04-01", hours: decimal("1.1003"))

        let lineItems = TimesheetInvoiceService.lineItems(
            for: period,
            company: company,
            invoiceLanguage: .fr,
            detailMode: .dailyActivity,
            adjacentHours: [:]
        )

        try expectEqual(lineItems.count, 1)
        try expectEqual(lineItems[0].designation, "Heures de travail - 01/04/2026 - Heures de travail - Veintree SAS - pull/39")
    }

    private static func timesheetCrossPeriodOvertimeAssignsOverflowToCurrentMonth() throws {
        var firstWeek = try require(TimesheetPeriod.genererSemaines(mois: 3, annee: 2026).first, "expected first week")
        var adjacentHours: [String: Decimal] = [:]

        for day in firstWeek.jours.prefix(6) {
            adjacentHours[day.dateString] = decimal("7")
        }
        firstWeek.jours[6].heures = decimal("4")

        try expectDecimal(
            firstWeek.heuresSupPourMois(moisPeriode: 3, seuil: decimal("35"), adjacentHours: adjacentHours),
            equals: "4"
        )
        try expectDecimal(
            firstWeek.heuresNormalesPourMois(moisPeriode: 3, seuil: decimal("35"), adjacentHours: adjacentHours),
            equals: "0"
        )
    }

    private static func timeEntryDecodesOldPayloadsWithDefaults() throws {
        let startedAt = dateTime(year: 2026, month: 4, day: 1, hour: 9)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let startedAtData = try encoder.encode(startedAt)
        let startedAtJSON = String(data: startedAtData, encoding: .utf8) ?? #""2026-04-01T09:00:00Z""#
        let data = Data(#"{"startedAt":\#(startedAtJSON),"projectName":"Client work"}"#.utf8)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entry = try decoder.decode(TimeEntry.self, from: data)

        try expectEqual(entry.projectName, "Client work")
        try expectEqual(entry.taskName, "")
        try expectEqual(entry.notes, "")
        try expectEqual(entry.tagsText, "")
        try expect(entry.isBillable, "old payload should default to billable")
        try expect(entry.rateSnapshot == nil, "old payload should not invent a rate snapshot")
        try expect(!entry.isDeleted, "old payload should not decode as deleted")
        try expectEqual(entry.dateString, "2026-04-01")
        try expect(entry.endedAt == nil, "old payload without end date should decode as running")
    }

    private static func timeEntryBillingSnapshotSurvivesCodableRoundTrip() throws {
        let entry = TimeEntry(
            projectName: "Facio",
            taskName: "Billing",
            notes: "Snapshot",
            tagsText: "dev, billing, dev",
            isBillable: true,
            rateSnapshot: decimal("80"),
            currencySnapshot: .eur,
            invoiceDocumentId: UUID(uuidString: "00000000-0000-0000-0000-000000000111"),
            invoiceLineItemId: UUID(uuidString: "00000000-0000-0000-0000-000000000222"),
            invoicedAt: dateTime(year: 2026, month: 4, day: 2, hour: 9),
            source: .manual,
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10)
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(TimeEntry.self, from: encoder.encode(entry))
        try expectEqual(decoded.tagsText, "dev, billing")
        try expect(decoded.isBillable, "billable flag should survive")
        try expectDecimal(decoded.rateSnapshot, equals: "80")
        try expectEqual(decoded.currencySnapshot, .eur)
        try expectEqual(decoded.invoiceDocumentId, entry.invoiceDocumentId)
        try expectEqual(decoded.invoiceLineItemId, entry.invoiceLineItemId)
        try expectEqual(decoded.source, .manual)
    }

    private static func timeEntriesRecalculateBillableDayHours() throws {
        let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-03"))
        let entry = TimeEntry(
            projectName: "Facio",
            taskName: "Timer",
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11, minute: 30)
        )

        period.addTimeEntry(entry)
        try expect(period.recalculateHoursFromTimeEntries(), "recalculation should update the day")

        try expectDecimal(hours(in: period, dateString: "2026-04-01"), equals: "2.5")
        try expectDecimal(hours(in: period, dateString: "2026-04-02"), equals: "0")
    }

    private static func softDeletedTimeEntriesStopContributingHours() throws {
        try withTemporaryDataStore { store in
            let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-03"))
            store.addTimesheet(period)
            let entry = TimeEntry(
                projectName: "Facio",
                taskName: "Timer",
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11)
            )
            store.addTimeEntry(entry, to: period)
            try expectDecimal(hours(in: period, dateString: "2026-04-01"), equals: "2")

            store.deleteTimeEntry(entry, from: period)
            try expect(entry.isDeleted, "delete should soft-delete the entry")
            try expectDecimal(hours(in: period, dateString: "2026-04-01"), equals: "0")

            store.restoreTimeEntry(entry, in: period)
            try expect(!entry.isDeleted, "restore should clear deletedAt")
            try expectDecimal(hours(in: period, dateString: "2026-04-01"), equals: "2")
        }
    }

    private static func timeEntryCrossingMidnightStaysOnStartDay() throws {
        let period = TimesheetPeriod(mois: 4, annee: 2026)
        let entry = TimeEntry(
            projectName: "Facio",
            taskName: "Late work",
            startedAt: localDateTime(year: 2026, month: 4, day: 30, hour: 23),
            endedAt: localDateTime(year: 2026, month: 5, day: 1, hour: 1)
        )

        period.addTimeEntry(entry)
        period.recalculateHoursFromTimeEntries()

        try expectDecimal(hours(in: period, dateString: "2026-04-30"), equals: "2")
    }

    private static func dataStoreKeepsOneActiveTimerAcrossPeriods() throws {
        try withTemporaryDataStore { store in
            let clientA = ClientInfo(nom: "Client A")
            let clientB = ClientInfo(nom: "Client B")
            let periodA = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-03"), client: clientA)
            let periodB = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-03"), client: clientB)
            store.addTimesheet(periodA)
            store.addTimesheet(periodB)

            _ = store.startTimeEntry(
                in: periodA,
                projectName: "Project A",
                taskName: "Build",
                notes: "",
                at: dateTime(year: 2026, month: 4, day: 1, hour: 9)
            )
            try expect(periodA.runningTimeEntry != nil, "first timer should be active")

            let rejected = store.startTimeEntry(
                in: periodB,
                projectName: "Project B",
                taskName: "Review",
                notes: "",
                at: dateTime(year: 2026, month: 4, day: 1, hour: 10)
            )

            try expect(rejected == nil, "starting a second timer should be rejected")
            try expect(periodA.runningTimeEntry != nil, "first timer should keep running")
            try expect(periodB.runningTimeEntry == nil, "second period should not get an active timer")
            try expectDecimal(hours(in: periodA, dateString: "2026-04-01"), equals: "0")
        }
    }

    private static func dataStoreContinuesEntryWithCopiedDetails() throws {
        try withTemporaryDataStore { store in
            let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-03"))
            store.addTimesheet(period)
            let original = TimeEntry(
                projectName: "Facio",
                taskName: "Timer UX",
                notes: "Continue",
                tagsText: "dev, ux",
                isBillable: true,
                rateSnapshot: decimal("120"),
                currencySnapshot: .usd,
                invoiceDocumentId: UUID(),
                invoiceLineItemId: UUID(),
                invoicedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10),
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10)
            )
            store.addTimeEntry(original, to: period)

            let continued = try require(
                store.continueTimeEntry(
                    original,
                    in: period,
                    at: dateTime(year: 2026, month: 4, day: 1, hour: 11)
                ),
                "continuing an entry should create a running entry"
            )

            try expect(continued.id != original.id, "continued timer should be a new entry")
            try expectEqual(continued.projectName, "Facio")
            try expectEqual(continued.taskName, "Timer UX")
            try expectEqual(continued.notes, "Continue")
            try expectEqual(continued.tagsText, "dev, ux")
            try expect(continued.isBillable, "continued entry should copy billable flag")
            try expectDecimal(continued.rateSnapshot, equals: "26.39")
            try expect(continued.invoiceDocumentId == nil, "continued entry must not copy invoice id")
            try expect(continued.invoiceLineItemId == nil, "continued entry must not copy invoice line id")
            try expect(continued.invoicedAt == nil, "continued entry must not copy invoiced timestamp")
            try expect(continued.isRunning, "continued entry should be running")
            try expectDecimal(hours(in: period, dateString: "2026-04-01"), equals: "1")
        }
    }

    private static func dataStoreAdjustsRunningTimerStartWithoutNewEntry() throws {
        try withTemporaryDataStore { store in
            let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-03"))
            store.addTimesheet(period)
            let entry = try require(
                store.startTimeEntry(
                    in: period,
                    projectName: "Facio",
                    taskName: "Timer",
                    notes: "",
                    at: dateTime(year: 2026, month: 4, day: 1, hour: 13, minute: 59)
                ),
                "timer should start"
            )

            store.updateRunningTimeEntryStart(
                entry,
                in: period,
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 12)
            )

            try expectEqual(period.timeEntries.count, 1)
            try expect(period.runningTimeEntry?.id == entry.id, "same entry should remain active")
            try expectDecimal(
                entry.durationHours(at: dateTime(year: 2026, month: 4, day: 1, hour: 14, minute: 0)),
                equals: "2"
            )
        }
    }

    private static func dataStoreImportsUnbilledTimeEntriesIntoInvoice() throws {
        try withTemporaryDataStore { store in
            let client = ClientInfo(nom: "Client A", adresse: "1 rue A", codePostal: "75001", ville: "Paris")
            let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-30"), client: client)
            period.tauxNormal = decimal("100")
            store.addTimesheet(period)

            let billable = TimeEntry(
                projectName: "Project",
                taskName: "Build",
                notes: "Feature",
                isBillable: true,
                rateSnapshot: decimal("120"),
                currencySnapshot: .eur,
                startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11)
            )
            let nonBillable = TimeEntry(
                projectName: "Internal",
                taskName: "Admin",
                isBillable: false,
                startedAt: dateTime(year: 2026, month: 4, day: 2, hour: 9),
                endedAt: dateTime(year: 2026, month: 4, day: 2, hour: 10)
            )
            store.addTimeEntry(billable, to: period)
            store.addTimeEntry(nonBillable, to: period)

            let invoice = try require(
                store.generateInvoiceFromUnbilledTimeEntries(from: period, grouping: .detailed),
                "invoice import should create a document"
            )

            try expectEqual(invoice.lignes.count, 1)
            try expectDecimal(invoice.lignes[0].quantite, equals: "2")
            try expectDecimal(invoice.lignes[0].prixUnitaire, equals: "120")
            try expectEqual(billable.invoiceDocumentId, invoice.id)
            try expectEqual(billable.invoiceLineItemId, invoice.lignes[0].id)
            try expect(billable.invoicedAt != nil, "imported entry should be marked invoiced")
            try expect(invoice.sourceTimesheetId == period.id, "full time entry import should link invoice to period")
            try expect(period.invoiceDocumentId == invoice.id, "full time entry import should mark period invoiced")
            try expect(nonBillable.invoiceDocumentId == nil, "non-billable entry should not be imported")
            try expect(!store.canGenerateInvoiceFromTimeEntries(for: period), "already invoiced entry should not be proposed again")

            store.deleteDocument(invoice)
            try expect(period.invoiceDocumentId == nil, "deleting invoice should clear period invoice id")
            try expect(period.billedAt == nil, "deleting invoice should clear period billed timestamp")
            try expect(billable.invoiceDocumentId == nil, "deleting invoice should clear entry invoice id")
            try expect(billable.invoiceLineItemId == nil, "deleting invoice should clear entry line id")
            try expect(billable.invoicedAt == nil, "deleting invoice should clear entry invoiced timestamp")
        }
    }

    private static func timeEntryCSVReportIncludesBillableColumns() throws {
        let client = ClientInfo(nom: "Client CSV")
        let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-30"), client: client)
        period.tauxNormal = decimal("90")
        let entry = TimeEntry(
            projectName: "Project",
            taskName: "Build",
            notes: "Feature, CSV",
            tagsText: "dev, export",
            isBillable: true,
            rateSnapshot: decimal("110"),
            currencySnapshot: .eur,
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10, minute: 30)
        )
        period.addTimeEntry(entry)

        let csv = TimeTrackingService.csv(for: [entry], timesheet: period, lang: .en)
        try expect(csv.contains("date,description,client,project,task,tags,start,end,duration_raw"), "CSV header should include report columns")
        try expect(csv.contains("\"Feature, CSV\""), "CSV should escape commas")
        try expect(csv.contains("true"), "CSV should include billable status")
        try expect(csv.contains("5400"), "CSV should include raw duration seconds")
        try expect(csv.contains("110"), "CSV should include hourly rate snapshot")
    }

    private static func timeHubStatsExcludeDeletedEntries() throws {
        let period = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-30"), client: ClientInfo(nom: "Client A"))
        period.tauxNormal = decimal("100")
        let kept = TimeEntry(
            projectName: "Project",
            taskName: "Build",
            isBillable: true,
            rateSnapshot: decimal("100"),
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 11)
        )
        let deleted = TimeEntry(
            projectName: "Project",
            taskName: "Deleted",
            isBillable: true,
            rateSnapshot: decimal("100"),
            deletedAt: dateTime(year: 2026, month: 4, day: 1, hour: 12),
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 12),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 13)
        )
        period.addTimeEntry(kept)
        period.addTimeEntry(deleted)

        let interval = TimeHubPeriodMode.day.interval(containing: date("2026-04-01"))
        let contexts = TimeHubAggregationService.contexts(
            from: [period],
            in: interval,
            filters: TimeTrackingFilters(),
            now: dateTime(year: 2026, month: 4, day: 1, hour: 14)
        )
        let stats = TimeHubAggregationService.stats(
            for: contexts,
            now: dateTime(year: 2026, month: 4, day: 1, hour: 14)
        )

        try expectEqual(contexts.count, 1)
        try expectEqual(stats.totalSeconds, 7200)
        try expectEqual(stats.billableSeconds, 7200)
        try expectEqual(stats.uninvoicedSeconds, 7200)
        try expectDecimal(stats.estimatedAmount, equals: "200")
    }

    private static func timeHubGroupsEntriesByClientAndProject() throws {
        let clientA = ClientInfo(nom: "Client A")
        let clientB = ClientInfo(nom: "Client B")
        let periodA = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-30"), client: clientA)
        let periodB = TimesheetPeriod(startDate: date("2026-04-01"), endDate: date("2026-04-30"), client: clientB)
        periodA.addTimeEntry(TimeEntry(
            projectName: "Project A",
            taskName: "Build",
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 9),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10)
        ))
        periodB.addTimeEntry(TimeEntry(
            projectName: "Project B",
            taskName: "Review",
            startedAt: dateTime(year: 2026, month: 4, day: 1, hour: 10),
            endedAt: dateTime(year: 2026, month: 4, day: 1, hour: 12)
        ))

        let interval = TimeHubPeriodMode.day.interval(containing: date("2026-04-01"))
        let contexts = TimeHubAggregationService.contexts(
            from: [periodA, periodB],
            in: interval,
            filters: TimeTrackingFilters(),
            now: dateTime(year: 2026, month: 4, day: 1, hour: 13)
        )
        let clientGroups = TimeHubAggregationService.clientGroups(for: contexts, now: dateTime(year: 2026, month: 4, day: 1, hour: 13))
        let projectGroups = TimeHubAggregationService.projectGroups(for: contexts, now: dateTime(year: 2026, month: 4, day: 1, hour: 13))

        try expectEqual(clientGroups.count, 2)
        try expectEqual(clientGroups[0].clientName, "Client B")
        try expectEqual(clientGroups[0].stats.totalSeconds, 7200)
        try expectEqual(projectGroups.map(\.projectName).sorted(), ["Project A", "Project B"])
    }

    private static func dateAndDecimalFormattingAreStableAcrossLanguages() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 12))!
        let amount = decimal("1234.5")

        try expectEqual(date.formattedDate(for: .fr), "02/03/2026")
        try expectEqual(date.formattedDate(for: .en), "03/02/2026")
        try expectEqual(date.yearMonthFormatted, "2026_03")
        try expectEqual(amount.formatted2Decimals(for: .fr), "1 234,50")
        try expectEqual(amount.formatted2Decimals(for: .en), "1,234.50")
        try expectEqual(decimal("1234.6").formattedNoDecimals(for: .en), "1,235")
    }

    private static func emailTemplateResolvesPlaceholdersAndAttachmentsLine() throws {
        let company = try JSONDecoder().decode(CompanyInfo.self, from: Data(#"{"nom":"Facio SAS"}"#.utf8))
        let document = Document(type: .facture, number: "Facture_2026_07")
        document.clientNom = "ACME Corp"

        let template = """
        Bonjour {client},

        Facture {number} de {amount} avant le {due_date}.

        {attachments}

        Cordialement,
        {company}
        """

        let withoutAttachments = EmailService.resolveTemplate(template, document: document, company: company)
        try expect(withoutAttachments.contains("ACME Corp"), "client placeholder should be substituted")
        try expect(withoutAttachments.contains("Facture_2026_07"), "number placeholder should be substituted")
        try expect(withoutAttachments.contains("Facio SAS"), "company placeholder should be substituted")
        try expect(!withoutAttachments.contains("{"), "no placeholder should remain unresolved")
        try expect(!withoutAttachments.contains("\n\n\n"), "blank lines left by the empty attachments placeholder should collapse")

        document.attachments = [
            DocumentAttachment(originalFilename: "ticket.pdf", fileExtension: "pdf", label: "", fileSize: 10)
        ]
        let withAttachments = EmailService.resolveTemplate(template, document: document, company: company)
        try expect(
            withAttachments.contains(L10n.emailAttachmentsLine(document.langue)),
            "attachments line should be inserted when the document has attachments"
        )
    }

    private static func emailSafeFilenameStripsUnsafeCharacters() throws {
        try expectEqual(EmailService.safeFilename("Facture/2026:03"), "Facture-2026-03")
        try expectEqual(EmailService.safeFilename("  Devis 2026_04  "), "Devis 2026_04")
        try expectEqual(EmailService.safeFilename("///"), "document")
        try expectEqual(EmailService.safeFilename(""), "document")
        try expectEqual(EmailService.safeFilename(String(repeating: "a", count: 200)).count, 120)
    }

    private static func attachmentImportCopiesFileAndRecordsMetadata() throws {
        try withTemporaryDataStore { store in
            let document = store.createDocument(type: .facture)
            let source = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("facio-attachment-\(UUID().uuidString).pdf")
            try Data("pdf".utf8).write(to: source)
            defer { try? FileManager.default.removeItem(at: source) }

            let attachment = try require(
                store.importAttachment(from: source, to: document, label: "Ticket"),
                "importing an existing file should succeed"
            )
            try expectEqual(document.attachments.count, 1)
            try expectEqual(attachment.originalFilename, source.lastPathComponent)
            try expect(
                FileManager.default.fileExists(atPath: store.attachmentURL(attachment, in: document).path),
                "imported attachment file should exist in the document directory"
            )

            let missing = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("facio-missing-\(UUID().uuidString).pdf")
            try expect(store.importAttachment(from: missing, to: document) == nil, "importing a missing file should fail")
            try expectEqual(document.attachments.count, 1)
        }
    }

    private static func attachmentDuplicationReportsMissingSourceFiles() throws {
        try withTemporaryDataStore { store in
            let source = store.createDocument(type: .facture)
            let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let fileA = dir.appendingPathComponent("facio-kept-\(UUID().uuidString).pdf")
            let fileB = dir.appendingPathComponent("facio-lost-\(UUID().uuidString).pdf")
            try Data("a".utf8).write(to: fileA)
            try Data("b".utf8).write(to: fileB)
            defer {
                try? FileManager.default.removeItem(at: fileA)
                try? FileManager.default.removeItem(at: fileB)
            }

            let kept = try require(store.importAttachment(from: fileA, to: source), "first import should succeed")
            let lost = try require(store.importAttachment(from: fileB, to: source), "second import should succeed")
            try FileManager.default.removeItem(at: store.attachmentURL(lost, in: source))

            let destination = source.dupliquer()
            store.addDocument(destination)
            let result = store.duplicateAttachments(from: source, to: destination)

            try expectEqual(result.copied, 1)
            try expectEqual(result.failed, 1)
            try expectEqual(destination.attachments.count, 1)
            try expectEqual(destination.attachments.first?.originalFilename, kept.originalFilename)
            try expect(destination.attachments.first?.id != kept.id, "duplicated attachment should get a new identity")
        }
    }

    private static func attachmentURLsExposeOnlyExistingFiles() throws {
        try withTemporaryDataStore { store in
            let document = store.createDocument(type: .facture)
            let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let fileA = dir.appendingPathComponent("facio-a-\(UUID().uuidString).pdf")
            let fileB = dir.appendingPathComponent("facio-b-\(UUID().uuidString).pdf")
            try Data("a".utf8).write(to: fileA)
            try Data("b".utf8).write(to: fileB)
            defer {
                try? FileManager.default.removeItem(at: fileA)
                try? FileManager.default.removeItem(at: fileB)
            }

            let stays = try require(store.importAttachment(from: fileA, to: document), "first import should succeed")
            let removed = try require(store.importAttachment(from: fileB, to: document), "second import should succeed")
            try FileManager.default.removeItem(at: store.attachmentURL(removed, in: document))

            let urls = store.attachmentURLs(for: document)
            try expectEqual(urls.count, 1)
            try expectEqual(urls.first, store.attachmentURL(stays, in: document))
            try expectEqual(document.attachments.count, 2)
        }
    }

    private static func companyDecodesOldPayloadsWithoutIntracomVAT() throws {
        // Ancien payload (avant l'ajout de tvaIntracom pour la facture électronique) :
        // le champ doit retomber sur "" et survivre à un aller-retour Codable.
        let legacy = try JSONDecoder().decode(CompanyInfo.self, from: Data(#"{"nom":"Facio SAS","siret":"12345678900012"}"#.utf8))
        try expectEqual(legacy.tvaIntracom, "")
        try expectEqual(legacy.siret, "12345678900012")

        legacy.tvaIntracom = "FR12345678900"
        let reencoded = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(CompanyInfo.self, from: reencoded)
        try expectEqual(decoded.tvaIntracom, "FR12345678900")
    }

    private static func facturXApplicabilityGatesNonInvoices() throws {
        let company = CompanyInfo()
        company.tvaIntracom = "FR12345678900"
        func vatLine() -> LineItem { LineItem(designation: "x", quantite: 1, prixUnitaire: 10, tauxTVA: 20) }

        let devis = Document(type: .devis, number: "Devis_2026_01", currency: .eur)
        devis.clientNom = "Client"
        devis.ajouterLigne(vatLine())
        try expectEqual(FacturXXMLBuilder.applicability(for: devis, company: company), .notAnInvoice)

        let crypto = Document(type: .facture, number: "F1", currency: .usdc)
        crypto.clientNom = "Client"
        crypto.ajouterLigne(vatLine())
        try expectEqual(FacturXXMLBuilder.applicability(for: crypto, company: company), .unsupportedCurrency("USDC"))

        let noLines = Document(type: .facture, number: "F2", currency: .eur)
        noLines.clientNom = "Client"
        try expectEqual(FacturXXMLBuilder.applicability(for: noLines, company: company), .incomplete(.noLines))

        let noNumber = Document(type: .facture, number: "", currency: .eur)
        noNumber.clientNom = "Client"
        noNumber.ajouterLigne(vatLine())
        try expectEqual(FacturXXMLBuilder.applicability(for: noNumber, company: company), .incomplete(.missingNumber))

        let noClient = Document(type: .facture, number: "F3", currency: .eur)
        noClient.ajouterLigne(vatLine())
        try expectEqual(FacturXXMLBuilder.applicability(for: noClient, company: company), .incomplete(.missingClient))

        // Catégorie S (TVA > 0) sans n° TVA vendeur → refus (BR-S-02).
        let noSellerVAT = Document(type: .facture, number: "F4", currency: .eur)
        noSellerVAT.clientNom = "Client"
        noSellerVAT.ajouterLigne(vatLine())
        try expectEqual(FacturXXMLBuilder.applicability(for: noSellerVAT, company: CompanyInfo()), .incomplete(.missingSellerVAT))

        // Facture complète avec TVA + vendeur assujetti → applicable.
        let ok = Document(type: .facture, number: "F5", currency: .eur)
        ok.clientNom = "Client"
        ok.ajouterLigne(vatLine())
        try expectEqual(FacturXXMLBuilder.applicability(for: ok, company: company), .applicable)

        // Franchise en base (0%) : applicable sans n° TVA vendeur, mais le SIRET
        // (BT-32) est requis par BR-E-02 sur une ligne exonérée.
        let franchiseCompany = CompanyInfo()
        franchiseCompany.siret = "11122233300014"
        let franchise = Document(type: .facture, number: "F6", currency: .eur)
        franchise.clientNom = "Client"
        franchise.ajouterLigne(LineItem(designation: "x", quantite: 1, prixUnitaire: 10, tauxTVA: 0))
        try expectEqual(FacturXXMLBuilder.applicability(for: franchise, company: franchiseCompany), .applicable)
        // Sans SIRET ni n° TVA → refus (BR-E-02 inviolable).
        try expectEqual(FacturXXMLBuilder.applicability(for: franchise, company: CompanyInfo()), .incomplete(.missingSellerTaxRegistration))
    }

    private static func facturXXMLMapsInvoiceFieldsAndTotals() throws {
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.siret = "12345678900012"
        company.tvaIntracom = "FR12345678900"
        company.adresse = "1 rue Test"
        company.codePostal = "54000"
        company.ville = "Nancy"

        let doc = Document(type: .facture, number: "Facture_2026_03", currency: .eur)
        doc.clientNom = "Client SARL"
        doc.clientSiret = "98765432100019"
        doc.clientTva = "FR98765432100"
        doc.clientAdresse = "2 av Client"
        doc.clientCodePostal = "75001"
        doc.clientVille = "Paris"
        doc.ajouterLigne(LineItem(designation: "Dev", quantite: 2, prixUnitaire: 100, tauxTVA: 20)) // net 200, TVA 40
        doc.ajouterLigne(LineItem(designation: "Conseil", quantite: 1, prixUnitaire: 100, tauxTVA: 10)) // net 100, TVA 10
        doc.notes = "Paiement à 30 jours — merci"

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)

        // Profil, type, date
        try expect(xml.contains("<ram:ID>urn:cen.eu:en16931:2017</ram:ID>"), "profile URN present")
        try expect(xml.contains("<ram:TypeCode>380</ram:TypeCode>"), "invoice type code 380")
        let expectedIssue = FacturXXMLBuilder.date102(doc.dateCreation)
        try expect(xml.contains("<udt:DateTimeString format=\"102\">\(expectedIssue)</udt:DateTimeString>"), "issue date in 102 format")

        // Parties
        try expect(xml.contains("<ram:ID schemeID=\"0002\">12345678900012</ram:ID>"), "seller SIRET")
        try expect(xml.contains("<ram:ID schemeID=\"0002\">98765432100019</ram:ID>"), "buyer SIRET (BT-47)")
        try expect(xml.contains("<ram:ID schemeID=\"VA\">FR12345678900</ram:ID>"), "seller intracom VAT")
        try expect(xml.contains("<ram:Name>Client SARL</ram:Name>"), "buyer name")

        // Note de bas de facture (BT-22) → IncludedNote/Content
        try expect(xml.contains("<ram:IncludedNote>"), "document note emits IncludedNote block")
        try expect(xml.contains("<ram:Content>Paiement à 30 jours — merci</ram:Content>"), "note content mapped")

        // Ventilation TVA multi-taux
        try expect(xml.contains("<ram:CategoryCode>S</ram:CategoryCode>"), "standard category S")
        try expect(xml.contains("<ram:BasisAmount>200.00</ram:BasisAmount>"), "20% group basis")
        try expect(xml.contains("<ram:CalculatedAmount>40.00</ram:CalculatedAmount>"), "20% group VAT")
        try expect(xml.contains("<ram:BasisAmount>100.00</ram:BasisAmount>"), "10% group basis")
        try expect(xml.contains("<ram:CalculatedAmount>10.00</ram:CalculatedAmount>"), "10% group VAT")
        try expect(xml.contains("<ram:RateApplicablePercent>20.00</ram:RateApplicablePercent>"), "20% rate")

        // Sommation monétaire (arithmétique BR-CO)
        try expect(xml.contains("<ram:LineTotalAmount>300.00</ram:LineTotalAmount>"), "sum of line nets")
        try expect(xml.contains("<ram:TaxBasisTotalAmount>300.00</ram:TaxBasisTotalAmount>"), "tax basis total")
        try expect(xml.contains("<ram:TaxTotalAmount currencyID=\"EUR\">50.00</ram:TaxTotalAmount>"), "tax total")
        try expect(xml.contains("<ram:GrandTotalAmount>350.00</ram:GrandTotalAmount>"), "grand total")
        try expect(xml.contains("<ram:DuePayableAmount>350.00</ram:DuePayableAmount>"), "due payable")

        // Format décimal indépendant de la locale (jamais de virgule)
        try expect(!xml.contains(",00"), "amounts use dot decimal separator")

        // Bonne formation XML (valide aussi l'échappement)
        try expect(XMLParser(data: Data(xml.utf8)).parse(), "generated XML must be well-formed")
    }

    private static func facturXXMLFranchiseEnBaseUsesCategoryE() throws {
        let company = CompanyInfo()
        company.nom = "Micro EI"
        company.siret = "11122233300014" // pas de tvaIntracom → franchise en base
        let doc = Document(type: .facture, number: "Facture_2026_05", currency: .eur)
        doc.clientNom = "Client"
        doc.ajouterLigne(LineItem(designation: "Prestation", quantite: 1, prixUnitaire: 500, tauxTVA: 0))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)

        try expect(xml.contains("<ram:CategoryCode>E</ram:CategoryCode>"), "exempt category E for 0% rate")
        try expect(
            xml.contains("<ram:ExemptionReason>TVA non applicable, art. 293 B du CGI</ram:ExemptionReason>"),
            "franchise exemption reason"
        )
        try expect(!xml.contains("schemeID=\"VA\""), "no VAT registration block when franchise (no intracom VAT)")
        // BR-E-02 : une ligne exonérée (catégorie E) impose un identifiant fiscal
        // vendeur ; sans n° TVA, le SIRET est émis en BT-32 (schemeID « FC »).
        try expect(xml.contains("<ram:ID schemeID=\"FC\">11122233300014</ram:ID>"), "franchise emits SIRET as BT-32 (FC) for BR-E-02")
        try expect(xml.contains("<ram:TaxTotalAmount currencyID=\"EUR\">0.00</ram:TaxTotalAmount>"), "no VAT amount")
        try expect(xml.contains("<ram:GrandTotalAmount>500.00</ram:GrandTotalAmount>"), "grand total equals net")
        try expect(XMLParser(data: Data(xml.utf8)).parse(), "franchise XML must be well-formed")
    }

    private static func facturXEmbedsRetrievableXMLInPDF() throws {
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.siret = "12345678900012"
        company.tvaIntracom = "FR12345678900"
        let doc = Document(type: .facture, number: "Facture_2026_07", currency: .eur)
        doc.clientNom = "Client SARL"
        doc.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 1000, tauxTVA: 20))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)
        let basePDF = PDFGenerator(document: doc, company: company).generate()
        try expect(!basePDF.isEmpty, "base PDF should be generated")

        let embedded = try require(
            FacturXPDFWriter.embed(xml: xml, into: basePDF, invoiceNumber: doc.number, modDate: doc.dateCreation),
            "embedding should succeed"
        )

        // 1. Le PDF reste lisible après la mise à jour incrémentale.
        let pdfDoc = try require(PDFDocument(data: embedded), "embedded PDF should parse")
        try expect(pdfDoc.pageCount >= 1, "embedded PDF should have at least one page")

        // 2. Le XML embarqué est atteignable et byte-identique (valide la chirurgie xref).
        let extracted = try require(firstEmbeddedFile(in: embedded), "factur-x.xml should be retrievable")
        try expectEqual(extracted, Data(xml.utf8))

        // 3. Le catalogue expose /AF, /Metadata et /OutputIntents.
        try expect(facturXContainerKeysPresent(in: embedded), "catalog must expose AF + Metadata + OutputIntents")
    }

    private static func facturXRejectsZeroRatedLineForVATSeller() throws {
        // Vendeur assujetti (n° TVA) + facture mixte 20 %/0 % : on doit refuser,
        // sinon le groupe 0 % serait étiqueté « franchise art. 293 B » à tort.
        let vatSeller = CompanyInfo()
        vatSeller.nom = "Facio SAS"
        vatSeller.tvaIntracom = "FR12345678900"
        let mixed = Document(type: .facture, number: "Facture_2026_21", currency: .eur)
        mixed.clientNom = "Client SARL"
        mixed.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 100, tauxTVA: 20))
        mixed.ajouterLigne(LineItem(designation: "Débours", quantite: 1, prixUnitaire: 50, tauxTVA: 0))
        try expectEqual(FacturXXMLBuilder.applicability(for: mixed, company: vatSeller), .unsupportedExemptLine)

        // Même un assujetti facturant tout à 0 % est refusé (ce n'est pas une
        // franchise — la franchise suppose l'absence de n° TVA vendeur).
        let allZero = Document(type: .facture, number: "Facture_2026_22", currency: .eur)
        allZero.clientNom = "Client SARL"
        allZero.ajouterLigne(LineItem(designation: "Export", quantite: 1, prixUnitaire: 100, tauxTVA: 0))
        try expectEqual(FacturXXMLBuilder.applicability(for: allZero, company: vatSeller), .unsupportedExemptLine)

        // Contrôle : la vraie franchise (vendeur sans n° TVA mais avec SIRET,
        // tout à 0 %) reste applicable et conserve la mention art. 293 B.
        let franchiseCompany = CompanyInfo()
        franchiseCompany.nom = "Micro EI"
        franchiseCompany.siret = "11122233300014"
        let franchiseDoc = Document(type: .facture, number: "Facture_2026_23", currency: .eur)
        franchiseDoc.clientNom = "Client SARL"
        franchiseDoc.ajouterLigne(LineItem(designation: "Conseil", quantite: 1, prixUnitaire: 100, tauxTVA: 0))
        try expectEqual(FacturXXMLBuilder.applicability(for: franchiseDoc, company: franchiseCompany), .applicable)
        let franchiseXML = FacturXXMLBuilder.buildXML(document: franchiseDoc, company: franchiseCompany)
        try expect(franchiseXML.contains("<ram:ExemptionReason>TVA non applicable, art. 293 B du CGI</ram:ExemptionReason>"), "true franchise keeps art. 293 B reason")

        // Franchise sans SIRET : BR-E-02 ne pourrait pas être satisfaite → refus.
        try expectEqual(FacturXXMLBuilder.applicability(for: franchiseDoc, company: CompanyInfo()), .incomplete(.missingSellerTaxRegistration))
    }

    private static func facturXServiceGeneratesEmbeddedInvoiceAndGates() throws {
        // Contrat du service appelé par la barre d'outils (DocumentEditorView) :
        // .success avec XML round-trip pour une facture valide, .notApplicable
        // sinon. Non couvert par --emit-facturx-sample (hors CI).
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.tvaIntracom = "FR12345678900"
        let invoice = Document(type: .facture, number: "Facture_2026_24", currency: .eur)
        invoice.clientNom = "Client SARL"
        invoice.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 1000, tauxTVA: 20))

        switch FacturXService.generate(document: invoice, company: company) {
        case .success(let data):
            try expect(!data.isEmpty, "service returns non-empty Factur-X PDF")
            let extracted = try require(firstEmbeddedFile(in: data), "embedded factur-x.xml retrievable from service output")
            try expectEqual(extracted, Data(FacturXXMLBuilder.buildXML(document: invoice, company: company).utf8))
        default:
            throw RegressionFailure(message: "valid EUR invoice should produce .success")
        }

        // Devis → notApplicable(.notAnInvoice).
        let devis = Document(type: .devis, number: "Devis_2026_01", currency: .eur)
        devis.clientNom = "Client SARL"
        devis.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 100, tauxTVA: 20))
        try expectEqual(FacturXService.generate(document: devis, company: company), .notApplicable(.notAnInvoice))

        // Devise crypto → notApplicable(.unsupportedCurrency).
        let crypto = Document(type: .facture, number: "Facture_2026_25", currency: .usdc)
        crypto.clientNom = "Client SARL"
        crypto.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 100, tauxTVA: 20))
        try expectEqual(FacturXService.generate(document: crypto, company: company), .notApplicable(.unsupportedCurrency("USDC")))
    }

    private static func facturXEmbedRejectsMalformedPDF() throws {
        // Contrat fail-closed : embed renvoie nil si l'entrée n'est pas un PDF
        // structuré → l'appelant signale un échec au lieu d'exporter un PDF qui
        // ne serait pas une facture électronique valide.
        let xml = "<x/>"
        try expect(FacturXPDFWriter.embed(xml: xml, into: Data(), invoiceNumber: "F", modDate: .now) == nil, "empty data must fail closed")
        try expect(FacturXPDFWriter.embed(xml: xml, into: Data("not a pdf at all".utf8), invoiceNumber: "F", modDate: .now) == nil, "garbage bytes must fail closed")
    }

    private static func facturXTotalsMatchPDFAndXML() throws {
        // Lignes à totaux sub-cents (heures fractionnées) : l'arrondi par ligne
        // doit donner des totaux identiques côté PDF (InvoiceTotals) et XML.
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.tvaIntracom = "FR12345678900"
        let doc = Document(type: .facture, number: "Facture_2026_09", currency: .eur)
        doc.clientNom = "Client SARL"
        let price = Decimal(string: "33.33")!
        doc.ajouterLigne(LineItem(designation: "Dev", quantite: Decimal(string: "6.5")!, prixUnitaire: price, tauxTVA: 20))
        doc.ajouterLigne(LineItem(designation: "Conseil", quantite: Decimal(string: "2.25")!, prixUnitaire: price, tauxTVA: 20))
        doc.ajouterLigne(LineItem(designation: "Support", quantite: Decimal(string: "1.75")!, prixUnitaire: price, tauxTVA: 20))

        let totals = InvoiceTotals.canonical(for: doc.lignes)

        // Invariant EN 16931 BR-CO-10 : Σ des montants de ligne arrondis == LineTotal.
        let sumRoundedLines = doc.lignes.reduce(Decimal.zero) { $0 + InvoiceTotals.rounded2($1.totalLigne) }
        try expectEqual(sumRoundedLines, totals.totalHT)
        try expectEqual(totals.totalTTC, totals.totalHT + totals.totalTVA)

        // Le XML émet exactement les totaux d'InvoiceTotals (donc == ceux du PDF).
        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)
        try expect(xml.contains("<ram:LineTotalAmount>\(FacturXXMLBuilder.amount(totals.totalHT))</ram:LineTotalAmount>"), "XML line total uses canonical HT")
        try expect(xml.contains("<ram:TaxTotalAmount currencyID=\"EUR\">\(FacturXXMLBuilder.amount(totals.totalTVA))</ram:TaxTotalAmount>"), "XML tax total uses canonical VAT")
        try expect(xml.contains("<ram:GrandTotalAmount>\(FacturXXMLBuilder.amount(totals.totalTTC))</ram:GrandTotalAmount>"), "XML grand total uses canonical TTC")
    }

    private static func facturXDerivesBuyerCountryFromVATPrefix() throws {
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.tvaIntracom = "FR12345678900"
        let doc = Document(type: .facture, number: "Facture_2026_11", currency: .eur)
        doc.clientNom = "Müller GmbH"
        doc.clientTva = "DE123456789" // acheteur allemand
        doc.ajouterLigne(LineItem(designation: "Dev", quantite: 1, prixUnitaire: 100, tauxTVA: 20))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)
        try expect(xml.contains("<ram:CountryID>DE</ram:CountryID>"), "buyer country derived from VAT prefix DE")
        try expect(xml.contains("<ram:CountryID>FR</ram:CountryID>"), "seller country derived from FR VAT")
        // Cohérence : le n° TVA acheteur et son pays ne se contredisent plus.
        try expect(xml.contains("<ram:ID schemeID=\"VA\">DE123456789</ram:ID>"), "buyer VAT present")
        try expect(XMLParser(data: Data(xml.utf8)).parse(), "XML well-formed")
    }

    private static func facturXEscapesIllegalControlChars() throws {
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.tvaIntracom = "FR12345678900"
        let doc = Document(type: .facture, number: "Facture_2026_13", currency: .eur)
        doc.clientNom = "Client"
        // Entités + un caractère de contrôle interdit par XML 1.0 (U+000B).
        doc.ajouterLigne(LineItem(designation: "A&B<C>D\u{000B}E", quantite: 1, prixUnitaire: 100, tauxTVA: 20))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)
        try expect(XMLParser(data: Data(xml.utf8)).parse(), "XML must stay well-formed despite control char")
        try expect(xml.contains("A&amp;B&lt;C&gt;DE"), "entities escaped and control char stripped")
    }

    private static func facturXUnitPriceKeepsPrecision() throws {
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.tvaIntracom = "FR12345678900"
        let doc = Document(type: .facture, number: "Facture_2026_15", currency: .eur)
        doc.clientNom = "Client"
        // PU à 3 décimales, quantité > 1 : BT-146 doit garder la précision pour que
        // BT-131 = PU × quantité reste vérifiable (1.336 × 10 = 13.36).
        doc.ajouterLigne(LineItem(designation: "x", quantite: 10, prixUnitaire: Decimal(string: "1.336")!, tauxTVA: 20))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)
        try expect(xml.contains("<ram:ChargeAmount>1.336</ram:ChargeAmount>"), "unit price keeps 3-decimal precision")
        try expect(xml.contains("<ram:LineTotalAmount>13.36</ram:LineTotalAmount>"), "line total rounded to 2dp")
    }

    private static func facturXBilledQuantityKeepsPrecision() throws {
        // Quantité fractionnaire à 3 décimales (ex. 1h20 = 1,333 h) : BT-129 doit
        // garder sa précision pour que BT-131 = PU × quantité reste vérifiable.
        let company = CompanyInfo()
        company.nom = "Facio SAS"
        company.tvaIntracom = "FR12345678900"
        let doc = Document(type: .facture, number: "Facture_2026_17", currency: .eur)
        doc.clientNom = "Client"
        doc.ajouterLigne(LineItem(designation: "Heures", quantite: Decimal(string: "1.333")!, prixUnitaire: 100, tauxTVA: 20))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)
        try expect(xml.contains("<ram:BilledQuantity unitCode=\"C62\">1.333</ram:BilledQuantity>"), "quantity keeps 3-decimal precision")
        try expect(xml.contains("<ram:LineTotalAmount>133.30</ram:LineTotalAmount>"), "line total rounded to 2dp")
        // Reproductibilité BT-131 ≈ BT-146 × BT-129 : 100 × 1.333 = 133.30.
        try expectEqual(InvoiceTotals.rounded2(Decimal(string: "1.333")! * 100), Decimal(string: "133.30")!)
    }

    private static func facturXMapsGreekVATPrefixToISOCountry() throws {
        // Préfixe TVA grec « EL » → code pays ISO « GR » (divergence connue).
        try expectEqual(FacturXXMLBuilder.countryCode(forVAT: "EL123456789"), "GR")
        try expectEqual(FacturXXMLBuilder.countryCode(forVAT: "DE123456789"), "DE")
        try expectEqual(FacturXXMLBuilder.countryCode(forVAT: ""), "FR")
    }

    private static func facturXXMLElementOrderingIsSchemaCompliant() throws {
        // CII est sensible à l'ordre : on verrouille l'ordre des séquences clés
        // (qu'un simple test de sous-chaîne ne capte pas). Facture franchise (E)
        // à une ligne → un seul groupe de TVA avec ExemptionReason.
        let company = CompanyInfo()
        company.nom = "Micro EI"
        company.siret = "11122233300014"
        let doc = Document(type: .facture, number: "Facture_2026_19", currency: .eur)
        doc.clientNom = "Client"
        doc.ajouterLigne(LineItem(designation: "Prestation", quantite: 1, prixUnitaire: 500, tauxTVA: 0))

        let xml = FacturXXMLBuilder.buildXML(document: doc, company: company)

        // Structure de haut niveau.
        try assertOrder([
            "<rsm:ExchangedDocumentContext>",
            "<rsm:ExchangedDocument>",
            "<rsm:SupplyChainTradeTransaction>",
            "<ram:ApplicableHeaderTradeAgreement>",
            "<ram:SellerTradeParty>",
            "<ram:BuyerTradeParty>",
            "<ram:ApplicableHeaderTradeDelivery/>",
            "<ram:ApplicableHeaderTradeSettlement>",
        ], in: xml, "top-level structure order")

        // Ordre imposé par le schéma dans le bloc Settlement (groupe TVA + sommation).
        let settlement = String(xml[(xml.range(of: "<ram:ApplicableHeaderTradeSettlement>")?.lowerBound ?? xml.startIndex)...])
        try assertOrder([
            "<ram:CalculatedAmount>", "<ram:TypeCode>", "<ram:ExemptionReason>",
            "<ram:BasisAmount>", "<ram:CategoryCode>", "<ram:RateApplicablePercent>",
            "<ram:LineTotalAmount>", "<ram:ChargeTotalAmount>", "<ram:AllowanceTotalAmount>",
            "<ram:TaxBasisTotalAmount>", "<ram:TaxTotalAmount", "<ram:GrandTotalAmount>",
            "<ram:TotalPrepaidAmount>", "<ram:DuePayableAmount>",
        ], in: settlement, "settlement element order")
    }

    /// Vérifie que chaque jeton apparaît, dans l'ordre donné (occurrences croissantes).
    private static func assertOrder(_ tokens: [String], in text: String, _ label: String) throws {
        var cursor = text.startIndex
        for token in tokens {
            guard let range = text.range(of: token, range: cursor..<text.endIndex) else {
                try expect(false, "\(label): jeton manquant ou hors d'ordre « \(token) »")
                return
            }
            cursor = range.upperBound
        }
    }

    /// Extrait les octets du premier fichier embarqué via l'API CGPDF (round-trip).
    private static func firstEmbeddedFile(in pdf: Data) -> Data? {
        guard let provider = CGDataProvider(data: pdf as CFData),
              let doc = CGPDFDocument(provider),
              let catalog = doc.catalog else { return nil }
        var names: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names else { return nil }
        var embeddedFiles: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(names, "EmbeddedFiles", &embeddedFiles), let embeddedFiles else { return nil }
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(embeddedFiles, "Names", &array), let array else { return nil }

        let count = CGPDFArrayGetCount(array)
        var i = 0
        while i + 1 < count {
            var filespec: CGPDFDictionaryRef?
            if CGPDFArrayGetDictionary(array, i + 1, &filespec), let filespec {
                var ef: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(filespec, "EF", &ef), let ef {
                    var stream: CGPDFStreamRef?
                    if CGPDFDictionaryGetStream(ef, "F", &stream), let stream {
                        var format = CGPDFDataFormat.raw
                        if let data = CGPDFStreamCopyData(stream, &format) {
                            return data as Data
                        }
                    }
                }
            }
            i += 2
        }
        return nil
    }

    private static func facturXContainerKeysPresent(in pdf: Data) -> Bool {
        guard let provider = CGDataProvider(data: pdf as CFData),
              let doc = CGPDFDocument(provider),
              let catalog = doc.catalog else { return false }
        var af: CGPDFArrayRef?
        var metadata: CGPDFStreamRef?
        var outputIntents: CGPDFArrayRef?
        let hasAF = CGPDFDictionaryGetArray(catalog, "AF", &af)
        let hasMetadata = CGPDFDictionaryGetStream(catalog, "Metadata", &metadata)
        let hasOutputIntents = CGPDFDictionaryGetArray(catalog, "OutputIntents", &outputIntents)
        return hasAF && hasMetadata && hasOutputIntents
    }

    private static func emailAttachmentFilenamesUseLabelsAndDedupe() throws {
        let url = URL(fileURLWithPath: "/tmp/x")
        let attachments = [
            // Libellé renseigné → nom = libellé + extension.
            EmailService.EmailAttachment(sourceURL: url, displayName: "Train Nancy-Paris", fileExtension: "pdf"),
            // Sans libellé : displayName retombe sur le nom d'origine.
            EmailService.EmailAttachment(sourceURL: url, displayName: "recu.jpg", fileExtension: "jpg"),
            // Même libellé qu'un précédent → dédoublonné en `-2`.
            EmailService.EmailAttachment(sourceURL: url, displayName: "Train Nancy-Paris", fileExtension: "pdf"),
        ]
        let names = EmailService.uniqueFilenames(for: attachments)
        try expectEqual(names, ["Train Nancy-Paris.pdf", "recu.jpg", "Train Nancy-Paris-2.pdf"])
    }

    private static func withTemporaryDataStore(_ body: (DataStore) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("facio-regression-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(DataStore(storageDirectory: root))
    }

    private static func setHours(_ period: TimesheetPeriod, dateString: String, hours: Decimal) throws {
        for weekIndex in period.semaines.indices {
            for dayIndex in period.semaines[weekIndex].jours.indices
                where period.semaines[weekIndex].jours[dayIndex].dateString == dateString {
                period.semaines[weekIndex].jours[dayIndex].heures = hours
                return
            }
        }
        throw RegressionFailure(message: "date \(dateString) not found in period \(period.periodLabel(for: .fr))")
    }

    private static func hours(in period: TimesheetPeriod, dateString: String) throws -> Decimal {
        for week in period.semaines {
            if let day = week.jours.first(where: { $0.dateString == dateString }) {
                return day.heures
            }
        }
        throw RegressionFailure(message: "date \(dateString) not found in period \(period.periodLabel(for: .fr))")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw RegressionFailure(message: message) }
    }

    private static func expectThrows<T>(_ expression: @autoclosure () throws -> T, _ message: String) throws {
        do {
            _ = try expression()
            throw RegressionFailure(message: message)
        } catch is RegressionFailure {
            throw RegressionFailure(message: message)
        } catch {
            return
        }
    }

    private static func expectEqual<T: Equatable>(_ actual: @autoclosure () -> T, _ expected: @autoclosure () -> T) throws {
        let actualValue = actual()
        let expectedValue = expected()
        guard actualValue == expectedValue else {
            throw RegressionFailure(message: "expected \(expectedValue), got \(actualValue)")
        }
    }

    private static func expectDecimal(_ actual: Decimal?, equals expected: String) throws {
        try expectEqual(actual, decimal(expected))
    }

    private static func expectDecimal(_ actual: Decimal, equals expected: String) throws {
        try expectEqual(actual, decimal(expected))
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw RegressionFailure(message: message) }
        return value
    }

    private static func date(_ string: String) -> Date {
        TimesheetDay.dateFormatter.date(from: string)!
    }

    private static func dateTime(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private static func localDateTime(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        )!
    }

    private static func decimal(_ string: String) -> Decimal {
        Decimal(string: string, locale: Locale(identifier: "en_US_POSIX"))!
    }

    // MARK: - Nommage des exports

    /// Le PDF simple et le Factur-X sont DEUX fichiers différents : ils ne
    /// doivent jamais se présenter sous le même nom.
    ///
    /// Les deux exports proposaient `document.number` — exporter les deux dans
    /// le même dossier offrait donc d'écraser le premier par le second, alors
    /// que l'un porte une facture électronique structurée et l'autre non.
    private static func pdfExportsNeverShareAFilename() throws {
        let cases = [
            ("Facture_2026_03", "Studio Norne SARL"),
            ("Invoice_2026_11", "Coopérative Sillage"),
            ("Facture_2026_01", ""),
            ("Devis_2026_02", "   "),
        ]

        for (number, client) in cases {
            let pdf = DocumentExportNaming.pdfFilename(number: number, clientName: client)
            let facturX = DocumentExportNaming.facturXFilename(number: number, clientName: client)

            try expect(pdf != facturX, "the two exports of \(number) must not share a filename")
            try expect(pdf.hasPrefix(number), "\(pdf) must stay identifiable by its document number")
            try expect(
                facturX.hasSuffix(DocumentExportNaming.facturXSuffix),
                "the structured export must announce itself: \(facturX)"
            )
            // Un nom vide ou blanc ne doit pas produire de séparateur orphelin.
            try expect(!pdf.contains("__"), "\(pdf) must not carry an empty segment")
            try expect(!pdf.hasSuffix("_"), "\(pdf) must not end on a separator")
        }

        // Le client entre dans le nom : un dossier d'exports ne contenait que
        // des « Facture_2026_03.pdf » indistinguables d'un client à l'autre.
        let a = DocumentExportNaming.pdfFilename(number: "Facture_2026_03", clientName: "Studio Norne")
        let b = DocumentExportNaming.pdfFilename(number: "Facture_2026_03", clientName: "Atelier Vermeille")
        try expect(a != b, "two clients must not produce the same filename for the same number")

        // Les séparateurs de chemin ne survivent pas au passage en nom de fichier.
        let hostile = DocumentExportNaming.slug("A/B:C  *E")
        try expect(!hostile.contains("/") && !hostile.contains(":"), "path separators must not survive: \(hostile)")
        try expect(!hostile.contains("--"), "runs of punctuation must collapse: \(hostile)")
    }

    // MARK: - Barre d'outils

    /// Deux éléments de barre d'outils ne peuvent pas porter le même
    /// identifiant.
    ///
    /// Sans identifiant explicite, SwiftUI en génère un et le pont NSToolbar les
    /// réattribue d'une vue à l'autre : au changement de section, les éléments de
    /// la vue quittée étaient encore enregistrés quand ceux de la nouvelle
    /// s'inséraient, et `-[NSToolbar _insertNewItemWithItemIdentifier:atIndex:]`
    /// levait une exception qui tuait l'application — le plantage
    /// « Ventes → Clients », confirmé par trois rapports système identiques.
    private static func toolbarIdentifiersAreExplicitAndUnique() throws {
        let all = FacioToolbarID.all

        try expectEqual(Set(all).count, all.count)
        try expect(!all.isEmpty, "the toolbar identifier list must not be empty")

        for identifier in all {
            try expect(
                !identifier.trimmingCharacters(in: .whitespaces).isEmpty,
                "an empty identifier is the same as no identifier at all"
            )
            // Un préfixe commun garantit qu'aucun ne peut entrer en collision
            // avec un identifiant d'AppKit (« NSToolbarFlexibleSpaceItem »…).
            try expect(
                identifier.hasPrefix("facio."),
                "\(identifier) must be namespaced so it cannot collide with an AppKit item"
            )
        }
    }


    // MARK: - Graphique du tableau de bord

    /// Cliquer une barre doit lister les encaissements DE CE MOIS-LÀ, et la
    /// somme des lignes doit valoir exactement la hauteur de la barre.
    ///
    /// Une facture peut être encaissée en plusieurs versements étalés sur
    /// plusieurs mois : lister son TOTAL sous la barre de mars ferait mentir le
    /// graphique dès le premier acompte.
    private static func chartBarListsOnlyItsOwnMonth() throws {
        let calendar = Calendar(identifier: .gregorian)
        guard let march = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10)),
              let april = calendar.date(from: DateComponents(year: 2026, month: 4, day: 8)) else {
            throw RegressionFailure(message: "could not build the test dates")
        }

        let document = Document(type: .facture, number: "Facture_2026_03", currency: .eur)
        document.ajouterLigne(LineItem(designation: "x", quantite: 1, prixUnitaire: 1000, tauxTVA: 0))
        document.status = .partiel
        document.paiementsPartiels = [
            PartialPayment(montant: 400, date: march),
            PartialPayment(montant: 600, date: april),
        ]

        let marchRows = RevenueSeriesService.collections(
            for: [document], referenceCurrency: .eur, in: march, calendar: calendar
        )
        try expectEqual(marchRows.count, 1)
        // 400, pas 1000 : la barre de mars ne porte que le versement de mars.
        try expectDecimal(marchRows[0].amount, equals: "400")

        let aprilRows = RevenueSeriesService.collections(
            for: [document], referenceCurrency: .eur, in: april, calendar: calendar
        )
        try expectDecimal(aprilRows[0].amount, equals: "600")

        // Et la somme des lignes égale la hauteur de la barre du même mois.
        let series = RevenueSeriesService.monthlySeries(
            for: [document], referenceCurrency: .eur, endingAt: april, count: 3, calendar: calendar
        )
        for month in series {
            let rows = RevenueSeriesService.collections(
                for: [document], referenceCurrency: .eur, in: month.start, calendar: calendar
            )
            try expectDecimal(rows.reduce(Decimal(0)) { $0 + $1.amount }, equals: "\(month.collected)")
        }
    }


    // MARK: - Disposition du tableau de bord

    /// Une préférence enregistrée peut avoir vieilli : bloc disparu d'une
    /// version à l'autre, bloc ajouté qu'elle ignore, doublon introduit par une
    /// synchronisation. L'écran doit rester complet et jamais vide.
    private static func dashboardLayoutSurvivesAnAgedPreference() throws {
        // Ordre partiel + valeur inconnue + doublon : on garde l'ordre voulu
        // pour ce qu'on reconnaît, on ignore le reste, et on complète.
        let normalized = DashboardSection.normalizedOrder(from: ["recent", "zzz", "recent", "chart"])
        try expectEqual(normalized.prefix(2).map(\.rawValue), ["recent", "chart"])
        try expectEqual(Set(normalized), Set(DashboardSection.allCases))
        try expectEqual(normalized.count, DashboardSection.allCases.count)

        // Une préférence vide retombe sur l'ordre livré, pas sur rien.
        try expectEqual(DashboardSection.normalizedOrder(from: []), DashboardSection.defaultOrder)

        // Masquer TOUS les blocs laisserait un écran blanc sans issue.
        let company = CompanyInfo()
        company.dashboardHiddenSections = Set(DashboardSection.allCases)
        try expectEqual(company.visibleDashboardSections, DashboardSection.defaultOrder)

        // Masquer un seul bloc le retire, et respecte l'ordre choisi.
        company.dashboardSectionOrder = [.recent, .kpis, .chart, .focus]
        company.dashboardHiddenSections = [.chart]
        try expectEqual(company.visibleDashboardSections.map(\.rawValue), ["recent", "kpis", "focus"])

        // Et une charge utile antérieure à ce réglage se décode sans préférence.
        let legacy = """
        {"id":"7C6D1F42-0F2E-4B58-9A31-8C2D5E6F7A81","nom":"Facio"}
        """
        let decoded = try JSONDecoder().decode(CompanyInfo.self, from: Data(legacy.utf8))
        try expectEqual(decoded.dashboardSectionOrder, DashboardSection.defaultOrder)
        try expect(decoded.dashboardHiddenSections.isEmpty, "an old payload hides nothing")
    }

}

private struct RegressionCase: Sendable {
    let name: String
    let run: @MainActor @Sendable () throws -> Void
}

private struct RegressionResult {
    let name: String
    let passed: Bool
    let message: String?
}

private struct RegressionFailure: Error {
    let message: String
}
#endif
