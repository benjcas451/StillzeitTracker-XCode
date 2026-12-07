import Foundation
import Security

/// Spricht die Stillzeit-Tracker-REST-API an. Authentifizierung per
/// mTLS-Client-Zertifikat (`certSource`), per API-Key (`X-API-Key`-Header),
/// per Cloudflare Service Token (`cfToken`) oder per Kombination davon.
/// Endpunkte und JSON-Felder identisch zur Flutter-/Android-App.
final class ApiService: NSObject, EntryService {

  private let baseURL: String
  private let apiKey: String?
  private let cfToken: CloudflareServiceToken?
  private let certSource: CertSource?
  // Wird beim ersten Request gesetzt; parallele Erst-Requests erzeugen die
  // Identity schlimmstenfalls doppelt (idempotent, gleicher Keychain-Eintrag).
  nonisolated(unsafe) private var identity: SecIdentity?

  // Im init erzeugt (delegate braucht self) und danach nie mehr geschrieben;
  // lazy wäre bei parallelen Erst-Requests nicht threadsicher.
  nonisolated(unsafe) private var session: URLSession!

  /// `konfiguration` ist nur für Tests gedacht (nachgestellter Server).
  init(
    baseURL: String, certSource: CertSource? = nil, apiKey: String? = nil,
    cfToken: CloudflareServiceToken? = nil,
    konfiguration: URLSessionConfiguration = .ephemeral
  ) {
    self.baseURL = baseURL
    self.certSource = certSource
    self.apiKey = apiKey
    self.cfToken = cfToken
    super.init()
    let configuration = konfiguration
    configuration.timeoutIntervalForRequest = 20
    session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
  }

  // MARK: - EntryService

  func getEntries() async throws -> [Entry] {
    let data = try await send("GET", query: nil, body: nil)
    let raw = data["entries"] as? [[String: Any]] ?? []
    return raw.compactMap(Self.eintragAusJson)
  }

  func getToday() async throws -> TodayStats {
    let data = try await send("GET", query: "action=heute", body: nil)
    func v(_ key: String) -> Int { data[key] as? Int ?? 0 }
    // nil heißt: der Server meldet die Einstellung nicht – das ist nicht „aus“.
    let gemeldet = BreiWasserEinstellung.lesen(aus: data)
    return TodayStats(
      gesamt: v("gesamt"), links: v("links"), rechts: v("rechts"),
      beidseitig: v("beidseitig"), flasche: v("flasche"),
      totalMl: v("total_ml"), totalMinuten: v("total_minuten"),
      brei: v("brei"), wasser: v("wasser"),
      totalGBrei: v("total_g_brei"), totalMlWasser: v("total_ml_wasser"),
      breiWasserAktiv: gemeldet == true, breiWasserVomServer: gemeldet)
  }

  // MARK: - Einstellungen der Familie

  /// Query für Lesen und Schreiben der Einstellungen.
  static let einstellungenQuery = "action=einstellungen"

  func getBreiWasserAktiv() async throws -> Bool? {
    let data = try await send("GET", query: Self.einstellungenQuery, body: nil)
    return BreiWasserEinstellung.lesen(aus: data)
  }

  func setBreiWasserAktiv(_ aktiv: Bool) async throws -> Bool {
    // Ein echter JSON-Wahrheitswert: "true", 1 oder "ja" weist der Server ab.
    let data = try await send(
      "POST", query: Self.einstellungenQuery, body: [BreiWasserEinstellung.feld: aktiv])
    guard let neu = BreiWasserEinstellung.lesen(aus: data) else {
      throw ServiceError(message: "Dieser Server kennt die Einstellung „Brei & Wasser“ nicht.")
    }
    return neu
  }

  @discardableResult
  func createEntry(
    seite: Seite, menge: Int?, flaschenArt: FlaschenArt?, dauerMinuten: Int?, createTime: Date?
  ) async throws -> Entry {
    var body: [String: Any] = ["seite": seite.apiValue]
    if seite.hatMenge {
      body["menge"] = menge ?? 0
      // flaschen_art akzeptiert der Server nur bei der Flasche (sonst 400).
      if seite.isFlasche, let flaschenArt { body["flaschen_art"] = flaschenArt.apiValue }
    }
    if seite.hatDauer, let dauerMinuten { body["dauer_minuten"] = dauerMinuten }
    if let createTime { body["create_time"] = IsoZeit.apiString(from: createTime) }
    let data = try await send("POST", query: nil, body: body)
    guard let entry = Self.eintragAusJson(data) else {
      throw ServiceError(message: "Unerwartete Antwort der API.")
    }
    return entry
  }

  func updateFlasche(id: Int64, menge: Int, flaschenArt: FlaschenArt) async throws {
    _ = try await send(
      "PATCH", query: "id=\(id)",
      body: ["menge": menge, "flaschen_art": flaschenArt.apiValue])
  }

  func updateMenge(id: Int64, menge: Int) async throws {
    _ = try await send("PATCH", query: "id=\(id)", body: ["menge": menge])
  }

  func updateDauer(id: Int64, dauerMinuten: Int) async throws {
    _ = try await send("PATCH", query: "id=\(id)", body: ["dauer_minuten": dauerMinuten])
  }

  func deleteEntry(id: Int64) async throws {
    _ = try await send("DELETE", query: "id=\(id)", body: nil)
  }

  // MARK: - Verlauf

  /// Rohantwort der Ansicht „Verlauf“ (`GET <Basis>?action=verlauf&zeitraum=…`,
  /// JSON nach Verlauf-Vertrag). Unausgepackt, damit die App sie unverändert
  /// zwischenspeichern kann; der Server rechnet, die App zeichnet nur.
  func verlaufRoh(zeitraum: String) async throws -> Data {
    try await sendeRoh("GET", query: Self.verlaufQuery(zeitraum: zeitraum), body: nil)
  }

  /// Query des Verlauf-Abrufs, in derselben Form wie `action=heute`.
  static func verlaufQuery(zeitraum: String) -> String {
    let wert = zeitraum.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    return "action=verlauf&zeitraum=\(wert)"
  }

  // MARK: - Transport

  private func send(_ method: String, query: String?, body: [String: Any]?) async throws
    -> [String: Any]
  {
    let data = try await sendeRoh(method, query: query, body: body)
    if data.isEmpty { return [:] }
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw ServiceError(message: "Unerwartete Antwort (kein JSON).")
    }
    return json
  }

  /// Schickt die Anfrage mit dem Schutz des gewählten Zugangs (mTLS, API-Key,
  /// Cloudflare Service Token) und liefert den Antworttext eines 2xx.
  private func sendeRoh(_ method: String, query: String?, body: [String: Any]?) async throws
    -> Data
  {
    guard !baseURL.isEmpty else {
      throw ServiceError(
        message: "Keine API-URL konfiguriert. Bitte in den Einstellungen die "
          + "Basis-URL des Servers hinterlegen.")
    }
    // Query-Form `?id=43` statt Pfad-Form. Die Pfad-Form wird inzwischen
    // serverseitig geroutet; die Query-Form funktioniert aber auf allen Hosts
    // inklusive der Legacy-Route ohne `/api/` – dabei bleiben.
    let text = query == nil ? baseURL : "\(baseURL)?\(query!)"
    guard let url = URL(string: text) else {
      throw ServiceError(message: "Ungültige API-URL: \(baseURL)")
    }

    // mTLS-Identity beim ersten Zugriff aus den PEM-Dateien bauen.
    if identity == nil, let certSource {
      let (cert, key) = try certSource.readCredentials()
      identity = try ClientIdentity.make(certPEM: cert, keyPEM: key)
    }

    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let apiKey, !apiKey.isEmpty {
      request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
    }
    if let cfToken { cfToken.anwenden(auf: &request) }
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    }

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      // Den URLError-Code festhalten: daran hängt, ob die Aktion in die
      // Offline-Warteschlange darf oder ob sie schon ausgeführt sein könnte.
      throw ServiceError(
        message: Netzfehler.meldung(error), netzfehler: Netzfehler.aus(error))
    }

    guard let http = response as? HTTPURLResponse else {
      throw ServiceError(message: "Unerwartete Antwort des Servers.")
    }
    if let hinweis = CloudflareServiceToken.abweisung(http) {
      throw ServiceError(message: hinweis)
    }
    guard (200..<300).contains(http.statusCode) else {
      throw ServiceError(message: "Fehler \(http.statusCode): \(Self.meldung(aus: data))")
    }
    return data
  }

  /// Zieht `{"error": "..."}` heraus bzw. kürzt eine HTML-Fehlerseite.
  private static func meldung(aus data: Data) -> String {
    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let text = json["error"] as? String, !text.isEmpty
    {
      return text
    }
    let text = String(data: data, encoding: .utf8) ?? ""
    let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if clean.isEmpty { return "Anfrage fehlgeschlagen" }
    return clean.count > 200 ? String(clean.prefix(200)) + "…" : clean
  }

  private static func eintragAusJson(_ json: [String: Any]) -> Entry? {
    guard
      let id = json["id"] as? Int,
      let zeitText = json["create_time"] as? String,
      let zeit = IsoZeit.parse(zeitText),
      // Einträge unbekannter Art (künftige Servererweiterungen) ausblenden.
      let seite = Seite.fromApi(json["seite"] as? String)
    else { return nil }
    return Entry(
      id: Int64(id),
      createTime: zeit,
      seite: seite,
      menge: json["menge"] as? Int,
      flaschenArt: FlaschenArt.fromApi(json["flaschen_art"] as? String),
      dauerMinuten: json["dauer_minuten"] as? Int,
      einheit: json["einheit"] as? String)
  }
}

extension ApiService: URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard
      challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodClientCertificate,
      let identity
    else {
      // Server-Zertifikat weiterhin normal gegen den System-Trust-Store prüfen.
      completionHandler(.performDefaultHandling, nil)
      return
    }
    completionHandler(
      .useCredential,
      URLCredential(identity: identity, certificates: nil, persistence: .forSession))
  }
}
