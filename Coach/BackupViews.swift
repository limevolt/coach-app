// BackupViews.swift — sauvegarde complète, étape 2 (#238) : section « Sauvegarde » des réglages, enregistrer
// (mot de passe, fichier partagé par le menu d'iOS), restaurer (fichier et mot de passe, aperçu, confirmation,
// en cours, terminé, erreurs) et « J'ai déjà une sauvegarde » au premier lancement.
// Maquette « Coach — sauvegarde complète (#238) », validée le 23/12/2026.

import SwiftUI
import UniformTypeIdentifiers

extension EnvironmentValues {
    /// Recharge toutes les données depuis le disque (après une restauration) et renvoie le plan à la montre.
    @Entry var reloadStore: (@MainActor () -> Void)?
    /// Affiche l'onglet Plan (« Voir mon plan » après une restauration).
    @Entry var openPlanTab: (@MainActor () -> Void)?
}

extension Backup {
    /// Date du dernier fichier partagé (propre à cet appareil : jamais dans la sauvegarde).
    static let lastSavedKey = "lastBackupAt"
    static var directory: URL { .documentsDirectory }
    static var domain: String? { Bundle.main.bundleIdentifier }
    /// Type déclaré dans Info.plist (`com.limevolt.coachapp.backup`, extension coachsave) ; `.data` s'il n'est pas résolu.
    static var contentType: UTType { UTType("com.limevolt.coachapp.backup") ?? .data }

    static var lastSaved: Date? {
        (UserDefaults.standard.object(forKey: lastSavedKey) as? Double).map(Date.init(timeIntervalSince1970:))
    }

    static func markSaved(_ date: Date = .now) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: lastSavedKey)
    }

    /// Plans archivés présents dans le dossier de l'app.
    static func archivedPlansCount() -> Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasPrefix("archive-") && $0.hasSuffix(".json") }.count
    }

    /// Fichier chiffré prêt à partager, dans le dossier temporaire. Clé tirée hors du fil principal (600 000 tours).
    static func makeFile(password: String, now: Date = .now) async throws -> URL {
        let directory = directory, domain = domain
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return try await Task.detached(priority: .userInitiated) {
            let archive = try collect(directory: directory, defaults: .standard, domain: domain, now: now,
                                      appVersion: version)
            let data = try seal(archive, password: password)
            let url = FileManager.default.temporaryDirectory
                .appending(path: "Coach-sauvegarde-\(Day.key(now)).\(fileExtension)")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        }.value
    }

    /// Ouvre et vérifie un fichier choisi dans Fichiers, hors du fil principal. Rien n'est remplacé ici.
    static func read(_ url: URL, password: String) async throws -> Archive {
        try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try load(url)
            let archive = try open(data, password: password)
            try validate(archive)
            return archive
        }.value
    }

    static func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Échec pendant le remplacement : rien n'a changé."
    }
}

// MARK: - Réglages

/// Section « Sauvegarde » des réglages : enregistrer, restaurer, date de la dernière sauvegarde.
struct BackupSection: View {
    private enum Sheet: Identifiable {
        case save, restore
        var id: Self { self }
    }

    @Environment(PlanStore.self) private var store
    @State private var sheet: Sheet?
    @State private var exported: SharedFile?
    @State private var lastSaved = Backup.lastSaved

    var body: some View {
        Section {
            Button { sheet = .save } label: {
                row("Enregistrer une sauvegarde", systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("enregistrer-sauvegarde")
            Button { sheet = .restore } label: {
                row("Restaurer une sauvegarde", systemImage: "arrow.counterclockwise")
            }
            .accessibilityIdentifier("restaurer-sauvegarde")
            // Feuille posée sur une ligne : posée sur la Section d'un Form, elle ne s'ouvre pas.
            .pageOrSheet(item: $sheet, onClose: { lastSaved = Backup.lastSaved }) { sheet in
                switch sheet {
                case .save: BackupSaveSheet()
                case .restore: BackupRestoreSheet()
                }
            }
            if let plan = store.plan {
                Button { Task { exported = try? await PlanExport.file(for: plan) } } label: {
                    row("Exporter le plan", systemImage: "square.and.arrow.up")
                }
                .shareFileSheet($exported)
            }
        } header: {
            FormTitle("Sauvegarde")
        } footer: {
            Text(lastSaved.map { "Dernière : \(Self.relative($0))" } ?? "Jamais enregistrée")
        }
    }

    /// Texte blanc, icône mangue (maquette).
    private func row(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title).foregroundStyle(Theme.text)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Theme.accent)
        }
    }

    static func relative(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "aujourd'hui" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: Calendar.current.startOfDay(for: date),
                                         relativeTo: Calendar.current.startOfDay(for: .now))
    }
}

// MARK: - Enregistrer

struct BackupSaveSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @State private var working = false
    @State private var errorMessage: String?
    @State private var file: SharedFile?
    /// Fichier préparé, supprimé après le partage ou à la fermeture.
    @State private var shared: URL?

    private var mismatch: Bool { !confirmation.isEmpty && confirmation != password }
    private var canCreate: Bool { password.count >= Backup.minPasswordLength && confirmation == password }
    private var sessionsDone: Int { store.logs.filter { $0.archivedAt == nil && $0.kind == nil }.count }

    var body: some View {
        PlanChangeSheet(title: "Enregistrer", canApply: canCreate, working: working, errorMessage: nil,
                        apply: create, actionTitle: "Créer le fichier", workingTitle: "Préparation du fichier…") {
            Text("Sans ce mot de passe, personne ne peut ouvrir le fichier, même pas toi.")
                .font(.text).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Space.s) {
                PasswordField(label: "Mot de passe", text: $password, isNew: true)
                Text("Au moins \(Backup.minPasswordLength) caractères. iOS peut en proposer un et le garder dans Mots de passe.")
                    .font(.detail).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Space.s) {
                PasswordField(label: "Confirmation", text: $confirmation, isNew: true)
                if mismatch { InfoLine(text: "Les mots de passe sont différents.", isAlert: true) }
                if let errorMessage { InfoLine(text: errorMessage, isAlert: true) }
            }
            Text("\(sessionsDone) séances faites · \(Backup.archivedPlansCount()) plans archivés")
                .font(.detail).foregroundStyle(Theme.muted)
        }
        .shareFileSheet($file) { completed in
            // Le fichier chiffré ne reste jamais dans le dossier temporaire, partagé ou non.
            if let url = shared { try? FileManager.default.removeItem(at: url) }
            shared = nil
            guard completed else { return }
            Backup.markSaved()
            dismiss()
        }
        .onDisappear {
            if let url = shared { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func create() {
        working = true
        errorMessage = nil
        Task {
            do {
                let url = try await Backup.makeFile(password: password)
                shared = url
                file = SharedFile(url: url)
            } catch {
                errorMessage = Backup.message(error)
            }
            working = false
        }
    }
}

// MARK: - Restaurer

struct BackupRestoreSheet: View {
    private enum Step {
        case password
        case preview(Backup.Archive, Backup.Summary)
        case restoring(Backup.Summary)
        case done(Backup.Summary)
    }

    @Environment(PlanStore.self) private var store
    @Environment(\.reloadStore) private var reloadStore
    @Environment(\.openPlanTab) private var openPlanTab
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.password
    @State private var fileURL: URL?
    @State private var choosing = false
    @State private var password = ""
    @State private var working = false
    @State private var errorMessage: String?
    @State private var confirmReplace = false
    /// Données présentes avant la restauration (lu à l'ouverture : la restauration les remplace).
    @State private var hadData = false

    var body: some View {
        PlanChangeSheet(title: "Restaurer", canApply: canApply, working: working || isRestoring,
                        errorMessage: nil, apply: next, actionTitle: actionTitle,
                        workingTitle: isRestoring ? "Restauration…" : "Ouverture…", canCancel: !isFinished) {
            switch step {
            case .password: passwordStep
            case .preview(_, let summary): preview(summary, warn: hadData)
            case .restoring(let summary): preview(summary, warn: false)
            case .done(let summary): finished(summary)
            }
        }
        .confirmationDialog("Restaurer", isPresented: $confirmReplace, titleVisibility: .hidden) {
            Button("Remplacer mes données", role: .destructive) { restore() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Ton plan et tes séances faites sur cet iPhone seront remplacés par la sauvegarde.")
        }
        .onAppear { hadData = store.plan != nil || !store.logs.isEmpty }
    }

    private var isRestoring: Bool { if case .restoring = step { true } else { false } }
    private var isFinished: Bool {
        switch step {
        case .restoring, .done: true
        default: false
        }
    }

    private var canApply: Bool {
        switch step {
        case .password: fileURL != nil && !password.isEmpty
        case .preview: !store.isBusyForRestore
        case .restoring: false
        case .done: true
        }
    }

    private var actionTitle: String {
        switch step {
        case .password: "Ouvrir"
        case .preview, .restoring: "Restaurer"
        case .done: "Voir mon plan"
        }
    }

    // MARK: Étapes

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            fileRow(canChange: true)
            VStack(alignment: .leading, spacing: Space.s) {
                PasswordField(label: "Mot de passe de la sauvegarde", text: $password, isNew: false)
                if let errorMessage { InfoLine(text: errorMessage, isAlert: true) }
            }
        }
        // Dans la feuille même : posé à côté de la confirmation, le sélecteur ne s'ouvre pas.
        .fileImporter(isPresented: $choosing, allowedContentTypes: [Backup.contentType]) { result in
            if case .success(let url) = result {
                fileURL = url
                errorMessage = nil
            }
        }
    }

    private func preview(_ summary: Backup.Summary, warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            fileRow(canChange: false)
            Label {
                Text("Mot de passe correct").font(.text).foregroundStyle(Theme.text)
            } icon: {
                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: Space.s) {
                Eyebrow(text: "Dans cette sauvegarde")
                VStack(spacing: Space.s) {
                    summaryRow("Enregistrée le", summary.createdAt.formatted(
                        .dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))))
                    summaryRow("Plan", summary.planName ?? "Aucun")
                    summaryRow("Séances faites", "\(summary.sessionsDone)")
                }
                .block(fill: Theme.card2)
            }
            if warn { InfoLine(text: "Tes données actuelles seront remplacées.", isAlert: true) }
            if let errorMessage { InfoLine(text: errorMessage, isAlert: true) }
        }
    }

    /// Libellé gris, valeur en blanc (maquette).
    private func summaryRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(label).foregroundStyle(Theme.muted)
            Spacer(minLength: Space.s)
            Text(value).fontWeight(.semibold).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
        }
        .font(.text)
        .accessibilityElement(children: .combine)
    }

    private func finished(_ summary: Backup.Summary) -> some View {
        VStack(spacing: Space.m) {
            // Même coche que « Ton plan est prêt ».
            Image(systemName: "checkmark")
                .font(Theme.creationDoneIcon)
                .foregroundStyle(Theme.onAccent)
                .frame(width: Theme.creationDone, height: Theme.creationDone)
                .background(Theme.accent, in: Circle())
                .accessibilityHidden(true)
            Text("Tout est revenu").font(.screenTitle).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text(summary.sessionsDone == 1 ? "Ton plan et ta séance faite." : "Ton plan et tes \(summary.sessionsDone) séances faites.")
                .font(.text).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
            if PhoneConnectivity.shared.hasWatch {
                Label(PhoneConnectivity.shared.isWatchReachable
                      ? "Plan envoyé à la montre" : "La montre le recevra à sa prochaine connexion",
                      systemImage: "applewatch")
                    .font(.detail).foregroundStyle(Theme.muted)
                    .padding(.top, Space.s)
            }
        }
        .frame(maxWidth: .infinity)
        // Centré dans la feuille (maquette) : la hauteur visible, moins la barre du bas.
        .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height * 0.7 }
    }

    private func fileRow(canChange: Bool) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: "doc").foregroundStyle(Theme.muted).accessibilityHidden(true)
            Text(fileURL?.lastPathComponent ?? "Aucun fichier")
                .font(.text).fontWeight(.semibold).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if canChange {
                Button(fileURL == nil ? "Choisir" : "Changer") { choosing = true }
                    .font(.text).foregroundStyle(Theme.accent)
                    .frame(minHeight: Theme.minTap)
                    .disabled(working)
            }
        }
    }

    // MARK: Actions

    private func next() {
        switch step {
        case .password: open()
        case .preview: if hadData { confirmReplace = true } else { restore() }
        case .restoring: break
        case .done:
            openPlanTab?()
            dismiss()
        }
    }

    private func open() {
        guard let fileURL else { return }
        working = true
        errorMessage = nil
        Task {
            do {
                let archive = try await Backup.read(fileURL, password: password)
                step = .preview(archive, Backup.summary(archive))
            } catch {
                errorMessage = Backup.message(error)
            }
            working = false
        }
    }

    private func restore() {
        guard case .preview(let archive, let summary) = step else { return }
        // Revérifié au moment d'écrire : un calcul a pu commencer pendant la confirmation.
        guard !store.isBusyForRestore else {
            errorMessage = "Le coach termine un calcul. Réessaie dans un instant."
            return
        }
        errorMessage = nil
        step = .restoring(summary)
        Task {
            // Laisse l'indicateur s'afficher avant d'écrire (l'écriture bloque le fil principal un instant).
            try? await Task.sleep(for: .milliseconds(200))
            do {
                try Backup.restore(archive, directory: Backup.directory, defaults: .standard, domain: Backup.domain)
                Backup.announceRestoredSettings(archive)
                reloadStore?()
                step = .done(summary)
            } catch {
                errorMessage = Backup.message(error)
                step = .preview(archive, summary)
            }
        }
    }
}

// MARK: - Mot de passe

/// Champ de mot de passe avec son petit titre et un bouton pour l'afficher.
struct PasswordField: View {
    let label: String
    @Binding var text: String
    /// Nouveau mot de passe : iOS peut en proposer un et le garder.
    let isNew: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Eyebrow(text: label)
            HStack(spacing: Space.xs) {
                Group {
                    if visible {
                        TextField("", text: $text)
                    } else {
                        SecureField("", text: $text)
                    }
                }
                .textContentType(isNew ? .newPassword : .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(Theme.text)
                .accessibilityLabel(label)
                Button { visible.toggle() } label: {
                    Image(systemName: visible ? "eye.slash" : "eye")
                        .foregroundStyle(Theme.muted)
                        .frame(width: Theme.minTap, height: Theme.minTap)
                }
                .accessibilityLabel(visible ? "Masquer le mot de passe" : "Afficher le mot de passe")
            }
            .fieldStyle()
        }
        // Remasqué dès que l'app quitte le premier plan (sélecteur d'apps, capture de l'aperçu).
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { visible = false }
        }
    }
}
