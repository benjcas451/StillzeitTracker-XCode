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

// MARK: - Info-Texte (wie in der Android-App; die Teile zur Ablage auf dem Gerät sind eigene)

extension SettingsView {
  static let apiInfoText = """
    Kurz gesagt

    Im Modus "Lokal (SQLite)" bleibt alles auf diesem Gerät. Dann ist diese Seite nicht nötig.

    In den Server-Modi speichert die App ihre Einträge auf einem eigenen Server, damit mehrere Geräte dieselben Daten sehen. Dafür braucht der Server eine kleine Schnittstelle (API), die die Aufrufe unten beantwortet. Diese Schnittstelle gehört nicht zur App, man richtet sie selbst ein.

    Eigenen Server einrichten

    1. Man braucht Webspace oder einen Server mit HTTPS, PHP und einer MariaDB- oder MySQL-Datenbank. Ein übliches Hosting-Paket genügt, wenn es neben GET und POST auch die Methoden PATCH und DELETE durchlässt. Die App ändert und löscht Einträge damit.
    2. In der Datenbank die Tabelle anlegen. Der Befehl dafür steht unter "Aufbau Datenbank".
    3. Einen Ordner anlegen, zum Beispiel https://example.org/stillzeit-tracker/api/, und dort eine Datei index.php ablegen, die die Aufrufe unten beantwortet. Diese Seite enthält alles, was ein Entwickler oder eine KI braucht, um die Datei zu schreiben.
    4. Einen langen, zufälligen API-Key festlegen. Der Server antwortet nur, wenn die Anfrage ihn im Header "X-API-Key" mitbringt, sonst mit dem Status 401.
    5. In der App die Datenquelle "Server (API-Key)" wählen, als API-URL den Ordner mit Schrägstrich am Ende eintragen (https://example.org/stillzeit-tracker/api/) und den Key hinterlegen. Die App hängt keinen Dateinamen an. Diese Adresse heißt unten <Basis-URL>.

    Grundregeln

    • Alle Antworten sind JSON in UTF-8. Zahlen stehen als Zahlen im JSON, nicht als Text in Anführungszeichen.
    • Fehler kommen als {"error": "Text"} mit passendem HTTP-Status: 400 bei falscher Eingabe, 401 bei fehlendem oder falschem Key, 404 wenn es den Eintrag nicht gibt, 405 bei einer Methode, die der Server nicht kennt.
    • Zeitpunkte speichert der Server in UTC. In den Antworten stehen sie als ISO 8601 mit Zeitzonen-Versatz, zum Beispiel 2026-06-10T14:30:00+02:00.
    • "Heute" und "gestern" sind Kalendertage. Der Server der Entwickler rechnet sie in der Zeitzone Europe/Berlin.
    • Ein Eintrag sieht in allen Antworten gleich aus:
      {"id": 42, "create_time": "2026-06-10T14:30:00+02:00", "seite": "Flasche", "menge": 120, "einheit": "ml", "flaschen_art": "Pre", "dauer_minuten": null}
      "seite": Links, Rechts, Beidseitig, Flasche, Brei oder Wasser, genau so geschrieben. Einträge mit einem anderen Wert blendet die App aus.
      "menge": nur bei Flasche und Wasser (in ml) und bei Brei (in g), sonst null.
      "einheit": "ml", "g" oder null, passend zu "seite". Fehlt das Feld, leitet die App die Einheit selbst ab.
      "flaschen_art": Pre oder Mutter, nur bei Flasche, sonst null.
      "dauer_minuten": Stilldauer in Minuten, nur bei Links, Rechts und Beidseitig, sonst null.

    Diese Aufrufe braucht die App

    • GET <Basis-URL>
      Füllt die Liste auf der Startseite.
      Antwort: {"entries": [Eintrag, Eintrag]}
      Der Server liefert die Einträge von heute und gestern, neueste zuerst. Ältere Einträge bleiben gespeichert und zählen im Verlauf mit.

    • GET <Basis-URL>?action=heute
      Füllt die Zahlen unter "Heute".
      Antwort: {"gesamt": 8, "links": 3, "rechts": 2, "beidseitig": 1, "flasche": 2, "total_ml": 240, "total_minuten": 75, "brei": 1, "wasser": 2, "total_g_brei": 90, "total_ml_wasser": 60, "brei_wasser_aktiv": true}
      "links", "rechts", "beidseitig", "flasche", "brei" und "wasser" sind die Anzahl der Einträge heute.
      "gesamt" zählt nur die Milchmahlzeiten (Links, Rechts, Beidseitig, Flasche). Brei und Wasser zählen dort nicht mit.
      "total_ml" ist die Flaschenmenge heute, "total_minuten" die Stilldauer, "total_g_brei" und "total_ml_wasser" sind die Mengen an Brei und Wasser.
      "brei_wasser_aktiv" ist der Stand der Einstellung "Brei & Wasser", siehe unten.
      Fehlt eine Zahl, rechnet die App mit 0.

    • POST <Basis-URL>
      Legt einen Eintrag an. Body je nach Art:
      {"seite": "Links", "dauer_minuten": 12}
      {"seite": "Links"}
      {"seite": "Flasche", "menge": 120, "flaschen_art": "Pre"}
      {"seite": "Brei", "menge": 90}
      {"seite": "Wasser", "menge": 30}
      Dazu wahlweise "create_time" als ISO 8601 mit Zeitzonen-Versatz, zum Beispiel "2026-06-10T14:30:00+02:00". Fehlt das Feld, nimmt der Server die aktuelle Zeit.
      Bei Flasche, Brei und Wasser ist "menge" Pflicht (0 oder mehr). "flaschen_art" und "dauer_minuten" sind freiwillig.
      Antwort: Status 201 und der neue Eintrag.
      Bei unbekannter Seite, fehlender Menge oder falscher Flaschenart kommt 400.

    • PATCH <Basis-URL>?id=42
      Ändert einen Eintrag.
      Flasche: {"menge": 150, "flaschen_art": "Mutter"}
      Brei oder Wasser: {"menge": 120}
      Stilldauer: {"dauer_minuten": 15}
      Antwort: {"success": true, "id": 42} und dazu die geänderten Felder. Die App wertet nur aus, ob der Aufruf geklappt hat.
      Gibt es die ID nicht oder passt die Änderung nicht zur Art des Eintrags, kommt 404. "flaschen_art" bei einem Eintrag, der keine Flasche ist, ergibt 400.
      Kann die Wear-OS-Uhr kein PATCH senden, schickt sie POST mit dem Header "X-HTTP-Method-Override: PATCH". Der Server der Entwickler behandelt das wie PATCH.

    • DELETE <Basis-URL>?id=42
      Löscht einen Eintrag.
      Antwort: {"success": true}. Gibt es die ID nicht, kommt 404.

    • GET <Basis-URL>?action=einstellungen
      Liest die Einstellung "Brei & Wasser" der Familie: {"brei_wasser_aktiv": true} oder {"brei_wasser_aktiv": false}. Solange nie etwas gespeichert wurde, gilt false.

    • POST <Basis-URL>?action=einstellungen
      Ändert die Einstellung. Body: {"brei_wasser_aktiv": true} oder {"brei_wasser_aktiv": false}. Es muss ein echter Wahrheitswert sein, kein Text und keine Zahl, sonst kommt 400.
      Antwort: der neue Stand, im selben Format wie beim Lesen.

    • GET <Basis-URL>?action=verlauf&zeitraum=7t
      Liefert die fertig gerechneten Diagramme für die Ansicht "Verlauf". Zeiträume: 7t, 30t, 6m, 1j. Bei einem anderen Wert kommt 400.
      Der Aufbau der Antwort steht weiter unten. Die Antwort muss "version": 1 tragen. Fehlt dieser Aufruf auf dem Server, zeigt nur die Ansicht "Verlauf" eine Meldung statt der Diagramme, alles andere funktioniert.

    Sprechen die Uhr-Apps den Server direkt an, nutzen sie dieselben Aufrufe: Liste, Anlegen und Ändern, die Apple Watch zusätzlich action=heute.

    Brei & Wasser

    Die Einstellung gilt für die ganze Familie und liegt auf dem Server. Die App liest sie bei jedem Laden aus action=heute und in den Einstellungen aus action=einstellungen. Der Schalter "Brei & Wasser erfassen" schreibt sie mit POST zurück.

    • Eingeschaltet: Brei und Wasser sind als "seite" erlaubt und erscheinen in Liste, Tageszahlen und Verlauf.
    • Ausgeschaltet: Der Server lehnt neue Brei- und Wasser-Einträge mit 400 ab und liefert vorhandene nirgends aus, auch nicht im Verlauf. In action=heute stehen "brei", "wasser", "total_g_brei" und "total_ml_wasser" dann auf 0. Gelöscht wird nichts. Nach dem Einschalten sind die Einträge wieder da.
    • Ein eigener Server ohne diese Einstellung lässt "brei_wasser_aktiv" in action=heute weg und antwortet auf GET action=einstellungen mit einem leeren Objekt {}. Dann gilt der Schalter nur auf dem jeweiligen Gerät, und der Server sollte Brei und Wasser immer annehmen. Antwortet er auf action=einstellungen mit einem Fehler, lässt sich der Schalter in der App nicht umstellen.

    Weitere Aufrufe des Servers

    Die App nutzt sie nicht. Sie sind praktisch für andere Programme, etwa eine Haussteuerung.

    • GET <Basis-URL>?action=last
      Letzter Eintrag, aufgebaut wie oben, dazu "zeit_kurz": "14:30". Ohne Einträge: {}

    • DELETE <Basis-URL>?action=last
      Löscht den letzten Eintrag. Antwort: {"success": true} und dazu die Felder des gelöschten Eintrags samt "zeit_kurz". Ohne Einträge kommt 404.

    • PATCH und DELETE mit der ID im Pfad statt als "?id=42": <Basis-URL>entries/42

    • POST mit dem Header "X-HTTP-Method-Override: DELETE" wirkt wie DELETE. Das hilft Programmen, die kein DELETE senden können. Für PATCH gilt dasselbe.

    Antwort von action=verlauf

    Der Server rechnet alles aus, die App zeichnet nur. Beispiel, gekürzt:

    {"version": 1, "app": "stillzeit", "zeitraum": "7t", "zeitzone": "Europe/Berlin",
     "von": "2026-06-04", "bis": "2026-06-10", "buendel": "tag",
     "achse": [{"von": "2026-06-04", "bis": "2026-06-04", "label": "Do", "lang": "Donnerstag, 04.06.2026", "teilweise": false}],
     "zusammenfassung": [{"name": "Ø Mahlzeiten pro Tag", "wert": 8.0, "einheit": ""}],
     "diagramme": [{"id": "mahlzeiten", "art": "balken", "titel": "Mahlzeiten pro Tag", "einheit": "", "gestapelt": true,
       "reihen": [{"id": "brust", "name": "Brust", "farbe": "data-1", "werte": [6, 7, null]}]}]}

    • "achse" hat einen Eintrag je Balken, von alt nach neu. Bei 7t und 30t ist das ein Tag, bei 6m eine Kalenderwoche (26 Wochen), bei 1j ein Monat (12 Monate). "label" ist die kurze Beschriftung, "lang" die ausgeschriebene. "teilweise" ist wahr beim Abschnitt, der noch läuft: heute, die laufende Woche oder der laufende Monat.
    • Bei Woche und Monat stehen die Werte als Durchschnitt pro Tag.
    • "zusammenfassung" sind die Kennzahlen über den Diagrammen.
    • Jedes Diagramm hat "id", "art", "titel" und "einheit".
      art "balken": "gestapelt" (wahr oder falsch) und "reihen". Jede Reihe hat "id", "name", "farbe" und "werte" mit genau so vielen Zahlen wie "achse". null bedeutet Lücke, 0 bedeutet nichts an diesem Tag.
      art "kurve": wie Balken, als Linie gezeichnet.
      art "kreis": "segmente" mit "id", "name", "farbe" und "wert".
    • "farbe" ist ein Name von "data-1" bis "data-6", kein Farbwert.

    Der Server der Entwickler liefert für den Stillzeit-Tracker: Balken "Mahlzeiten pro Tag" (gestapelt nach Brust, Flasche und Brei), Kurve "Stillzeit pro Tag" in Minuten, Kurve "Flasche pro Tag" in Millilitern und Kreis "Anteile" (Links, Rechts, Beidseitig, Flasche, Brei, Wasser). Die Kennzahlen heißen "Ø Mahlzeiten pro Tag", "Ø Stillzeit pro Tag" und "Ø Flasche pro Tag". Wasser zählt nicht als Mahlzeit. Die Reihe Brei erscheint nur, wenn es im Zeitraum Brei-Einträge gibt. Ist "Brei & Wasser" ausgeschaltet, fehlen Brei und Wasser überall. Die App zeichnet jedes Diagramm, das der Server schickt.

    Anmeldung

    • Die App sendet den Header "X-API-Key: <Key>" in allen Server-Modi mit, sobald ein Key eingetragen ist.
    • "Server (API-Key)": Der Key ist der einzige Schutz. Unbedingt HTTPS verwenden.
    • "Server (mTLS-API)": ein Client-Zertifikat (client.crt und client.key). Der Key ist hier ein freiwilliger Zusatz. Das Zertifikat prüft der Webserver, nicht die index.php. Der Server der Entwickler verlangt bei gültigem Zertifikat keinen Key.
    • "Server (Cloudflare Access)": die Header "CF-Access-Client-Id: <ID>" und "CF-Access-Client-Secret: <Secret>". Cloudflare prüft sie, bevor die Anfrage den Server erreicht. Auch hier ist das Key-Feld in der App freiwillig. Der Server der Entwickler verlangt den Key aber weiterhin.
    • Ohne gültige Anmeldung antwortet der Server mit 401 und {"error": "Unauthorized"}.
    """

  static let dbInfoText = """
    Es gibt zwei Datenbanken, je nach Datenquelle: eine auf diesem Gerät und eine auf dem eigenen Server.

    Auf diesem Gerät (Modus "Lokal (SQLite)")

    Die App speichert alle Einträge in der Datei stillzeit_demo.db im Ordner der App. Dieser Ordner ist auch in der Dateien-App zu sehen. Wer die Datei dort löscht, löscht alle Einträge. Es findet keine Synchronisation statt. Die App legt die Tabelle selbst an, man muss nichts einrichten.

    Tabelle "entries":

    • id
      INTEGER, Primärschlüssel (Auto-Increment)

    • create_time
      TEXT, Zeitpunkt als ISO 8601 in UTC gespeichert (dadurch chronologisch sortierbar), Anzeige in lokaler Zeit

    • seite
      TEXT: Links, Rechts, Beidseitig, Flasche, Brei oder Wasser

    • menge
      INTEGER, Menge (Flasche/Wasser in ml, Brei in g) – sonst NULL

    • flaschen_art
      TEXT, Pre oder Mutter – nur bei Flasche gesetzt, bei älteren Einträgen ggf. NULL

    • dauer_minuten
      INTEGER, optionale Stilldauer in Minuten – nur bei Links/Rechts/Beidseitig gesetzt, sonst NULL

    Die Zahlen unter "Heute" rechnet die App aus diesen Einträgen. Die Liste zeigt heute und gestern. Ältere Einträge bleiben gespeichert und sind im JSON-Backup enthalten. Die Ansicht "Verlauf" zeigt in diesem Modus nur Beispieldaten, echte Diagramme rechnet ein Server. Ob Brei und Wasser angeboten werden, bestimmt hier der Schalter "Brei & Wasser erfassen" auf diesem Gerät.

    Auf dem eigenen Server (Server-Modi)

    Der Server braucht eine Tabelle mit denselben Feldern. Für MariaDB oder MySQL legt dieser Befehl sie an:

    CREATE TABLE still_data (
      id INT AUTO_INCREMENT PRIMARY KEY,
      create_time DATETIME NOT NULL,
      seite VARCHAR(16) NOT NULL,
      menge INT NULL,
      flaschen_art VARCHAR(16) NULL,
      dauer_minuten INT NULL,
      KEY idx_create_time (create_time)
    ) CHARACTER SET utf8mb4;

    • create_time: Zeitpunkt in UTC
    • seite: Links, Rechts, Beidseitig, Flasche, Brei oder Wasser
    • menge: nur bei Flasche und Wasser (ml) und bei Brei (g), sonst NULL
    • flaschen_art: Pre oder Mutter, nur bei Flasche, sonst NULL
    • dauer_minuten: Stilldauer in Minuten, nur bei Links, Rechts und Beidseitig, sonst NULL

    Die Einheit (ml oder g) steht nicht in der Tabelle. Der Server leitet sie aus "seite" ab.

    Wer eine ältere Tabelle ohne Flaschenart oder Dauer hat, ergänzt die Spalten so:

    ALTER TABLE still_data ADD COLUMN flaschen_art VARCHAR(16) NULL AFTER menge;
    ALTER TABLE still_data ADD COLUMN dauer_minuten INT NULL AFTER flaschen_art;

    Die Einstellung "Brei & Wasser" ist ein einzelner Ja/Nein-Wert für die ganze Familie. Der Server der Entwickler legt ihn in einer kleinen Datei ab, nicht in der Datenbank. Ein eigener Server kann ihn ablegen, wo er will. Solange nichts gespeichert ist, gilt nein. Wird die Einstellung ausgeschaltet, bleiben Brei- und Wasser-Einträge in der Tabelle, der Server zeigt sie nur nicht mehr.

    Welche Aufrufe der Server beantworten muss, steht unter "Aufbau API".

    Sicherung & Gerätewechsel

    Die Einträge liegen in der SQLite-Datei im Ordner der App und werden \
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
