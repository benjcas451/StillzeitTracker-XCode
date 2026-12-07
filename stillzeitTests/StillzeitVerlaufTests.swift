import Foundation
import XCTest

@testable import stillzeit

/// App-eigener Teil der Ansicht „Verlauf“: Die Beispielantworten, die die App
/// im lokalen Modus zeigt, liegen im App-Bundle und lassen sich für alle vier
/// Zeiträume zeichnen; der Zwischenspeicher trennt Zugänge und Zeiträume; der
/// Abruf hat die Adressform der übrigen Aufrufe.
final class StillzeitVerlaufTests: XCTestCase {

  func testBeispielantwortenLiegenImAppBundle() throws {
    XCTAssertEqual(VerlaufModell.zeitraeume, ["7t", "30t", "6m", "1j"])
    for zeitraum in VerlaufModell.zeitraeume {
      guard case .daten(let antwort, let stand, let beispiel) = VerlaufModell.beispiel(zeitraum: zeitraum)
      else {
        XCTFail("Beispiel für \(zeitraum) fehlt oder ist unlesbar")
        continue
      }
      XCTAssertTrue(beispiel, "als Beispiel gekennzeichnet")
      XCTAssertNil(stand)
      XCTAssertTrue(antwort.unterstuetzt)
      XCTAssertEqual(antwort.app, "stillzeit")
      XCTAssertEqual(antwort.zeitraum, zeitraum)
      XCTAssertEqual(antwort.zusammenfassung.count, 3)
      // Mahlzeiten (gestapelt), Stillzeit, Flasche, Anteile.
      let diagramme = antwort.sichtbareDiagramme
      XCTAssertEqual(diagramme.map(\.id), ["mahlzeiten", "stillminuten", "flasche", "anteile"])
      XCTAssertEqual(diagramme.map(\.art), ["balken", "kurve", "kurve", "kreis"])
      guard diagramme.count == 4 else { continue }
      XCTAssertTrue(diagramme[0].gestapelt)
      XCTAssertFalse(diagramme.contains { VerlaufMass.istLeer($0) })
      for diagramm in diagramme where diagramm.art != "kreis" {
        XCTAssertTrue(diagramm.reihen.allSatisfy { $0.werte.count == antwort.achse.count })
      }
      // Der Ring hat höchstens sechs Segmente, jedes mit einer Rolle data-1 … data-6.
      let segmente = diagramme[3].segmente
      XCTAssertFalse(segmente.isEmpty)
      XCTAssertLessThanOrEqual(segmente.count, 6)
      let rollen = Set((1...6).map { "data-\($0)" })
      XCTAssertTrue(segmente.allSatisfy { rollen.contains($0.farbe) })
    }
  }

  func testUnbekannterZeitraumOhneBeispiel() {
    guard case .fehler = VerlaufModell.beispiel(zeitraum: "alles") else {
      return XCTFail("für einen Zeitraum ohne Beispiel steht ein Satz, kein Diagramm")
    }
  }

  /// Je Zugang (Modus + Basis-Adresse) und Zeitraum ein eigener Platz im
  /// Zwischenspeicher: Nach einem Wechsel des Servers erscheint nie der Stand
  /// des anderen. Die Adressen sind erfunden.
  func testSchluesselTrenntZugangUndZeitraum() {
    let zugaenge = [
      "api|https://eins.example/stillzeit-tracker/api/",
      "apiKey|https://eins.example/stillzeit-tracker/api/",
      "cloudflare|https://eins.example/stillzeit-tracker/api/",
      "apiKey|https://zwei.example/stillzeit-tracker/api/",
    ]
    var schluessel: [String] = []
    for zugang in zugaenge {
      for zeitraum in VerlaufModell.zeitraeume {
        schluessel.append(VerlaufModell.schluessel(kennung: zugang, zeitraum: zeitraum))
      }
    }
    XCTAssertEqual(
      VerlaufModell.schluessel(kennung: zugaenge[0], zeitraum: "30t"),
      "stillzeit/api|https://eins.example/stillzeit-tracker/api//30t")
    XCTAssertEqual(Set(schluessel).count, 16)
    XCTAssertEqual(Set(schluessel.map(VerlaufSpeicher.dateiname)).count, 16, "auch als Dateiname getrennt")
  }

  /// Eine Antwort, die unter einem Zugang abgelegt wurde, ist unter einem
  /// anderen Zugang und in einem anderen Zeitraum nicht zu finden.
  func testSpeicherLiefertKeinenFremdenStand() throws {
    let ordner = FileManager.default.temporaryDirectory
      .appendingPathComponent("stillzeit-verlauf-\(UUID().uuidString)", isDirectory: true)
    let speicher = VerlaufSpeicher(ordner: ordner)
    defer { speicher.leeren() }

    let eigener = VerlaufModell.schluessel(kennung: "apiKey|https://eins.example/api/", zeitraum: "30t")
    speicher.speichern(schluessel: eigener, daten: Data("{\"version\":1}".utf8))

    XCTAssertNotNil(speicher.laden(schluessel: eigener))
    XCTAssertNil(
      speicher.laden(
        schluessel: VerlaufModell.schluessel(kennung: "apiKey|https://zwei.example/api/", zeitraum: "30t")))
    XCTAssertNil(
      speicher.laden(
        schluessel: VerlaufModell.schluessel(kennung: "api|https://eins.example/api/", zeitraum: "30t")))
    XCTAssertNil(
      speicher.laden(
        schluessel: VerlaufModell.schluessel(kennung: "apiKey|https://eins.example/api/", zeitraum: "7t")))
  }

  /// Der Abruf hängt wie `action=heute` als Query an der Basis-Adresse.
  func testAbrufQuery() {
    XCTAssertEqual(ApiService.verlaufQuery(zeitraum: "30t"), "action=verlauf&zeitraum=30t")
    for zeitraum in VerlaufModell.zeitraeume {
      XCTAssertEqual(ApiService.verlaufQuery(zeitraum: zeitraum), "action=verlauf&zeitraum=\(zeitraum)")
    }
    // Ein Wert mit Sonderzeichen kann die Query nicht erweitern.
    XCTAssertEqual(ApiService.verlaufQuery(zeitraum: "7t&x=1"), "action=verlauf&zeitraum=7t%26x%3D1")
  }
}
