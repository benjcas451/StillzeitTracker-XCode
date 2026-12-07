import Foundation
import Security

/// Welche Datenquelle die App verwendet. Rohwerte identisch zur Flutter-App.
enum DataSourceMode: String {
  /// Die mTLS-Server-API.
  case api
  /// Server-API mit API-Key (X-API-Key-Header) statt Client-Zertifikat.
  case apiKey
  /// Server-API hinter Cloudflare Access, ausgewiesen per Service Token
  /// (`CF-Access-Client-Id`/`CF-Access-Client-Secret`).
  case cloudflare
  /// Immer die lokale SQLite-Datenbank.
  case demo
}

/// Lädt und speichert App-Einstellungen (UserDefaults) – mit einer Ausnahme:
/// der API-Key liegt in der Keychain, siehe `ApiKeyStore` am Dateiende.
///
/// Beim ersten Start nach dem Umstieg von der Flutter-App werden deren Werte
/// übernommen: Flutters shared_preferences speichert auf iOS in denselben
/// UserDefaults, nur mit dem Präfix `flutter.` (gleiche Bundle-ID = gleicher
/// Container, deshalb funktioniert das nahtlos).
enum AppSettings {

  // Computed statt stored: UserDefaults ist thread-sicher, aber als
  // gespeicherte Globale würde der Compiler Sendable-Warnungen melden.
  private static var defaults: UserDefaults { .standard }

  private enum Key {
    static let mode = "data_source_mode"
    static let apiKey = "api_key"
    static let apiBaseUrl = "api_base_url"
    static let apiKeyBaseUrl = "api_key_base_url"
    static let cloudflareBaseUrl = "cloudflare_base_url"
    static let certBookmark = "cert_folder_bookmark_ios"
    static let certLabel = "cert_folder_label_ios"
    static let migriert = "migriert_von_flutter"
    static let keychainMigriert = "api_key_in_keychain"
  }

  static func migrationAusfuehren() {
    apiKeyInKeychainUebernehmen()
    guard !defaults.bool(forKey: Key.migriert) else { return }
    for key in [Key.mode, Key.apiBaseUrl, Key.apiKeyBaseUrl] {
      if defaults.object(forKey: key) == nil,
        let wert = defaults.string(forKey: "flutter." + key)
      {
        defaults.set(wert, forKey: key)
      }
    }
    defaults.set(true, forKey: Key.migriert)
  }

  /// Holt einen noch im Klartext hinterlegten API-Key einmalig in die Keychain
  /// und räumt ihn aus den UserDefaults – damit verschwindet er auch aus jedem
  /// künftigen iCloud-Backup. Eigener Marker, weil `migriert_von_flutter` bei
  /// Bestandsnutzern längst gesetzt ist und die Übernahme sonst nie liefe.
  private static func apiKeyInKeychainUebernehmen() {
    guard !defaults.bool(forKey: Key.keychainMigriert) else { return }
    let klartext =
      (defaults.string(forKey: Key.apiKey) ?? defaults.string(forKey: "flutter." + Key.apiKey))?
      .trimmingCharacters(in: .whitespaces) ?? ""
    if !klartext.isEmpty {
      ApiKeyStore.speichere(klartext, fuer: .apiKeyModus)
    }
    defaults.removeObject(forKey: Key.apiKey)
    defaults.removeObject(forKey: "flutter." + Key.apiKey)
    defaults.set(true, forKey: Key.keychainMigriert)
  }

  static var mode: DataSourceMode {
    get { defaults.string(forKey: Key.mode).flatMap(DataSourceMode.init) ?? .demo }
    set { defaults.set(newValue.rawValue, forKey: Key.mode) }
  }

  /// API-Key für den Modus `.apiKey`. Liegt in der Keychain statt in den
  /// UserDefaults – siehe `ApiKeyStore`.
  static var apiKey: String {
    get { ApiKeyStore.lade(.apiKeyModus) }
    set { ApiKeyStore.speichere(newValue.trimmingCharacters(in: .whitespaces), fuer: .apiKeyModus) }
  }

  /// Optionaler API-Key **zusätzlich** zum Client-Zertifikat im Modus `.api`.
  /// Manche Server prüfen beides: mTLS sichert den Transportweg, der Key
  /// identifiziert darüber hinaus den Zugang. Eigener Keychain-Eintrag, damit
  /// der Wechsel zwischen den beiden Server-Modi nicht den jeweils anderen
  /// Key überschreibt.
  static var mtlsApiKey: String {
    get { ApiKeyStore.lade(.mtlsZusatz) }
    set { ApiKeyStore.speichere(newValue.trimmingCharacters(in: .whitespaces), fuer: .mtlsZusatz) }
  }

  /// Optionaler API-Key **zusätzlich** zum Cloudflare Service Token im Modus
  /// `.cloudflare`. Cloudflare Access prüft am Rand, der Server dahinter kann
  /// darüber hinaus seinen eigenen Key verlangen. Eigener Keychain-Eintrag aus
  /// demselben Grund wie bei `mtlsApiKey`.
  static var cloudflareApiKey: String {
    get { ApiKeyStore.lade(.cloudflareZusatz) }
    set {
      ApiKeyStore.speichere(newValue.trimmingCharacters(in: .whitespaces), fuer: .cloudflareZusatz)
    }
  }

  /// Client-ID des Cloudflare Service Tokens (endet üblicherweise auf
  /// `.access`). Kein Geheimnis im engeren Sinn, liegt aber beim zugehörigen
  /// Secret, damit beide gemeinsam gesetzt und gelöscht werden.
  static var cfAccessClientId: String {
    get { ApiKeyStore.lade(.cfClientId) }
    set { ApiKeyStore.speichere(newValue.trimmingCharacters(in: .whitespaces), fuer: .cfClientId) }
  }

  /// Client-Secret des Cloudflare Service Tokens.
  static var cfAccessClientSecret: String {
    get { ApiKeyStore.lade(.cfClientSecret) }
    set {
      ApiKeyStore.speichere(newValue.trimmingCharacters(in: .whitespaces), fuer: .cfClientSecret)
    }
  }

  /// Sind beide Teile des Service Tokens hinterlegt? Nur dann gehen die
  /// Cloudflare-Header raus – ein halbes Token ist so gut wie keines.
  static var cfServiceTokenVollstaendig: Bool {
    !cfAccessClientId.isEmpty && !cfAccessClientSecret.isEmpty
  }

  /// Basis-URL der mTLS-API; leer, solange keine hinterlegt ist.
  static var apiBaseUrl: String {
    get { ladeUrl(Key.apiBaseUrl) }
    set { defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Key.apiBaseUrl) }
  }

  /// Basis-URL der API-Key-API; leer, solange keine hinterlegt ist.
  static var apiKeyBaseUrl: String {
    get { ladeUrl(Key.apiKeyBaseUrl) }
    set { defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Key.apiKeyBaseUrl) }
  }

  /// Basis-URL der API hinter Cloudflare Access; leer, solange keine
  /// hinterlegt ist.
  static var cloudflareBaseUrl: String {
    get { ladeUrl(Key.cloudflareBaseUrl) }
    set {
      defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Key.cloudflareBaseUrl)
    }
  }

  /// Schalter „Brei & Wasser“ am Gerät (Default aus). Er gilt nur dort, wo
  /// kein Server die Einstellung der Familie führt: im lokalen Modus und bei
  /// einem Server, der sie nicht kennt.
  static var breiWasserAktiviert: Bool {
    get { defaults.bool(forKey: "brei_wasser_aktiviert") }
    set { defaults.set(newValue, forKey: "brei_wasser_aktiviert") }
  }

  /// Ob Brei & Wasser gezeigt werden. Im Server-Betrieb gilt die Einstellung
  /// der Familie vom Server – derselbe Haken wie auf der Webseite, auf allen
  /// Geräten gleich. Kennt der Server sie nicht (oder im lokalen Modus),
  /// entscheidet der Schalter am Gerät.
  static func breiWasserAktivFuerAktuellenZugang() -> Bool {
    breiWasserSichtbar(server: serverBreiWasser(), lokal: breiWasserAktiviert)
  }

  /// Zuletzt vom Server gemeldeter Stand der Familien-Einstellung für den
  /// aktuellen Zugang (Modus + Basis-URL). nil, solange der Server sie nie
  /// gemeldet hat, und immer im lokalen Modus.
  static func serverBreiWasser() -> Bool? {
    guard mode != .demo else { return nil }
    return defaults.object(forKey: breiWasserCacheKey()) as? Bool
  }

  /// Stand des Servers merken (nach `?action=heute` bzw.
  /// `?action=einstellungen`); nil vergisst ihn wieder, wenn der Server die
  /// Einstellung nicht (mehr) meldet. Im lokalen Modus ohne Wirkung.
  static func merkeServerBreiWasser(_ aktiv: Bool?) {
    guard mode != .demo else { return }
    if let aktiv {
      defaults.set(aktiv, forKey: breiWasserCacheKey())
    } else {
      defaults.removeObject(forKey: breiWasserCacheKey())
    }
  }

  private static func breiWasserCacheKey() -> String {
    let baseUrl =
      switch mode {
      case .api: apiBaseUrl
      case .apiKey: apiKeyBaseUrl
      case .cloudflare: cloudflareBaseUrl
      case .demo: ""
      }
    // Bis 2.4.0 lag unter "brei_wasser_aktiv:…" ein Wert, der „aus“ und
    // „nicht gemeldet“ nicht unterschied; deshalb ein neuer Name.
    return "brei_wasser_server:\(mode.rawValue):\(baseUrl)"
  }

  /// Security-scoped Bookmark eines frei gewählten Zertifikats-Ordners
  /// (Base64); leer bedeutet: der App-Ordner in der Dateien-App.
  static var certFolderBookmark: String {
    get { defaults.string(forKey: Key.certBookmark) ?? "" }
    set { defaults.set(newValue, forKey: Key.certBookmark) }
  }

  /// Anzeigename des gewählten Zertifikats-Ordners.
  static var certFolderLabel: String {
    get { defaults.string(forKey: Key.certLabel) ?? "" }
    set { defaults.set(newValue, forKey: Key.certLabel) }
  }

  private static func ladeUrl(_ key: String) -> String {
    let url = (defaults.string(forKey: key) ?? "").trimmingCharacters(in: .whitespaces)
    if url.isEmpty { return "" }
    return url.hasSuffix("/") ? url : url + "/"
  }
}

/// Der API-Key gehört nicht in die UserDefaults – die landen vollständig in
/// jedem iCloud-Backup. In der Keychain steuert `kSecAttrAccessible`, wie weit
/// er mitwandert: `AfterFirstUnlock` ohne `kSecAttrSynchronizable` heißt beim
/// Direkttransfer auf ein neues Gerät (Quick Start) und im verschlüsselten
/// Finder-Backup dabei, aus einem iCloud-Backup dagegen nicht
/// wiederherstellbar. Das ist die iOS-Entsprechung der Android-Trennung
/// „`<device-transfer>` ja, `<cloud-backup>` nein“; die Uhr legt ihre
/// übernommene Verbindung in `ServerConnectionStore` mit demselben Attribut ab.
private enum ApiKeyStore {

  private static let service = "org.dwarftsch.stillzeit"

  /// Welcher Key gemeint ist – jeder liegt unter eigenem Keychain-Account.
  enum Ablage: String {
    /// Der Key des Modus `.apiKey` (Account-Name unverändert seit 2.2.0).
    case apiKeyModus = "api-key"
    /// Der optionale Zusatz-Key des mTLS-Modus.
    case mtlsZusatz = "mtls-api-key"
    /// Der optionale Zusatz-Key des Cloudflare-Modus.
    case cloudflareZusatz = "cloudflare-api-key"
    /// Client-ID des Cloudflare Service Tokens.
    case cfClientId = "cf-access-client-id"
    /// Client-Secret des Cloudflare Service Tokens.
    case cfClientSecret = "cf-access-client-secret"
  }

  static func lade(_ ablage: Ablage) -> String {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: ablage.rawValue,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var result: CFTypeRef?
    guard
      SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let daten = result as? Data
    else { return "" }
    return String(data: daten, encoding: .utf8) ?? ""
  }

  /// Ein leerer Key bedeutet „kein Key hinterlegt“ – dann bleibt auch nichts
  /// in der Keychain liegen.
  static func speichere(_ key: String, fuer ablage: Ablage) {
    loesche(ablage)
    guard !key.isEmpty else { return }
    let item: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: ablage.rawValue,
      kSecValueData as String: Data(key.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
    ]
    SecItemAdd(item as CFDictionary, nil)
  }

  static func loesche(_ ablage: Ablage) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: ablage.rawValue,
    ]
    SecItemDelete(query as CFDictionary)
  }
}
