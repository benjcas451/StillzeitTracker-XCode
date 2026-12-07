import Foundation

/// Erfundene Testdaten für die Bildschirmfotos im UI-Test (Workflow
/// „Bildschirmfotos“, `stillzeitUITests/ScreenshotTests.swift`).
///
/// Greift nur, wenn die App mit dem Launch-Argument `-MhBildschirmfotos 1`
/// UND im lokalen Modus startet (der Test setzt dazu `-data_source_mode demo`
/// als UserDefaults-Argument). Im normalen Betrieb passiert hier nichts.
enum Bildschirmfotos {

  static var aktiv: Bool { UserDefaults.standard.bool(forKey: "MhBildschirmfotos") }

  /// Beim App-Start aufrufen, bevor die Oberfläche das erste Mal lädt.
  static func vorbereiten() {
    guard aktiv, AppSettings.mode == .demo else { return }
    try? DemoService.shared.ersetzeSofort(testdaten())
  }

  #if DEBUG
    /// Ansicht „Verlauf“: Zustände, die sich im lokalen Modus sonst nicht
    /// herstellen lassen. Der UI-Test reicht sie über die Umgebung herein:
    /// `MH_VERLAUF_ANTWORT` (erfundene JSON-Antwort nach Vertrag, z. B. der
    /// Leerzustand), `MH_VERLAUF_OHNE_VERBINDUNG` (Antwort als gespeicherter
    /// Stand) und `MH_VERLAUF_FEHLER` (keine Verbindung, nichts gespeichert).
    /// Ohne diese Variablen: nil – die App zeigt ihre Beispieldaten.
    /// Nur im Debug-Build; im Release gibt es diesen Weg nicht.
    static func verlaufZustand(zeitraum: String) -> VerlaufZustand? {
      guard aktiv else { return nil }
      let umgebung = ProcessInfo.processInfo.environment
      if umgebung["MH_VERLAUF_FEHLER"] != nil {
        return .fehler(VerlaufLader.ohneVerbindung)
      }
      let ohneVerbindung = umgebung["MH_VERLAUF_OHNE_VERBINDUNG"] != nil
      var antwort: VerlaufAntwort?
      if let text = umgebung["MH_VERLAUF_ANTWORT"] {
        antwort = try? VerlaufLeser.lesen(Data(text.utf8))
      } else if ohneVerbindung,
        case .daten(let beispiel, _, _) = VerlaufModell.beispiel(zeitraum: zeitraum)
      {
        antwort = beispiel
      }
      guard let antwort else { return nil }
      // Fester Zeitpunkt, damit die Bilder bei jedem Lauf gleich aussehen.
      let stand = Calendar.current.date(
        from: DateComponents(year: 2026, month: 12, day: 6, hour: 21, minute: 44))
      return .daten(antwort, stand: ohneVerbindung ? stand : nil, beispiel: false)
    }
  #endif

  /// Ein ruhiger Vormittag und der Abend davor – relativ zum heutigen Tag,
  /// damit „Heute“ und „Gestern“ immer gefüllt sind.
  private static func testdaten() -> [EntryRow] {
    typealias Zeile = (tage: Int, stunde: Int, minute: Int, seite: Seite, menge: Int?, art: FlaschenArt?, dauer: Int?)
    let zeilen: [Zeile] = [
      (1, 17, 10, .links, nil, nil, 9),
      (1, 19, 45, .flasche, 90, .mutter, nil),
      (1, 22, 30, .rechts, nil, nil, 13),
      (0, 0, 40, .links, nil, nil, 14),
      (0, 3, 15, .rechts, nil, nil, 11),
      (0, 5, 30, .flasche, 120, .pre, nil),
      (0, 6, 50, .beidseitig, nil, nil, 18),
      (0, 8, 10, .brei, 80, nil, nil),
      (0, 8, 15, .wasser, 40, nil, nil),
      (0, 9, 20, .links, nil, nil, nil),
    ]
    let kalender = Calendar.current
    let heute = kalender.startOfDay(for: Date())
    return zeilen.enumerated().map { index, zeile in
      let tag = kalender.date(byAdding: .day, value: -zeile.tage, to: heute) ?? heute
      let zeit =
        kalender.date(bySettingHour: zeile.stunde, minute: zeile.minute, second: 0, of: tag) ?? tag
      return EntryRow(
        id: Int64(index + 1),
        createTime: IsoZeit.dbString(from: zeit),
        seite: zeile.seite.apiValue,
        menge: zeile.menge,
        flaschenArt: zeile.art?.apiValue,
        dauerMinuten: zeile.dauer)
    }
  }
}
