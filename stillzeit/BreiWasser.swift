import Foundation

/// Ob Brei & Wasser gezeigt werden: Kennt der Server die Einstellung der
/// Familie, gilt sie – auf allen Geräten und der Webseite gleich. Sonst
/// (lokale Datenbank, älterer Server) entscheidet der Schalter am Gerät.
func breiWasserSichtbar(server: Bool?, lokal: Bool) -> Bool {
  server ?? lokal
}

/// Die Einstellung „Brei & Wasser“ der Familie, wie die App sie vom Server
/// übernimmt.
enum BreiWasserEinstellung {

  /// Feldname in `?action=heute` und `?action=einstellungen`.
  static let feld = "brei_wasser_aktiv"

  /// Stand aus einer Antwort des Servers; nil, wenn er das Feld nicht
  /// liefert (älterer Server). Tolerant gelesen: je nach PHP-Serialisierung
  /// true/false oder 0/1.
  static func lesen(aus json: [String: Any]) -> Bool? {
    if let wert = json[feld] as? Bool { return wert }
    if let zahl = json[feld] as? Int { return zahl != 0 }
    return nil
  }

  /// Merkt den Stand des Servers für den aktuellen Zugang. Hat er sich
  /// geändert, verfällt der zwischengespeicherte Verlauf: er zeigte sonst
  /// ohne Verbindung noch Brei und Wasser (oder ließe sie vermissen).
  static func uebernimm(_ neu: Bool?) {
    if neu != AppSettings.serverBreiWasser() { VerlaufSpeicher().leeren() }
    AppSettings.merkeServerBreiWasser(neu)
  }
}
