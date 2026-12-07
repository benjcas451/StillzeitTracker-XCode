import Foundation
import XCTest

@testable import stillzeit

/// Nachgestellter Server für die Tests: beantwortet Anfragen der Reihe nach
/// mit vorbereiteten Antworten und merkt sich, was ankam. Alle Adressen und
/// Werte sind erfunden.
final class NachgestellterServer: URLProtocol {

  struct Anfrage {
    let methode: String
    let adresse: String
    let schluessel: String?
    let inhaltstyp: String?
    let koerper: Data
  }

  nonisolated(unsafe) static var antworten: [(status: Int, json: String)] = []
  nonisolated(unsafe) static var anfragen: [Anfrage] = []

  static func zuruecksetzen() {
    antworten = []
    anfragen = []
  }

  static func konfiguration() -> URLSessionConfiguration {
    let konfiguration = URLSessionConfiguration.ephemeral
    konfiguration.protocolClasses = [NachgestellterServer.self]
    return konfiguration
  }

  override class func canInit(with request: URLRequest) -> Bool { true }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.anfragen.append(
      Anfrage(
        methode: request.httpMethod ?? "",
        adresse: request.url?.absoluteString ?? "",
        schluessel: request.value(forHTTPHeaderField: "X-API-Key"),
        inhaltstyp: request.value(forHTTPHeaderField: "Content-Type"),
        koerper: Self.koerper(request)))
    let naechste = Self.antworten.isEmpty ? nil : Self.antworten.removeFirst()
    let status = naechste?.status ?? 500
    let json = naechste?.json ?? "{}"
    let antwort = HTTPURLResponse(
      url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: antwort, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(json.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}

  /// Im URLProtocol liegt der Körper als Datenstrom vor, nicht als `httpBody`.
  private static func koerper(_ request: URLRequest) -> Data {
    if let daten = request.httpBody { return daten }
    guard let strom = request.httpBodyStream else { return Data() }
    strom.open()
    defer { strom.close() }
    var daten = Data()
    var puffer = [UInt8](repeating: 0, count: 4096)
    while strom.hasBytesAvailable {
      let gelesen = strom.read(&puffer, maxLength: puffer.count)
      if gelesen <= 0 { break }
      daten.append(puffer, count: gelesen)
    }
    return daten
  }
}

/// Die Einstellung „Brei & Wasser“ der Familie: lesen, schreiben, Fehler als
/// Meldung, der Rückfall bei einem Server ohne die Einstellung – und die
/// Regel, wann Brei und Wasser zu sehen sind.
final class BreiWasserTests: XCTestCase {

  private let basis = "https://beispiel.example/stillzeit-tracker/api/"

  override func setUp() {
    super.setUp()
    NachgestellterServer.zuruecksetzen()
  }

  private func dienst() -> ApiService {
    ApiService(
      baseURL: basis, apiKey: "test-schluessel",
      konfiguration: NachgestellterServer.konfiguration())
  }

  // MARK: - Regel

  func testSichtbarkeitFolgtDemServerSonstDemSchalterAmGeraet() {
    XCTAssertTrue(breiWasserSichtbar(server: true, lokal: false))
    XCTAssertFalse(breiWasserSichtbar(server: false, lokal: true))
    XCTAssertTrue(breiWasserSichtbar(server: nil, lokal: true))
    XCTAssertFalse(breiWasserSichtbar(server: nil, lokal: false))
  }

  func testLiestDenStandTolerant() {
    XCTAssertEqual(BreiWasserEinstellung.lesen(aus: ["brei_wasser_aktiv": true]), true)
    XCTAssertEqual(BreiWasserEinstellung.lesen(aus: ["brei_wasser_aktiv": false]), false)
    XCTAssertEqual(BreiWasserEinstellung.lesen(aus: ["brei_wasser_aktiv": 1]), true)
    XCTAssertEqual(BreiWasserEinstellung.lesen(aus: ["brei_wasser_aktiv": 0]), false)
    // Fehlt das Feld, kennt der Server die Einstellung nicht – das ist nicht „aus“.
    XCTAssertNil(BreiWasserEinstellung.lesen(aus: ["entries": [Any]()]))
    XCTAssertNil(BreiWasserEinstellung.lesen(aus: ["brei_wasser_aktiv": NSNull()]))
  }

  // MARK: - Abruf

  func testLiestDenStandDerFamilie() async throws {
    NachgestellterServer.antworten = [
      (200, #"{"brei_wasser_aktiv": true, "spaeter": {"neu": 1}}"#),
      (200, #"{"brei_wasser_aktiv": false}"#),
    ]
    let an = try await dienst().getBreiWasserAktiv()
    XCTAssertEqual(an, true)
    let aus = try await dienst().getBreiWasserAktiv()
    XCTAssertEqual(aus, false)

    let anfrage = try XCTUnwrap(NachgestellterServer.anfragen.first)
    XCTAssertEqual(anfrage.methode, "GET")
    XCTAssertEqual(anfrage.adresse, basis + "?action=einstellungen")
    XCTAssertEqual(anfrage.schluessel, "test-schluessel")
  }

  func testServerOhneDieEinstellungLiefertNil() async throws {
    // Ein älterer Server kennt die Aktion nicht und antwortet mit der Liste.
    NachgestellterServer.antworten = [(200, #"{"entries": []}"#)]
    let stand = try await dienst().getBreiWasserAktiv()
    XCTAssertNil(stand)
  }

  func testSchreibtEinenEchtenWahrheitswertUndLiefertDenNeuenStand() async throws {
    NachgestellterServer.antworten = [(200, #"{"brei_wasser_aktiv": false}"#)]
    let stand = try await dienst().setBreiWasserAktiv(false)
    XCTAssertFalse(stand)

    let anfrage = try XCTUnwrap(NachgestellterServer.anfragen.first)
    XCTAssertEqual(anfrage.methode, "POST")
    XCTAssertEqual(anfrage.adresse, basis + "?action=einstellungen")
    XCTAssertEqual(anfrage.schluessel, "test-schluessel")
    XCTAssertEqual(anfrage.inhaltstyp, "application/json")
    // Der Server weist "false", 0 oder "nein" ab: es muss ein JSON-Wahrheitswert sein.
    let text = String(decoding: anfrage.koerper, as: UTF8.self).filter { !$0.isWhitespace }
    XCTAssertEqual(text, #"{"brei_wasser_aktiv":false}"#)
  }

  func testSchreibtAuchEin() async throws {
    NachgestellterServer.antworten = [(200, #"{"brei_wasser_aktiv": true}"#)]
    let stand = try await dienst().setBreiWasserAktiv(true)
    XCTAssertTrue(stand)
    let anfrage = try XCTUnwrap(NachgestellterServer.anfragen.first)
    let text = String(decoding: anfrage.koerper, as: UTF8.self).filter { !$0.isWhitespace }
    XCTAssertEqual(text, #"{"brei_wasser_aktiv":true}"#)
  }

  func testAblehnungBeimSchreibenWirdMitDemTextDesServersGemeldet() async {
    NachgestellterServer.antworten = [
      (500, #"{"error": "Die Einstellungen konnten nicht gespeichert werden"}"#)
    ]
    do {
      _ = try await dienst().setBreiWasserAktiv(true)
      XCTFail("Fehler erwartet")
    } catch {
      XCTAssertEqual(
        error.localizedDescription,
        "Fehler 500: Die Einstellungen konnten nicht gespeichert werden")
    }
  }

  func testSchreibenGegenEinenServerOhneDieEinstellungMeldetDas() async {
    NachgestellterServer.antworten = [(200, #"{"id": 7}"#)]
    do {
      _ = try await dienst().setBreiWasserAktiv(true)
      XCTFail("Fehler erwartet")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("Einstellung"))
    }
  }

  func testTageszahlenNennenDenStandDesServers() async throws {
    let zahlen =
      #""gesamt":3,"links":1,"rechts":1,"beidseitig":0,"flasche":1,"total_ml":120,"total_minuten":25"#
    NachgestellterServer.antworten = [
      (200, "{\(zahlen),\"brei\":1,\"wasser\":2,\"total_g_brei\":90,\"total_ml_wasser\":60,\"brei_wasser_aktiv\":true}"),
      (200, "{\(zahlen),\"brei\":0,\"wasser\":0,\"total_g_brei\":0,\"total_ml_wasser\":0,\"brei_wasser_aktiv\":false}"),
      (200, "{\(zahlen)}"),
    ]

    let an = try await dienst().getToday()
    XCTAssertEqual(NachgestellterServer.anfragen.first?.adresse, basis + "?action=heute")
    XCTAssertEqual(an.breiWasserVomServer, true)
    XCTAssertTrue(an.breiWasserAktiv)
    XCTAssertEqual(an.totalGBrei, 90)

    let aus = try await dienst().getToday()
    XCTAssertEqual(aus.breiWasserVomServer, false)
    XCTAssertFalse(aus.breiWasserAktiv)

    // Älterer Server: meldet die Einstellung gar nicht.
    let unbekannt = try await dienst().getToday()
    XCTAssertNil(unbekannt.breiWasserVomServer)
    XCTAssertFalse(unbekannt.breiWasserAktiv)
    XCTAssertEqual(unbekannt.gesamt, 3)
  }

  // MARK: - Zwischengespeicherte Tageszahlen

  func testAlterZwischenstandOhneDasNeueFeldBleibtLesbar() throws {
    // So lagen die Tageszahlen bis 2.4.0 im Offline-Speicher.
    let alt = #"{"gesamt":2,"links":1,"rechts":0,"beidseitig":0,"flasche":1,"totalMl":120,"totalMinuten":12,"brei":0,"wasser":0,"totalGBrei":0,"totalMlWasser":0,"breiWasserAktiv":true}"#
    let stats = try JSONDecoder().decode(TodayStats.self, from: Data(alt.utf8))
    XCTAssertEqual(stats.gesamt, 2)
    XCTAssertNil(stats.breiWasserVomServer)

    var neu = stats
    neu.breiWasserVomServer = false
    let wieder = try JSONDecoder().decode(TodayStats.self, from: JSONEncoder().encode(neu))
    XCTAssertEqual(wieder.breiWasserVomServer, false)
  }

  // MARK: - Gemerkter Stand je Zugang

  func testGemerkterStandGiltJeZugangUndNieImLokalenModus() {
    let modusVorher = AppSettings.mode
    let adresseVorher = AppSettings.apiKeyBaseUrl
    let schalterVorher = AppSettings.breiWasserAktiviert
    defer {
      // Aufräumen: die gemerkten Stände der beiden erfundenen Server entfernen.
      AppSettings.mode = .apiKey
      for adresse in [basis, "https://zwei.example/stillzeit-tracker/api/"] {
        AppSettings.apiKeyBaseUrl = adresse
        AppSettings.merkeServerBreiWasser(nil)
      }
      AppSettings.apiKeyBaseUrl = adresseVorher
      AppSettings.breiWasserAktiviert = schalterVorher
      AppSettings.mode = modusVorher
    }

    AppSettings.mode = .apiKey
    AppSettings.apiKeyBaseUrl = basis
    AppSettings.merkeServerBreiWasser(nil)
    AppSettings.breiWasserAktiviert = true
    // Nie gemeldet: der Schalter am Gerät entscheidet.
    XCTAssertNil(AppSettings.serverBreiWasser())
    XCTAssertTrue(AppSettings.breiWasserAktivFuerAktuellenZugang())

    // Der Server sagt „aus“: Das gilt, auch wenn der Schalter am Gerät an ist.
    AppSettings.merkeServerBreiWasser(false)
    XCTAssertEqual(AppSettings.serverBreiWasser(), false)
    XCTAssertFalse(AppSettings.breiWasserAktivFuerAktuellenZugang())

    // Der Server sagt „an“: Das gilt, auch wenn der Schalter am Gerät aus ist.
    AppSettings.breiWasserAktiviert = false
    AppSettings.merkeServerBreiWasser(true)
    XCTAssertTrue(AppSettings.breiWasserAktivFuerAktuellenZugang())

    // Ein anderer Server hat seinen eigenen Stand.
    AppSettings.apiKeyBaseUrl = "https://zwei.example/stillzeit-tracker/api/"
    XCTAssertNil(AppSettings.serverBreiWasser())
    XCTAssertFalse(AppSettings.breiWasserAktivFuerAktuellenZugang())

    // Lokaler Modus: kein Server, nur der Schalter am Gerät.
    AppSettings.mode = .demo
    AppSettings.merkeServerBreiWasser(true)
    XCTAssertNil(AppSettings.serverBreiWasser())
    XCTAssertFalse(AppSettings.breiWasserAktivFuerAktuellenZugang())
    AppSettings.breiWasserAktiviert = true
    XCTAssertTrue(AppSettings.breiWasserAktivFuerAktuellenZugang())
  }
}
