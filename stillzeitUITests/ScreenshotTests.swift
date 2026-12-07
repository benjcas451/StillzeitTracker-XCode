import XCTest

/// Bildschirmfotos für Pull Requests (Minze & Honig 2.0).
///
/// Läuft im Workflow „Bildschirmfotos“; hell/dunkel und Schriftgröße stellt
/// der Workflow am Simulator ein und reicht den Namen der Variante als
/// MH_VARIANTE durch (TEST_RUNNER_MH_VARIANTE). Die App startet im lokalen
/// Modus mit erfundenen Testdaten (`Bildschirmfotos.swift` in der App).
/// `testAnsichten` prüft nichts – fehlt eine Ansicht, fehlt nur ihr Foto;
/// `testVerlauf` meldet, wenn der Schalter „Verlauf“ fehlt.
final class ScreenshotTests: XCTestCase {

  override func setUp() {
    continueAfterFailure = true
  }

  func testAnsichten() throws {
    var app = starten()

    // Startseite und weiter unten die Einträge.
    foto(app, "01-start")
    app.swipeUp()
    foto(app, "02-weiter")
    app.swipeUp()
    foto(app, "03-ende")

    // Bearbeiten-Dialog des ersten Eintrags (gibt es im alten Design nicht
    // unter diesem Namen – dann entfällt das Foto).
    let bearbeiten = app.buttons["Bearbeiten"].firstMatch
    if bearbeiten.waitForExistence(timeout: 2), bearbeiten.isHittable {
      bearbeiten.tap()
      foto(app, "04-bearbeiten")
    }

    // Einstellungen: frisch starten, damit der Kopf oben steht.
    app.terminate()
    app = starten()
    let einstellungen = app.buttons["Einstellungen"].firstMatch
    if einstellungen.waitForExistence(timeout: 3) {
      einstellungen.tap()
    } else if let letzter = app.navigationBars.buttons.allElementsBoundByIndex.last {
      // Altes Design: unbeschriftetes Zahnrad als letzter Knopf der Leiste.
      letzter.tap()
    }
    foto(app, "05-einstellungen")
    app.swipeUp()
    foto(app, "06-einstellungen-weiter")

    // Neuer Eintrag mit „Flasche“.
    app.terminate()
    app = starten()
    let flasche = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Flasche'")).firstMatch
    if flasche.waitForExistence(timeout: 5) {
      flasche.tap()
      foto(app, "07-flasche")
    }
  }

  /// Ansicht „Verlauf“: alle vier Zeiträume mit den mitgelieferten
  /// Beispieldaten, dazu Hinweis beim Antippen, Tabelle und die Zustände
  /// leer, anderes Format, ohne Verbindung und Fehler.
  func testVerlauf() throws {
    let grosseSchrift =
      (ProcessInfo.processInfo.environment["MH_VARIANTE"] ?? "").contains("accessibility")

    for (taste, name) in [("30 Tage", "30t"), ("7 Tage", "7t"), ("6 Monate", "6m"), ("1 Jahr", "1j")] {
      let app = starten()
      guard oeffneVerlauf(app) else { continue }
      if name != "30t" { app.buttons[taste].tap() }
      foto(app, "10-verlauf-\(name)-1")
      // Vier Diagramme; große Schrift macht die Seite länger: beim
      // Standard-Zeitraum ganz durchblättern.
      let seiten = grosseSchrift && name == "30t" ? 8 : (grosseSchrift ? 4 : 3)
      for seite in 2...(seiten + 1) {
        app.swipeUp()
        foto(app, "10-verlauf-\(name)-\(seite)", warte: 1)
      }
      app.terminate()
    }

    // Antippen zeigt den Hinweis neben der Stelle: links getippt steht er
    // rechts davon, rechts getippt links davon.
    let app = starten()
    if oeffneVerlauf(app) {
      let balken = app.descendants(matching: .any)["diagramm-mahlzeiten"]
      if balken.waitForExistence(timeout: 5) {
        holeInsBild(balken, in: app)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
        foto(app, "20-verlauf-hinweis-links", warte: 1)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6)).tap()
        foto(app, "21-verlauf-hinweis-rechts", warte: 1)
      }
      let kurve = app.descendants(matching: .any)["diagramm-stillminuten"]
      if kurve.waitForExistence(timeout: 5) {
        holeInsBild(kurve, in: app)
        kurve.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        foto(app, "22-verlauf-hinweis-kurve", warte: 1)
      }
      let tabelle = app.buttons["tabelle-anteile"]
      if tabelle.waitForExistence(timeout: 5) {
        holeInsBild(tabelle, in: app)
        tabelle.tap()
        app.swipeUp()
        foto(app, "23-verlauf-tabelle-ring", warte: 1)
      }
    }
    app.terminate()

    let tabellenApp = starten()
    if oeffneVerlauf(tabellenApp) {
      let tabelle = tabellenApp.buttons["tabelle-mahlzeiten"]
      if tabelle.waitForExistence(timeout: 5) {
        holeInsBild(tabelle, in: tabellenApp)
        tabelle.tap()
        foto(tabellenApp, "24-verlauf-tabelle-balken", warte: 1)
      }
    }
    tabellenApp.terminate()

    // Zustände, die es im lokalen Modus sonst nicht gibt (nur Debug-Build,
    // siehe stillzeit/Bildschirmfotos.swift). Die Antworten sind erfunden.
    let leer = try beispiel("stillzeit-leer")
    let version2 = try beispiel("test-version-2")
    let zustaende: [(String, [String: String], Bool)] = [
      ("30-verlauf-leer", ["MH_VERLAUF_ANTWORT": leer], true),
      ("31-verlauf-anderes-format", ["MH_VERLAUF_ANTWORT": version2], false),
      ("32-verlauf-ohne-verbindung", ["MH_VERLAUF_OHNE_VERBINDUNG": "1"], false),
      ("33-verlauf-fehler", ["MH_VERLAUF_FEHLER": "1"], false),
    ]
    for (name, umgebung, zweiteSeite) in zustaende {
      let zustandsApp = starten(umgebung: umgebung)
      if oeffneVerlauf(zustandsApp) {
        foto(zustandsApp, name)
        if zweiteSeite {
          zustandsApp.swipeUp()
          foto(zustandsApp, "\(name)-2", warte: 1)
        }
      }
      zustandsApp.terminate()
    }

    // Der Wechsel nach „Verlauf“ schließt die Tastatur der Eingabefelder,
    // und „Eintragen“ steht danach unverändert da.
    let formular = starten()
    let flasche = formular.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Flasche'")).firstMatch
    if flasche.waitForExistence(timeout: 5) {
      flasche.tap()
      let feld = formular.textFields.firstMatch
      if feld.waitForExistence(timeout: 5) {
        feld.tap()
        // Ist am Simulator eine Hardware-Tastatur verbunden, erscheint keine
        // Bildschirmtastatur – dann gibt es hier nichts zu prüfen.
        let tastaturOffen = formular.keyboards.firstMatch.waitForExistence(timeout: 5)
        if !tastaturOffen { print("MH-HINWEIS: keine Bildschirmtastatur, Prüfung entfällt") }
        if oeffneVerlauf(formular) {
          sleep(1)
          if tastaturOffen {
            XCTAssertFalse(formular.keyboards.firstMatch.exists, "Tastatur nach dem Wechsel geschlossen")
            print("MH-HINWEIS: Tastatur nach dem Wechsel geschlossen: \(!formular.keyboards.firstMatch.exists)")
          }
          foto(formular, "34-verlauf-nach-eingabe", warte: 1)
          formular.buttons["Eintragen"].tap()
          foto(formular, "35-zurueck-zu-eintragen", warte: 1)
        }
      }
    }
    formular.terminate()
  }

  /// Wechselt über den Schalter unter dem Titel in die Ansicht „Verlauf“.
  private func oeffneVerlauf(_ app: XCUIApplication) -> Bool {
    let schalter = app.buttons["Verlauf"]
    guard schalter.waitForExistence(timeout: 10) else {
      XCTFail("Schalter „Verlauf“ nicht gefunden")
      return false
    }
    schalter.tap()
    XCTAssertTrue(app.buttons["30 Tage"].waitForExistence(timeout: 5), "Zeitraum-Schalter fehlt")
    return true
  }

  /// Schiebt die Seite in kleinen Zügen (ohne Schwung), bis das Element ganz
  /// zu sehen ist.
  private func holeInsBild(_ element: XCUIElement, in app: XCUIApplication) {
    let fenster = app.windows.firstMatch.frame
    for _ in 0..<10 {
      let rahmen = element.frame
      let zuTief = rahmen.maxY > fenster.maxY - 60
      let zuHoch = rahmen.minY < fenster.minY + 110
      if !zuTief && !zuHoch { return }
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      let ziel = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: zuTief ? 0.4 : 0.8))
      start.press(forDuration: 0.05, thenDragTo: ziel)
    }
  }

  /// Erfundene Antwort aus dem Test-Bundle (Ordner `Beispiele`).
  private func beispiel(_ name: String) throws -> String {
    let url = try XCTUnwrap(
      Bundle(for: ScreenshotTests.self).url(forResource: name, withExtension: "json"),
      "Beispiel \(name).json fehlt im Test-Bundle")
    return try String(contentsOf: url, encoding: .utf8)
  }

  private func starten(umgebung: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    // UserDefaults-Argumente: lokaler Modus, Brei & Wasser sichtbar,
    // Testdaten einspielen (nur mit diesem Argument).
    app.launchArguments += [
      "-MhBildschirmfotos", "1",
      "-data_source_mode", "demo",
      "-brei_wasser_aktiviert", "YES",
      // Deutsch wie auf den Geräten der Familie (Datum, 24-Stunden-Uhr).
      "-AppleLanguages", "(de)",
      "-AppleLocale", "de_DE",
    ]
    for (name, wert) in umgebung { app.launchEnvironment[name] = wert }
    app.launch()
    _ = app.staticTexts.matching(NSPredicate(format: "label == 'Links'")).firstMatch
      .waitForExistence(timeout: 20)
    return app
  }

  private func foto(_ app: XCUIApplication, _ name: String, warte: UInt32 = 2) {
    sleep(warte)
    let variante = ProcessInfo.processInfo.environment["MH_VARIANTE"] ?? "standard"
    let anhang = XCTAttachment(screenshot: app.screenshot())
    anhang.name = "\(variante)-\(name)"
    anhang.lifetime = .keepAlways
    add(anhang)
  }
}
