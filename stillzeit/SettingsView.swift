import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss

  @State private var mode = AppSettings.mode
  @State private var apiUrl = AppSettings.apiBaseUrl
  @State private var apiKeyUrl = AppSettings.apiKeyBaseUrl
  @State private var cloudflareUrl = AppSettings.cloudflareBaseUrl
  @State private var apiKey = AppSettings.apiKey
  @State private var mtlsApiKey = AppSettings.mtlsApiKey
  @State private var cloudflareApiKey = AppSettings.cloudflareApiKey
  @State private var cfClientId = AppSettings.cfAccessClientId
  @State private var cfClientSecret = AppSettings.cfAccessClientSecret
  @State private var certsOk = CertSource().sindVorhanden
  @State private var certOrt = CertSource().locationLabel
  @State private var eigenerCertOrdner = CertSource().eigenerOrdner
  @State private var zeigeOrdnerwahl = false
  @State private var meldung: String?
  @State private var infoTitel: String?
  @State private var infoText: String?
  @State private var restoreBestaetigen = false
  @State private var exportDokument: BackupDokument?
  @State private var zeigeImport = false
  /// Einstellung „Brei & Wasser“ der Familie, wie der Server sie zuletzt
  /// gemeldet hat; nil ohne Server bzw. solange er sie nicht gemeldet hat.
  @State private var serverBreiWasser = AppSettings.serverBreiWasser()
  /// Schalter am Gerät – gilt nur, wo kein Server die Einstellung führt.
  @State private var lokalBreiWasser = AppSettings.breiWasserAktiviert
  @State private var breiWasserSpeichert = false
  private let certSource = CertSource()

  @FocusState private var urlFokus: Bool
  @FocusState private var keyFokus: Bool
  @FocusState private var cfIdFokus: Bool
  @FocusState private var cfSecretFokus: Bool

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          // Titel H1 linksbündig im Inhalt, „Fertig“ bleibt in der Leiste.
          MhKopf("Einstellungen")
          datenquelle
          if mode == .apiKey { apiKeySektion }
          if mode == .api { mtlsSektion }
          if mode == .cloudflare { cloudflareSektion }
          breiWasserSektion
          if mode == .demo { backupSektion }
          erklaerung
        }
        .padding(.bottom, Mh.abstand8)
        .mhSeite()
      }
      .scrollDismissesKeyboard(.interactively)
      .background(Mh.bg.ignoresSafeArea())
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Fertig") { dismiss() }
            .font(MhTextStil.button.font)
            .foregroundStyle(Mh.link)
        }
      }
    }
    .alert(
      "Hinweis", isPresented: .init(get: { meldung != nil }, set: { if !$0 { meldung = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(meldung ?? "")
    }
    .alert("Backup wiederherstellen?", isPresented: $restoreBestaetigen) {
      Button("Abbrechen", role: .cancel) {}
      Button("Backup auswählen") { zeigeImport = true }
    } message: {
      Text(
        "Alle aktuell lokal gespeicherten Einträge werden durch den Inhalt des "
          + "Backups ersetzt. Dieser Vorgang kann nicht rückgängig gemacht werden.")
    }
    .sheet(
      isPresented: .init(get: { infoText != nil }, set: { if !$0 { infoText = nil } })
    ) {
      InfoSheet(titel: infoTitel ?? "", text: infoText ?? "")
    }
    .fileExporter(
      isPresented: .init(get: { exportDokument != nil }, set: { if !$0 { exportDokument = nil } }),
      document: exportDokument,
      contentType: .json,
      defaultFilename: LocalBackupService.dateiname()
    ) { ergebnis in
      switch ergebnis {
      case .success: meldung = "Backup gespeichert"
      case .failure(let fehler): meldung = "Backup fehlgeschlagen: \(fehler.localizedDescription)"
      }
    }
    .fileImporter(isPresented: $zeigeImport, allowedContentTypes: [.json]) { ergebnis in
      wiederherstellen(ergebnis)
    }
  }

  // MARK: - Sektionen

  private var datenquelle: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Datenquelle")
      ModusZeile(
        gewaehlt: mode == .api, titel: "Server (mTLS-API)",
        untertitel: "Synchronisation per Client-Zertifikat"
      ) { setzeModus(.api) }
      MhTrennlinie()
      ModusZeile(
        gewaehlt: mode == .apiKey, titel: "Server (API-Key)",
        untertitel: "API-Key empfohlen (statt Zertifikat)"
      ) { setzeModus(.apiKey) }
      MhTrennlinie()
      ModusZeile(
        gewaehlt: mode == .cloudflare, titel: "Server (Cloudflare Access)",
        untertitel: "Zugang per Service Token"
      ) { setzeModus(.cloudflare) }
      MhTrennlinie()
      ModusZeile(
        gewaehlt: mode == .demo, titel: "Lokal (SQLite)",
        untertitel: "Einträge bleiben nur auf diesem Gerät"
      ) { setzeModus(.demo) }
    }
  }

  private func setzeModus(_ neu: DataSourceMode) {
    mode = neu
    AppSettings.mode = neu
  }

  private var apiKeySektion: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Server (API-Key)")
      VStack(alignment: .leading, spacing: Mh.abstand5) {
        UrlFeld(wert: $apiKeyUrl, fokus: $urlFokus) { AppSettings.apiKeyBaseUrl = $0 }
        ApiKeyFeld(
          wert: $apiKey, fokus: $keyFokus,
          hinweis: "Empfohlen. Ohne API-Key nur für interne Testzwecke."
        ) { AppSettings.apiKey = $0 }
      }
    }
  }

  private var mtlsSektion: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Server (mTLS-API)")
      VStack(alignment: .leading, spacing: Mh.abstand5) {
        UrlFeld(wert: $apiUrl, fokus: $urlFokus) { AppSettings.apiBaseUrl = $0 }
        // Zusätzlich zum Client-Zertifikat: Server, die beides prüfen, brauchen
        // den Key im X-API-Key-Header. Leer lassen = reines mTLS.
        ApiKeyFeld(
          wert: $mtlsApiKey, fokus: $keyFokus,
          hinweis: "Nur nötig, wenn der Server zusätzlich zum Zertifikat einen "
            + "Key erwartet. Leer lassen für reines mTLS."
        ) { AppSettings.mtlsApiKey = $0 }
        zertifikatsBlock
      }
    }
  }

  /// Cloudflare Access prüft das Service Token am Rand und reicht die
  /// Anfrage erst danach an den Server weiter. Der Zusatz-Key ist wie im
  /// mTLS-Modus optional – für Server, die dahinter weiter ihren eigenen
  /// Key verlangen.
  private var cloudflareSektion: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Server (Cloudflare Access)")
      VStack(alignment: .leading, spacing: Mh.abstand5) {
        UrlFeld(wert: $cloudflareUrl, fokus: $urlFokus) { AppSettings.cloudflareBaseUrl = $0 }
        ApiKeyFeld(
          wert: $cfClientId, fokus: $cfIdFokus, titel: "Client-ID",
          hinweis: "Client-ID des Service Tokens, endet üblicherweise auf „.access“."
        ) { AppSettings.cfAccessClientId = $0 }
        ApiKeyFeld(
          wert: $cfClientSecret, fokus: $cfSecretFokus, titel: "Client-Secret",
          hinweis: "Beide Teile nötig. Service Tokens laufen ab, standardmäßig "
            + "nach einem Jahr."
        ) { AppSettings.cfAccessClientSecret = $0 }
        ApiKeyFeld(
          wert: $cloudflareApiKey, fokus: $keyFokus, titel: "API-Key (optional)",
          hinweis: "Nur nötig, wenn der Server hinter Cloudflare zusätzlich einen "
            + "Key erwartet."
        ) { AppSettings.cloudflareApiKey = $0 }
      }
    }
  }

  /// Im Server-Betrieb ist das die Einstellung der Familie: derselbe Haken
  /// wie auf der Webseite, gespeichert auf dem Server. Nur wo kein Server sie
  /// führt (lokaler Modus, älterer Server), gilt der Schalter allein auf
  /// diesem Gerät.
  private var breiWasserSektion: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Brei & Wasser")
      Toggle(isOn: Binding(
        get: { breiWasserSichtbar(server: mode == .demo ? nil : serverBreiWasser, lokal: lokalBreiWasser) },
        set: { breiWasserUmschalten($0) })
      ) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Brei & Wasser erfassen")
            .font(.custom(MhSchrift.medium, size: 16, relativeTo: .body))
            .foregroundStyle(Mh.textStrong)
          Text(
            mode != .demo && serverBreiWasser != nil
              ? "Zusätzliche Auswahl für Brei (g) und Wasser (ml). Gilt für die "
                + "ganze Familie – auch auf der Webseite und anderen Geräten."
              : "Zusätzliche Auswahl für Brei (g) und Wasser (ml)."
          )
          .mhText(.small)
          .foregroundStyle(Mh.textSecondary)
        }
      }
      .tint(Mh.primary)
      .disabled(breiWasserSpeichert)
      .padding(.vertical, Mh.abstand2)
      // Ein Server ohne diese Einstellung kann Brei und Wasser trotzdem
      // ablehnen. Das ist ein Hinweis, kein Riegel.
      if mode != .demo && serverBreiWasser == nil && lokalBreiWasser {
        MhHinweis(
          "Dieser Server hat die Einstellung für deine Familie nicht gemeldet. "
            + "Der Schalter gilt deshalb nur auf diesem Gerät; legst du Brei "
            + "oder Wasser an, kann der Server den Eintrag ablehnen.",
          art: .warnung
        )
        .padding(.top, Mh.abstand2)
      }
    }
    // Beim Öffnen und nach einem Wechsel der Datenquelle frisch vom Server
    // lesen: der Haken kann woanders umgestellt worden sein.
    .task(id: mode) { await breiWasserLaden() }
  }

  private func breiWasserLaden() async {
    serverBreiWasser = AppSettings.serverBreiWasser()
    guard AppSettings.mode != .demo else { return }
    do {
      let neu = try await createConfiguredEntryService().getBreiWasserAktiv()
      BreiWasserEinstellung.uebernimm(neu)
      serverBreiWasser = neu
    } catch {
      // Ohne Verbindung bleibt der zuletzt gemerkte Stand stehen.
    }
  }

  private func breiWasserUmschalten(_ neu: Bool) {
    guard mode != .demo else {
      lokalBreiWasser = neu
      AppSettings.breiWasserAktiviert = neu
      return
    }
    guard !breiWasserSpeichert else { return }
    breiWasserSpeichert = true
    Task {
      defer { breiWasserSpeichert = false }
      let dienst = createConfiguredEntryService()
      do {
        // Kennt der Server die Einstellung nicht, bleibt der Schalter eine
        // Sache dieses Geräts.
        if try await dienst.getBreiWasserAktiv() == nil {
          BreiWasserEinstellung.uebernimm(nil)
          serverBreiWasser = nil
          lokalBreiWasser = neu
          AppSettings.breiWasserAktiviert = neu
        } else {
          let stand = try await dienst.setBreiWasserAktiv(neu)
          BreiWasserEinstellung.uebernimm(stand)
          serverBreiWasser = stand
        }
      } catch {
        meldung = "Brei & Wasser nicht geändert: \(error.localizedDescription)"
      }
    }
  }

  /// Status der Client-Zertifikate samt Ordnerwahl. Standard bleibt der
  /// App-Ordner in der Dateien-App; alternativ lässt sich ein beliebiger
  /// Ordner auswählen, auf den die App per security-scoped Bookmark
  /// zugreift – dieselbe Bedienung wie in „Hello Baby“.
  private var zertifikatsBlock: some View {
    VStack(alignment: .leading, spacing: Mh.abstand3) {
      HStack(alignment: .top, spacing: Mh.abstand3) {
        MhSymbol(certsOk ? "MhCheck" : "MhAlert")
          .foregroundStyle(certsOk ? Mh.successFg : Mh.danger)
          .padding(.top, 1)
        VStack(alignment: .leading, spacing: 2) {
          Text(certsOk ? "Zertifikate gefunden" : "Keine Zertifikate gefunden")
            .font(.custom(MhSchrift.medium, size: 16, relativeTo: .body))
            .foregroundStyle(Mh.textStrong)
          Text("\(CertSource.certFileName) und \(CertSource.keyFileName) – \(certOrt)")
            .mhText(.small).foregroundStyle(Mh.textSecondary)
          if !eigenerCertOrdner {
            Text(
              "Per Dateien-App in den Ordner der App „Stillzeit-Tracker“ kopieren – oder "
                + "unten einen eigenen Ordner wählen.")
              .mhText(.small).foregroundStyle(Mh.textSecondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      zertifikatsButton("Zertifikats-Ordner wählen", "MhFolder") { zeigeOrdnerwahl = true }
      if eigenerCertOrdner {
        zertifikatsButton("Standard: App-Ordner (Dateien-App)", "MhUndo") {
          certSource.nutzeStandardOrdner()
          pruefeZertifikate()
        }
      }
      zertifikatsButton("Erneut prüfen", "MhRefresh") {
        pruefeZertifikate()
        meldung = certsOk ? "Zertifikate gefunden" : "Keine Zertifikate gefunden"
      }
    }
    // Bewusst hier und nicht am Wurzel-View: dort hängt bereits der Importer
    // für Backups, und zwei fileImporter am selben View vertragen sich nicht.
    .fileImporter(isPresented: $zeigeOrdnerwahl, allowedContentTypes: [.folder]) { ergebnis in
      if case .success(let url) = ergebnis {
        do {
          try certSource.uebernehmeOrdner(url: url)
        } catch {
          meldung = "Ordner konnte nicht übernommen werden: \(error.localizedDescription)"
        }
        pruefeZertifikate()
      }
    }
  }

  /// Zweitaktion mit Haarlinie (keine farbige Fläche).
  private func zertifikatsButton(
    _ titel: String, _ symbol: String, _ aktion: @escaping () -> Void
  ) -> some View {
    Button(action: aktion) {
      MhButtonInhalt(titel, symbol: symbol)
    }
    .buttonStyle(.mhZweit)
  }

  private func pruefeZertifikate() {
    // Nebenbei: legt die Hinweisdatei an, falls sie fehlt. Damit laesst sich
    // der App-Ordner in der Dateien-App auch ohne Neustart hervorholen.
    AppOrdner.sichtbarMachen()
    certsOk = certSource.sindVorhanden
    certOrt = certSource.locationLabel
    eigenerCertOrdner = certSource.eigenerOrdner
  }

  private var backupSektion: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Backup")
      VStack(alignment: .leading, spacing: Mh.abstand3) {
        Button {
          exportieren()
        } label: {
          MhButtonInhalt("In iCloud speichern", symbol: "MhUpload")
        }
        .buttonStyle(MhZweitButtonStil(breit: true))
        Button {
          restoreBestaetigen = true
        } label: {
          MhButtonInhalt("Backup wiederherstellen", symbol: "MhDownload")
        }
        .buttonStyle(MhZweitButtonStil(breit: true))
        Text("Im Dateidialog iCloud Drive als Ziel wählen.")
          .mhText(.small).foregroundStyle(Mh.textSecondary)
      }
    }
  }

  private var erklaerung: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Erklärung")
      Button {
        infoTitel = "Aufbau API"
        infoText = SettingsView.apiInfoText
      } label: {
        MhListenZeile("Aufbau API", symbol: "MhCloud", pfeil: true)
      }
      .buttonStyle(.plain)
      MhTrennlinie()
      Button {
        infoTitel = "Aufbau Datenbank"
        infoText = SettingsView.dbInfoText
      } label: {
        MhListenZeile("Aufbau Datenbank", symbol: "MhFile", pfeil: true)
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: - Backup-Logik

  private func exportieren() {
    Task {
      do {
        let rows = try await DemoService.shared.exportRows()
        exportDokument = BackupDokument(daten: try LocalBackupService.exportJson(rows))
      } catch {
        meldung = "Backup fehlgeschlagen: \(error.localizedDescription)"
      }
    }
  }

  private func wiederherstellen(_ ergebnis: Result<URL, Error>) {
    Task {
      do {
        let url = try ergebnis.get()
        guard url.startAccessingSecurityScopedResource() else {
          throw ServiceError(message: "Datei ließ sich nicht öffnen.")
        }
        defer { url.stopAccessingSecurityScopedResource() }
        let rows = try LocalBackupService.parseUndValidiere(
          try LocalBackupService.leseBegrenzt(url))
        try await DemoService.shared.replaceAll(rows)
        meldung = "Backup wiederhergestellt: \(rows.count) Einträge"
      } catch {
        meldung = "Wiederherstellung fehlgeschlagen: \(error.localizedDescription)"
      }
    }
  }
}

// MARK: - Bausteine

/// Wahl der Datenquelle: Optionsfeld links, Titel und Erklärung daneben.
private struct ModusZeile: View {
  let gewaehlt: Bool
  let titel: String
  let untertitel: String
  let onWahl: () -> Void

  var body: some View {
    Button(action: onWahl) {
      HStack(spacing: Mh.abstand3) {
        Optionsfeld(gewaehlt: gewaehlt)
        VStack(alignment: .leading, spacing: 2) {
          Text(titel)
            .font(.custom(MhSchrift.medium, size: 16, relativeTo: .body))
            .foregroundStyle(Mh.textStrong)
          Text(untertitel).mhText(.small).foregroundStyle(Mh.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.vertical, Mh.abstand3)
      .frame(minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(gewaehlt ? [.isSelected] : [])
  }
}

/// Rundes Optionsfeld: Linie wie die Symbole, gewählt mit Punkt in `primary`.
private struct Optionsfeld: View {
  let gewaehlt: Bool

  var body: some View {
    ZStack {
      Circle().stroke(gewaehlt ? Mh.primary : Mh.textTertiary, lineWidth: 1.5)
      if gewaehlt {
        Circle().fill(Mh.primary).frame(width: 10, height: 10)
      }
    }
    .frame(width: 20, height: 20)
    .accessibilityHidden(true)
  }
}

private struct UrlFeld: View {
  @Binding var wert: String
  var fokus: FocusState<Bool>.Binding
  let onAenderung: (String) -> Void

  var body: some View {
    MhFeld("API-URL", hinweis: "Basis-URL der API inkl. abschließendem /") {
      TextField("https://…", text: $wert)
        .textFieldStyle(.mh)
        .keyboardType(.URL)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .focused(fokus)
        .onChange(of: wert) { neu in onAenderung(neu) }
    }
  }
}

/// Eingabefeld für einen API-Key: verdeckt, mit Auge zum Aufdecken.
private struct ApiKeyFeld: View {
  @Binding var wert: String
  var fokus: FocusState<Bool>.Binding
  var titel: String = "API-Key (optional)"
  let hinweis: String
  let onAenderung: (String) -> Void

  @State private var sichtbar = false

  var body: some View {
    MhFeld(titel, hinweis: hinweis) {
      HStack(spacing: 0) {
        Group {
          if sichtbar {
            TextField("", text: $wert)
          } else {
            SecureField("", text: $wert)
          }
        }
        .mhText(.body)
        .foregroundStyle(Mh.text)
        .tint(Mh.primary)
        .focused(fokus)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .accessibilityLabel(titel)
        .onChange(of: wert) { neu in onAenderung(neu) }
        MhSymbolButton(
          sichtbar ? "MhEyeOff" : "MhEye",
          beschreibung: sichtbar ? "Key verbergen" : "Key anzeigen"
        ) {
          sichtbar.toggle()
        }
      }
      .padding(.leading, Mh.abstand3)
      .frame(minHeight: Mh.touch)
      .background(
        RoundedRectangle(cornerRadius: Mh.radiusMd, style: .continuous).fill(Mh.fieldBg))
      .overlay(
        RoundedRectangle(cornerRadius: Mh.radiusMd, style: .continuous)
          .stroke(Mh.borderStrong, lineWidth: 1))
    }
  }
}

private struct InfoSheet: View {
  let titel: String
  let text: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          MhKopf(titel)
          Text(text)
            .mhText(.body)
            .foregroundStyle(Mh.text)
            .textSelection(.enabled)
        }
        .padding(.bottom, Mh.abstand8)
        .mhSeite()
      }
      .background(Mh.bg.ignoresSafeArea())
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Schließen") { dismiss() }
            .font(MhTextStil.button.font)
            .foregroundStyle(Mh.link)
        }
      }
    }
  }
}

/// FileDocument-Hülle für den Export-Dialog.
struct BackupDokument: FileDocument {
  static let readableContentTypes: [UTType] = [.json]
  let daten: Data

  init(daten: Data) { self.daten = daten }

  init(configuration: ReadConfiguration) throws {
    daten = configuration.file.regularFileContents ?? Data()
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: daten)
  }
}

// MARK: - Info-Texte (identisch zur Flutter-/Android-App)

extension SettingsView {
  static let apiInfoText = """
    Die App spricht eine REST-API unter der eingestellten Basis-URL an. Alle Antworten sind JSON.

    Endpunkte:

    • GET <Basis-URL>
      Alle Einträge: {"entries": [...]}

    • GET <Basis-URL>?action=heute
      Tagesstatistik: gesamt, links, rechts, beidseitig, flasche, total_ml, total_minuten \
    sowie brei, wasser, total_g_brei, total_ml_wasser und brei_wasser_aktiv. \
    "gesamt" zählt dabei weiterhin nur Milchmahlzeiten.

    • GET <Basis-URL>?action=last
      Letzter Eintrag (oder leeres Objekt)

    • GET <Basis-URL>?action=einstellungen
      Einstellung der Familie: {"brei_wasser_aktiv": true|false}

    • POST <Basis-URL>?action=einstellungen
      Einstellung ändern, Body {"brei_wasser_aktiv": true} oder \
    {"brei_wasser_aktiv": false} (ein echter Wahrheitswert). Antwort ist der neue \
    Stand. Derselbe Wert wie der Haken auf der Webseite.

    • POST <Basis-URL>
      Neuen Eintrag anlegen, Body z. B.:
      {"seite": "Links", "dauer_minuten": 12}
      {"seite": "Links"}
      {"seite": "Flasche", "menge": 120, "flaschen_art": "Pre"}
      {"seite": "Brei", "menge": 90} bzw. {"seite": "Wasser", "menge": 30}
      Optional "create_time" als ISO 8601 mit Zeitzonen-Offset, z. B. 2026-06-10T14:30:00+02:00

    • PATCH <Basis-URL>?id=42
      Flasche ändern: {"menge": 150, "flaschen_art": "Mutter"}
      Brei/Wasser ändern: {"menge": 120}
      Stilldauer ändern: {"dauer_minuten": 15}

    • DELETE <Basis-URL>?id=42
      Eintrag löschen

    Gültige Werte für "seite": Links, Rechts, Beidseitig, Flasche sowie – wenn die \
    Einstellung "Brei & Wasser" der Familie aktiv ist (?action=einstellungen bzw. \
    ?action=heute liefern "brei_wasser_aktiv") – Brei und Wasser. Ist sie aus, \
    liefert der Server Brei und Wasser nirgends aus, auch nicht im Verlauf; \
    gelöscht wird dabei nichts.

    Authentifizierung je nach Datenquelle:
    • Server (mTLS-API): Client-Zertifikat (client.crt + client.key), optional \
    zusätzlich der Header "X-API-Key: <Key>"
    • Server (API-Key): HTTP-Header "X-API-Key: <Key>"
    • Server (Cloudflare Access): Header "CF-Access-Client-Id: <ID>" und \
    "CF-Access-Client-Secret: <Secret>", optional zusätzlich "X-API-Key: <Key>"

    Ein Eintrag hat die Felder id, create_time, seite, menge (bei Flasche/Wasser in ml, bei \
    Brei in g), einheit ("ml", "g" oder null), flaschen_art (Pre oder Mutter, nur bei Flasche) \
    und dauer_minuten (optionale Stilldauer in Minuten, nur bei Links/Rechts/Beidseitig). \
    Fehler kommen als {"error": "..."} mit passendem HTTP-Statuscode.
    """

  static let dbInfoText = """
    Im Modus "Lokal (SQLite)" speichert die App alle Einträge in der Datenbank stillzeit_demo.db \
    im app-privaten Speicher. Andere Apps haben keinen Zugriff, es findet keine Synchronisation statt.

    Tabelle "entries":

    • id
      INTEGER, Primärschlüssel (Auto-Increment)

    • create_time
      TEXT, Zeitpunkt als ISO 8601 in UTC gespeichert (dadurch chronologisch sortierbar), \
    Anzeige in lokaler Zeit

    • seite
      TEXT: Links, Rechts, Beidseitig, Flasche, Brei oder Wasser

    • menge
      INTEGER, Menge (Flasche/Wasser in ml, Brei in g) – sonst NULL

    • flaschen_art
      TEXT, Pre oder Mutter – nur bei Flasche gesetzt, bei älteren Einträgen ggf. NULL

    • dauer_minuten
      INTEGER, optionale Stilldauer in Minuten – nur bei Links/Rechts/Beidseitig gesetzt, sonst NULL

    Die Server-API verwendet dasselbe Datenmodell, Einträge sind also identisch aufgebaut \
    (id, create_time, seite, menge, flaschen_art, dauer_minuten).

    Sicherung & Gerätewechsel

    Die Einträge liegen in der SQLite-Datei im app-privaten Speicher und werden \
    vom iCloud-Backup mitgesichert – nach einer Wiederherstellung sind sie also wieder da.

    Die API-Keys liegen dagegen nicht in den Einstellungen, sondern in der Keychain. \
    Sie wandern beim Direkttransfer auf ein neues Gerät (Schnellstart) und im \
    verschlüsselten Backup über den Computer mit, lassen sich aus einem \
    iCloud-Backup aber nicht wiederherstellen. Das ist Absicht: die Schlüssel \
    sollen nicht auf fremden Servern liegen. Nach einer Wiederherstellung aus \
    iCloud sind sie einmal neu einzutragen.

    Client-Zertifikate (client.crt / client.key) liegen im App-Ordner der \
    Dateien-App und sind nach einem Gerätewechsel gegebenenfalls neu abzulegen. \
    Alternativ lässt sich oben ein beliebiger anderer Ordner auswählen; der \
    Zugriff darauf wird als Lesezeichen gespeichert. Nach einer \
    Wiederherstellung auf einem neuen Gerät zeigt das Lesezeichen ins Leere – \
    die App meldet das und bittet darum, den Ordner erneut auszuwählen.

    Unabhängig davon lässt sich hier jederzeit ein eigenes Backup als \
    JSON-Datei sichern und wieder einspielen.
    """
}
