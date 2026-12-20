# Stillzeit (iOS + watchOS)

Native iOS-App zum Erfassen von Still- und Flaschenmahlzeiten, mit
eingebetteter watchOS-App. Swift, SwiftUI, keine externen Abhängigkeiten
(kein SPM, keine Pods). Portiert von einer Flutter-App — Bestandsdaten und
-einstellungen werden beim App-Store-Update nahtlos übernommen
(Details unten).

Schwester-Repo: **StillzeitTracker-Android** (Android + Wear OS, gleicher
Funktionsumfang, gleiches Design, gleiches Watch-Protokoll).

---

## Targets

| Target | Was | Bundle-ID |
|---|---|---|
| `stillzeit` | iPhone-App (SwiftUI, iOS 16+) | `org.dwarftsch.stillzeit` |
| `StillzeitWatch` | watchOS-App (SwiftUI, watchOS 10+), im App-Bundle eingebettet | `org.dwarftsch.stillzeit.watchkitapp` |
| `stillzeitTests` | Unit-Tests (Ansicht „Verlauf“: Einlesen, Maße, Speicher, Lader) | — |
| `stillzeitUITests` | Bildschirmfotos (`ScreenshotTests`) und Start-Tests | — |

Alle Targets sind bewusst **auf iOS/watchOS beschränkt**
(`SUPPORTED_PLATFORMS`) — macOS/visionOS wieder zu aktivieren bricht
Xcode-Cloud-Workflows und den UIKit-/WatchConnectivity-Code.

## Einrichtung auf einem neuen Gerät

1. Repo klonen, `stillzeit.xcodeproj` in **Xcode 16 oder neuer** öffnen
   (Projektformat `objectVersion 77` mit synchronisierten Ordner-Gruppen:
   Dateien im Ordner erscheinen automatisch im Target).
2. **Signing:** Automatic Signing; in den Target-Einstellungen das eigene
   Team wählen, falls abweichend. Für Simulator-Builds ist kein
   Zertifikat nötig.
3. Bauen/Starten: Scheme `stillzeit` (iPhone) bzw. `StillzeitWatch` (Uhr)
   auf einem Simulator. Das war's — keine weiteren Setup-Schritte.

```bash
# CLI-Äquivalente
xcodebuild -project stillzeit.xcodeproj -scheme stillzeit \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild -project stillzeit.xcodeproj -scheme StillzeitWatch \
  -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO build
```

Watch-Test im Simulator: `xcrun simctl pair <watch-udid> <phone-udid>`,
beide booten — die Uhr lädt dann live die iPhone-Einträge (WatchConnectivity
funktioniert zwischen gekoppelten Simulatoren).

## Versionierung & Build-Nummern

- `MARKETING_VERSION`: im Projekt gepflegt, **auf App- und Watch-Target
  identisch halten** (Apple verlangt übereinstimmende
  `CFBundleShortVersionString` von Companion und Watch-App).
  **Konvention:** Major/Minor (1.x.x, x.1.x) über alle Plattformen
  (iOS **und** Android) identisch; die Patch-Stelle darf pro Plattform
  divergieren.
- `CURRENT_PROJECT_VERSION` gilt nur für **lokale** Archive.
  **Xcode Cloud überschreibt die Build-Nummer mit seiner eigenen
  fortlaufenden Zählung** — App Store Connect verlangt steigende
  Build-Nummern nur *innerhalb desselben Versions-Strings*. Kollidiert
  ein Cloud-Build mit einem höheren Alt-Build derselben Version:
  Patch-Version anheben oder in ASC → Xcode Cloud die
  „Next Build Number“ hochsetzen.

## CI

**Xcode Cloud** (App Store Connect): baut/archiviert für TestFlight/App
Store. Im Workflow nur **iOS**-Actions konfigurieren.

**GitHub Actions** (`.github/workflows/ci.yml`, bei jedem Pull Request und
auf `main`): baut die App unsigniert und lässt danach die **Unit-Tests**
(`stillzeitTests`) im iOS-Simulator laufen; ein Lauf, in dem kein Test
ausgeführt wurde, gilt als Fehler.

**GitHub Actions** (`.github/workflows/build-ipa.yml`, manuell): baut eine
**unsignierte IPA** (inkl. eingebetteter Watch-App) und veröffentlicht sie
als GitHub-Release (`v<version>-<run_number>`) — für Sideloading, **nicht**
für Transporter/App Store geeignet (unsigniert). Keine Secrets nötig.

## Herkunft & Datenmigration (Flutter → nativ)

Die App ersetzt eine Flutter-App unter derselben Bundle-ID. Beim
App-Store-Update bleiben alle Nutzerdaten erhalten (iOS migriert den
Container; der Container-Pfad wechselt dabei die UUID — das ist normal):

- **SQLite:** identische Datei `Documents/stillzeit_demo.db` (sqflite legte
  sie dort ab), Schema `user_version 3` inkl. Upgrade-Pfad. Der ISO-Parser
  (`IsoZeit`) toleriert die Mikrosekunden-Zeitstempel alter Dart-Einträge.
- **Einstellungen:** einmalige Migration der `flutter.`-präfixierten Keys
  aus `UserDefaults.standard` (dort speichert Flutters shared_preferences),
  siehe `AppSettings.migrationAusfuehren()`.
- **mTLS-Zertifikate:** liegen unverändert im Documents-Ordner
  (`client.crt`/`client.key`, sichtbar in der Dateien-App via
  `UIFileSharingEnabled`).
- **Watch:** übernommene Server-Verbindung liegt im Keychain der Uhr
  (Service `org.dwarftsch.stillzeit.watch`) — bleibt bei Updates mit
  gleichem Team erhalten.

## Architektur

```
stillzeit/                       iPhone-App
  Models.swift                   Seite/FlaschenArt/Entry/TodayStats, IsoZeit-Parser
  EntryService.swift             Sendable-Protokoll der Datenquellen + Factory
  DemoService.swift              lokale SQLite (C-API, sqflite-kompatibel)
  ApiService.swift               REST-Client (URLSession; PATCH + mTLS)
  Netzfehler.swift               Einordnung: nie gesendet vs. mehrdeutig
  OfflineSpeicher.swift          Warteschlange + Lesestand je Zugang (JSON)
  OfflineService.swift           Offline-Hülle um die Server-Quelle,
                                 Verbindungswache (NWPathMonitor)
  CloudflareServiceToken.swift   Service-Token-Header + Erkennung der
                                 Access-Abweisung (Redirect auf die Login-Seite)
  ClientIdentity.swift           PEM (crt/key) -> SecIdentity (Keychain), inkl. PKCS#8-Parser
  CertSource.swift               Zertifikatsquelle: App-Ordner oder frei
                                 gewählter Ordner (security-scoped Bookmark)
  AppOrdner.swift                hält den App-Ordner in der Dateien-App sichtbar
  AppSettings.swift              UserDefaults + Flutter-Migration
  LocalBackupService.swift       JSON-Backup (Format kompatibel zu Android/Flutter)
  PhoneWatchBridge.swift         WatchConnectivity-Endpunkt für die Uhr
  MhTheme.swift, MhBausteine.swift  Minze & Honig 2.0 (Rollen, Schrift, Bausteine)
  MhVerlauf.swift                Ansicht „Verlauf“ (Guide-Baustein, ohne SwiftUI): Modell
                                 des Verlauf-Vertrags, Leser, Maße, Speicher, Lader
  MhDiagramm.swift               Ansicht „Verlauf“ (Guide-Baustein, Swift Charts): Balken,
                                 Kurve, Ring, Legende, Hinweis beim Antippen, Tabelle
  VerlaufModell.swift            woher die Antwort kommt: Server, Zwischenspeicher oder
                                 mitgelieferte Beispielantwort (lokaler Modus)
  Beispiele/stillzeit-*.json     erfundene Beispielantworten für den lokalen Modus
  HomeView.swift, SettingsView.swift, Dialoge.swift, HomeViewModel.swift
  Bildschirmfotos.swift          Testdaten nur für den Screenshot-UI-Test
  Fonts/                         Figtree (OFL, Lizenz in licenses/)
StillzeitWatch/                  watchOS-App (eigenständig lauffähige UI,
                                 DirectApi für den Direktbetrieb gegen den Server)
```

**Datenquellen (vom Nutzer wählbar):** Server per mTLS-Client-Zertifikat,
Server per API-Key (`X-API-Key`-Header), Server hinter Cloudflare Access per
Service Token oder lokale SQLite ohne Sync.

Im mTLS-Modus lässt sich seit 2.2.2 **zusätzlich** ein API-Key hinterlegen
(eigener Keychain-Account `mtls-api-key`, getrennt vom `api-key` des
API-Key-Modus) — für Server, die beides prüfen. Bleibt das Feld leer, geht
wie bisher kein `X-API-Key`-Header raus.

Der Cloudflare-Modus (seit 2.3.0) sendet `CF-Access-Client-Id` und
`CF-Access-Client-Secret`; beide Hälften liegen in eigenen Keychain-Accounts
(`cf-access-client-id`, `cf-access-client-secret`) und gehen nur gemeinsam
raus — ein halbes Token weist Cloudflare genauso ab wie gar keines. Auch hier
ist ein Zusatz-Key möglich (`cloudflare-api-key`), für Server, die hinter
Access weiter ihren eigenen Key verlangen.

**Access-Abweisung:** Ohne gültiges Token antwortet Cloudflare nicht mit
einem Fehler, sondern leitet auf die Login-Seite des Teams um. `URLSession`
folgt dem, sodass eine HTML-Seite mit Status 200 ankommt. `ApiService` und
`DirectApi` erkennen das am Host der finalen Antwort (Subdomain von
`cloudflareaccess.com`) bzw. an einem 403 mit `cf-ray`-Header und melden es
als Token-Problem. Die Uhr behandelt den Fall wie „Server nicht erreichbar“
und weicht auf das iPhone aus: die Anfrage wurde am Rand abgefangen, hat den
Server also nachweislich nie erreicht.

### Ansicht „Verlauf“ (Diagramme)

Seit 2.4.0 wechselt unter dem Titel ein Schalter zwischen **Eintragen** und
**Verlauf**. Der Verlauf zeigt für 7 Tage, 30 Tage (Standard), 6 Monate und 1 Jahr die
Kennzahlen und Diagramme, die auch die Webseite zeigt: Mahlzeiten pro Tag
(gestapelt), Stillzeit pro Tag, Flasche pro Tag und die Anteile.
„Eintragen“ bleibt, wie es ist; beim Wechsel schließt sich die Tastatur.

**Der Server rechnet, die App zeichnet nur.** Sie holt
`GET <Basis>?action=verlauf&zeitraum=7t|30t|6m|1j` (Schutz wie bei allen
anderen Aufrufen) und zeichnet, was im JSON steht – in der Reihenfolge des
Servers, mit dessen Titeln, Namen, Einheiten und Farbrollen (`data-1` …
`data-6`). Format: „Verlauf-Vertrag“, Version 1
([`docs/verlauf-vertrag.md`](docs/verlauf-vertrag.md)). In der App gibt es keine Bündelung, keine
Durchschnitte und keine Zeitzonenlogik; nur die Prozentanteile im Ring, die
Summe im Hinweis und die Achsenskala entstehen in der Oberfläche. Kommt
später ein Diagramm dazu, ändert sich nur der Server. Eine unbekannte
Diagrammart wird übersprungen; bei einer anderen Vertragsversion steht ein
Hinweis, dass die App ein Update braucht. Was der Server schickt, erscheint
unverändert. Brei und Wasser fehlen darin, wenn die Einstellung
„Brei & Wasser“ der Familie aus ist – das entscheidet der Server, die App
filtert nichts (siehe „Brei & Wasser“ unten).

| Betrieb | Was zu sehen ist |
|---|---|
| Server erreichbar | die frische Antwort; sie wird je Zugang (Modus + Basis-URL) und Zeitraum im Caches-Ordner abgelegt |
| ohne Verbindung | die zuletzt geladene Antwort mit „Stand: … · ohne Verbindung“; wurde der Zeitraum nie geladen, ein Satz und „Erneut versuchen“ |
| Server lehnt ab (400, 401 …) | die Fehlermeldung, kein alter Stand |
| lokaler Modus (SQLite) | eine fest mitgelieferte, erfundene Beispielantwort, als „Beispieldaten“ gekennzeichnet – bewusst keine zweite Rechenlogik in der App |

Geladen wird, sobald die Ansicht offen ist; beim Schließen verwirft sie ihren
Stand, ein neuer Eintrag zählt beim nächsten Öffnen also mit. Einträge von
der Uhr und eine zurückkehrende Verbindung laden die offene Ansicht neu.

`MhVerlauf.swift` und `MhDiagramm.swift` sind Bausteine des Design-Guides
(wie `MhTheme.swift`/`MhBausteine.swift`, eingebaut mit
`tools/einbauen_verlauf_ios.sh`) und enthalten nichts Stillzeit-Spezifisches;
app-eigen ist nur `VerlaufModell.swift`. Die Uhr-App hat keine
Verlauf-Ansicht.

### Offline-Betrieb

Bricht die Verbindung weg, bleibt die App benutzbar. `OfflineService` legt
sich dafür über die Server-Quelle (nur in den Server-Modi, nicht im Demo).

**Lesen:** Nach jedem erfolgreichen Laden liegt der Stand als JSON in
`Application Support/Offline/`, getrennt nach Einträgen und Statistik (die
Oberfläche lädt beide nebenläufig). Scheitert das Laden an einem
Netzwerkfehler, zeigt die App diesen Stand statt einer leeren Liste. Ob die
Anfrage ankam, spielt beim Lesen keine Rolle.

**Schreiben:** Was nicht rausging, landet in einer Warteschlange und geht
raus, sobald die Verbindung steht. Entscheidend ist `Netzfehler`:

| Fall | `URLError` | Verhalten |
|---|---|---|
| nie gesendet | kein Netz, DNS, Verbindungsaufbau, TLS | in die Warteschlange |
| mehrdeutig | Zeitüberschreitung, Abbruch mitten drin | Fehlermeldung wie bisher |

Der Unterschied verhindert Duplikate: Bei einem Abbruch mitten in der
Übertragung könnte der Server den Eintrag längst haben, ein zweiter Versuch
legte dann einen zweiten an. Die API kennt keinen Idempotenz-Schlüssel,
deshalb bleibt es in diesen Fällen bei der Meldung.

**Warteschlange.** Neue Einträge bekommen eine negative lokale ID und
erscheinen sofort in der Liste (mit Uhr-Symbol). Änderungen und Löschungen an
einem noch wartenden Eintrag werden direkt in dessen `anlegen`-Aktion
eingearbeitet bzw. werfen sie ganz raus — dadurch beziehen sich alle
`aendern`/`loeschen`-Aktionen immer auf echte Server-IDs, und beim Abarbeiten
kann keine unbekannte ID auftauchen. Solange etwas ansteht, geht auch ein
neuer Schreibzugriff hinten dran statt am Stau vorbei; sonst käme die
Reihenfolge durcheinander.

**Abarbeiten** passiert vor jedem Laden, beim Zurückkehren aus dem
Hintergrund und sobald `NWPathMonitor` wieder einen Pfad meldet. Beim ersten
Verbindungsfehler bricht der Durchlauf ab, der Rest bleibt in der
Reihenfolge stehen. Weist der Server eine Aktion inhaltlich zurück (etwa ein
längst gelöschter Eintrag), fliegt sie raus und wird einmal gemeldet — sonst
blockierte sie die Warteschlange für immer.

Die Ablage hängt am Zugang (Modus + Basis-URL). Ein Serverwechsel zeigt also
nicht die Einträge des anderen und lädt keine Warteschlange dorthin hoch, wo
sie nicht hingehört.

**Die Uhr bleibt aussen vor.** `PhoneWatchBridge` holt sich die Quelle ohne
Offline-Hülle: die Uhr führt eine eigene Outbox und bekäme sonst ein
„erledigt“ gemeldet, während der Eintrag noch beim iPhone liegt. Scheitert
die Übertragung, meldet die Brücke das weiterhin an die Uhr, die den Eintrag
dann selbst aufbewahrt und erneut schickt.

### Concurrency-Konventionen

Das Projekt ist unter `SWIFT_STRICT_CONCURRENCY=complete` **meldungsfrei**
— bitte so halten (Xcode Cloud eskaliert Verstöße zu Fehlern):

- `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`; MainActor wird explizit
  annotiert (`HomeViewModel`, `WatchConnectivityStore`).
- `EntryService` ist `Sendable`; `DemoService`/`PhoneWatchBridge` sind
  begründet `@unchecked Sendable` (serielle Queue bzw. zustandslos).
- `URLSession` wird im `init` erzeugt, nicht `lazy` (lazy wäre bei
  parallelen Erst-Requests nicht threadsicher).

## Watch-Protokoll (WatchConnectivity)

Uhr → iPhone per `WCSession.sendMessage`; `PhoneWatchBridge` antwortet.
JSON-kompatible Dictionaries:

```
Anfrage:  {"action": "...", "arguments": { ... }}
Antwort:  {"ok": true, "data": { ... }}  bzw.  {"ok": false, "error": "..."}
```

Aktionen: `getConnection` (überträgt die Server-Konfiguration des Telefons,
bei mTLS inkl. PEM als Base64, im Cloudflare-Modus inkl.
`cf_access_client_id`/`cf_access_client_secret`, jeweils – falls hinterlegt –
mit dem zusätzlichen `api_key` — die Uhr kann danach direkt mit dem Server
sprechen und fällt bei Nichterreichbarkeit automatisch auf das iPhone
zurück), `getDashboard` (letzte 12 Einträge), `createEntry`, `updateEntry`.
Ein `mode`, den die Uhr nicht kennt, gilt ihr als „nichts zu übernehmen“ —
eine alte Uhr an einem neuen iPhone bleibt damit im Relay lauffähig.
**Dieses Protokoll ist byte-identisch zur Android/Wear-Strecke** —
Änderungen immer in beiden Repos nachziehen.

## REST-API & Datenmodell

Basis-URL konfiguriert der Nutzer in den Einstellungen. Alle Antworten JSON.

| Endpunkt | Zweck |
|---|---|
| `GET <base>` | Einträge von heute und gestern (Kalendertage in Europe/Berlin), neueste zuerst: `{"entries": [...]}` |
| `GET <base>?action=heute` | Tagesstatistik (gesamt, links, rechts, beidseitig, flasche, total_ml, total_minuten + brei, wasser, total_g_brei, total_ml_wasser, brei_wasser_aktiv) |
| `GET <base>?action=last` | letzter Eintrag, zusätzlich mit `zeit_kurz`; ohne Einträge `{}` (von der App nicht genutzt) |
| `DELETE <base>?action=last` | letzten Eintrag löschen (von der App nicht genutzt) |
| `GET <base>?action=einstellungen` | Einstellung der Familie: `{"brei_wasser_aktiv": true\|false}` |
| `POST <base>?action=einstellungen` | Einstellung ändern, Body `{"brei_wasser_aktiv": true}` bzw. `false` (echter Wahrheitswert); Antwort ist der neue Stand |
| `GET <base>?action=verlauf&zeitraum=7t\|30t\|6m\|1j` | fertig gerechnete Antwort für die Ansicht „Verlauf“ (Verlauf-Vertrag Version 1): Achse, Kennzahlen, Diagramme; 400 bei unbekanntem Zeitraum |
| `POST <base>` | Eintrag anlegen |
| `PATCH <base>?id=42` | Menge (Flasche/Brei/Wasser; Flaschenart nur Flasche) bzw. Dauer ändern |
| `DELETE <base>?id=42` | Eintrag löschen |

Eintrag: `id`, `create_time` (ISO 8601 mit Zeitzonen-Offset), `seite`
(`Links`/`Rechts`/`Beidseitig`/`Flasche` sowie `Brei`/`Wasser`, wenn die
pro Familie schaltbare Server-Option aktiv ist — `?action=heute` liefert
`brei_wasser_aktiv` und die Zusatzfelder `brei`, `wasser`, `total_g_brei`,
`total_ml_wasser`; `gesamt` zählt weiterhin nur Milchmahlzeiten), `menge`
(Flasche/Wasser in ml, Brei in g), `einheit` (`ml`/`g`/null),
`flaschen_art` (`Pre`/`Mutter`, nur Flasche), `dauer_minuten` (nur
Still-Einträge). Fehler: `{"error": "..."}` mit passendem HTTP-Status.
Die Query-Form (`?id=42`) ist Absicht — sie funktioniert auf allen Hosts
inklusive der Legacy-Route ohne `/api/`. Die lokale Tabelle `entries`
spiegelt exakt dieses Modell.

Die App nutzt alle Aufrufe der Tabelle außer den beiden mit `?action=last`; die sind für andere Programme da
(z. B. Home Assistant). `POST` liefert `201` und den neuen Eintrag, `PATCH` und `DELETE` liefern
`{"success": true, …}`. `POST` mit dem Header `X-HTTP-Method-Override: PATCH` bzw. `DELETE` wirkt wie die
jeweilige Methode.

### Eigenen Server einrichten

Die Server-Seite gehört nicht zu diesem Repo. Wer einen eigenen Server betreiben will, braucht HTTPS, PHP und
MariaDB/MySQL, diese Tabelle und unter der Basis-URL (ein Ordner, z. B.
`https://example.org/stillzeit-tracker/api/`) eine `index.php`, die die Aufrufe oben beantwortet und den Header
`X-API-Key` prüft (sonst `401`). Der Webspace muss `PATCH` und `DELETE` durchlassen. Die Einstellung
„Brei & Wasser“ ist ein einzelner Ja/Nein-Wert je Familie und muss nicht in der Datenbank liegen. Dieselbe
Anleitung steht in der App unter Einstellungen → „Aufbau API“ und „Aufbau Datenbank“.

```sql
CREATE TABLE still_data (
  id INT AUTO_INCREMENT PRIMARY KEY,
  create_time DATETIME NOT NULL,       -- UTC
  seite VARCHAR(16) NOT NULL,          -- Links, Rechts, Beidseitig, Flasche, Brei, Wasser
  menge INT NULL,                      -- Flasche/Wasser in ml, Brei in g
  flaschen_art VARCHAR(16) NULL,       -- Pre, Mutter (nur Flasche)
  dauer_minuten INT NULL,              -- nur Links, Rechts, Beidseitig
  KEY idx_create_time (create_time)
) CHARACTER SET utf8mb4;
```

### „Brei & Wasser“: ein Haken für die ganze Familie

Seit 2.5.0 gilt **ein Haken für die ganze Familie**, gespeichert auf dem
Server: derselbe wie auf der Webseite (Stillzeit → Einstellungen). Wer ihn in
der App unter Einstellungen → „Brei & Wasser“ umstellt, ändert ihn für alle
Geräte und die Webseite; umgekehrt übernimmt die App eine Änderung von dort.

- **Lesen:** bei jedem Laden aus `?action=heute` (`brei_wasser_aktiv`) – also
  auch beim Zurückkehren in den Vordergrund – und beim Öffnen der
  Einstellungen aus `?action=einstellungen`. Der letzte Stand je Zugang
  (Modus + Basis-URL) bleibt gemerkt, damit die Buttons auch ohne Verbindung
  stimmen.
- **Schreiben:** `POST ?action=einstellungen`. Das geht nur mit Verbindung
  und wartet nie in der Offline-Schlange; scheitert es, bleibt der Schalter,
  wie er war, und die App meldet den Grund.
- **Ist der Haken aus,** liefert der Server Brei und Wasser nirgends aus
  (Liste, Tageszahlen, Verlauf); die App filtert nichts selbst. Gelöscht wird
  nichts – nach dem Einschalten sind die Einträge wieder da. Der
  zwischengespeicherte Verlauf wird bei einer Änderung verworfen.
- **Kein Server, der die Einstellung führt** (lokaler Modus, älterer Server
  ohne `brei_wasser_aktiv`): Dann gilt der Schalter nur auf diesem Gerät. Im
  Server-Betrieb warnen die Einstellungen dabei, dass der Server Brei- und
  Wasser-Einträge ablehnen kann. Bis 2.4.0 mussten Server-Option **und**
  Schalter am Gerät an sein.
- **Uhr:** bekommt mit `getDashboard` denselben Stand wie das iPhone; im
  Direktmodus liest sie ihn wie bisher selbst aus `?action=heute`.

Die Entscheidung steckt in `breiWasserSichtbar(server:lokal:)`
(`stillzeit/BreiWasser.swift`).

## Sicherung & Gerätewechsel

Auf iOS gibt es kein Gegenstück zu Androids `backup_rules.xml` /
`data_extraction_rules.xml`. Gesteuert wird über die Dateiablage
(`Documents` wird gesichert, `Library/Caches` und `tmp` nicht),
`isExcludedFromBackup` und die Keychain-Attribute.

| | iCloud-Backup | Direkttransfer (Schnellstart) |
|---|---|---|
| Einträge (SQLite) | ✅ | ✅ |
| API-Keys & Service Token (Keychain) | ❌ | ✅ |
| Client-Zertifikat | ❌ | ❌ |

Die API-Keys (der des API-Key-Modus, die optionalen Zusatz-Keys des mTLS-
und des Cloudflare-Modus) sowie beide Hälften des Cloudflare Service Tokens
liegen in der Keychain, mit `kSecAttrAccessibleAfterFirstUnlock`
und **ohne** `kSecAttrSynchronizable`. Damit sind sie beim Direkttransfer und
im verschlüsselten Finder-Backup dabei, aus einem iCloud-Backup dagegen nicht
wiederherstellbar — die iOS-Entsprechung der Android-Entscheidung
„`<device-transfer>` ja, `<cloud-backup>` nein“. Nach einer Wiederherstellung
aus iCloud sind sie einmal neu einzutragen. Die Uhr legt ihre übernommene
Verbindung in `ServerConnectionStore` mit demselben Attribut ab.

Client-Zertifikate (`client.crt` / `client.key`) liegen im App-Ordner der
Dateien-App und sind nach einem Gerätewechsel gegebenenfalls neu abzulegen.
Dafür müssen zwei Dinge zusammenkommen:

1. **`UIFileSharingEnabled` und `LSSupportsOpeningDocumentsInPlace` im
   Bundle.** `UIFileSharingEnabled` steht in `AppInfo.plist` und **nicht**
   als `INFOPLIST_KEY_UIFileSharingEnabled` im Projekt: diesen Schlüssel
   kennt Xcode als Build-Setting nicht und verwirft ihn kommentarlos. Genau
   daran lag es – der Schlüssel stand im Projekt und kam nie im Binary an.
   `GENERATE_INFOPLIST_FILE` bleibt `YES`; Xcode nimmt `AppInfo.plist` als
   Basis und mergt die `INFOPLIST_KEY_*`-Werte hinein.
2. **Mindestens eine sichtbare Datei in `Documents/`.** iOS blendet den
   Ordner sonst aus. `AppOrdner` hält dafür beim Start eine `README.txt`
   vor und legt sie an, sobald sie fehlt – bewusst ohne Leer-Prüfung:
   `contentsOfDirectory` zählt auch unsichtbare Punkt-Dateien mit, für iOS
   gilt der Ordner damit trotzdem als leer.

Der Build-Check liest beide Schlüssel mit `PlistBuddy` aus dem gebauten
Bundle und schlägt fehl, wenn einer nicht `true` ist. Dass beide ankommen –
einer aus der Datei, einer aus den Build-Settings – belegt zugleich, dass
der Merge greift; `CFBundleShortVersionString` wird als zweiter Beleg
mitgeprüft.

Alternativ lässt sich unter *Einstellungen → Server (mTLS-API)* ein
beliebiger anderer Ordner auswählen. Er wird als security-scoped Bookmark
gespeichert. Nach einer Wiederherstellung auf einem neuen Gerät zeigt das
Bookmark ins Leere; die App meldet das und bittet darum, den Ordner erneut
auszuwählen.

Unabhängig davon gibt es das manuelle Backup unter *Einstellungen → Backup*.

## Design-System „Minze & Honig 2.0“

Quelle der Wahrheit: der Guide im Repo `DesignGuide` (`DESIGN_GUIDE.md`,
`tokens/design-tokens.json`). Im Code: `stillzeit/MhTheme.swift` (Rollen
hell/dunkel als dynamische Farben, Radien, Abstände, Typo-Skala mit Dynamic
Type, `MhDarstellung.einrichten()` für Navigationsleiste und Segmente) und
`stillzeit/MhBausteine.swift` (Buttons, Segmentschalter, Auswahl, Listen,
Statistik, Hinweise, Felder). Die Uhr hat eine eigene kleine Datei
`StillzeitWatch/MhUhr.swift` mit den dunklen Rollen (kein UIKit).

- **Farbe ist Signal, keine Fläche.** Genau eine Hauptaktion je Ansicht
  (`primary`: Minze-700 mit weißer Schrift, dunkel Minze-400 mit dunkler
  Schrift), alles andere Haarlinie oder Text. Keine Pastell-Buttons oder
  -Karten.
- **Komponenten nutzen nur Rollen** (`Mh.text`, `Mh.border`, `Mh.data1` …),
  nie Skalenwerte.
- **Datenfarben wie im Web:** Stillen (Links/Rechts/Beidseitig) `data1`
  Minze, Flasche `data2` Honig, Brei/Wasser `data3` Flieder — immer als
  10-pt-Punkt neben dem Namen, nie allein. In der Ansicht „Verlauf“ nennt
  der Server die Rolle je Reihe (`data-1` … `data-6`, `Mh.datenfarbe`); dafür
  gibt es zusätzlich `data4` bis `data6`.
- **Dunkel:** Grund `#1F2221`, Flächen `#262A28`, Linien `#343A36`; farbiger
  Text nur aus den 200/300er-Stufen. Hell/Dunkel folgt dem System.
- **Schrift Figtree** (OFL, Lizenz in `licenses/Figtree-OFL.txt`), nur
  400/500/600, keine Kursive. iPhone: `stillzeit/Fonts`, eingetragen in
  `UIAppFonts` (`AppInfo.plist`) und zur Not zur Laufzeit registriert
  (`MhSchrift.registrieren()`); Uhr: `StillzeitWatch/Fonts` + `UIAppFonts`
  der Watch-`Info.plist`. Große Zahlen dünn (400) in Textfarbe, Einheit klein.
- **Symbole:** eigene Liniensymbole (`Mh*.imageset` im Asset-Katalog,
  Vektor, Template) statt Emojis und SF Symbols. Nicht benutzte Sätze werden
  nicht mitgeliefert. Die Uhr behält ihre SF Symbols (Aufbau unverändert).
- **AccentColor:** `primary` (hell `#38664C`, dunkel `#82BD9B`).
- **Form:** Radius 6 (Auswahl) / 10 (Buttons, Felder) / 14 (Karten) /
  20 (Blätter). Linien 1 pt, Karten ohne Schatten. Touch-Ziele min. 44 pt.

**Bildschirmfotos:** Workflow „Bildschirmfotos“ (`screenshots.yml`, bei
jedem Push auf `claude/**` oder von Hand) startet `ScreenshotTests` im
iOS-Simulator, hell/dunkel und mit normaler und sehr großer Schrift. Die App
bekommt dazu `-MhBildschirmfotos 1` und `-data_source_mode demo` und spielt
dann im lokalen Modus erfundene Testdaten ein (`Bildschirmfotos.swift`);
ohne diese Argumente passiert nichts. Für die Ansicht „Verlauf“ reicht der
Test im Debug-Build zusätzlich erfundene Antworten herein (Leerzustand,
anderes Format, Stand ohne Verbindung, Fehler). Vor den Fotos laufen im
selben Workflow die Unit-Tests. Die PNGs liegen als Artefakt
„bildschirmfotos“ am Lauf.

## Sicherheit / was nie ins Repo darf

Provisioning-Profile, `.p12`/Private Keys, App-Store-Connect-API-Keys,
API-Keys und Server-URLs von Nutzern. Signing läuft über Automatic
Signing bzw. Xcode Cloud — es liegen bewusst keinerlei Credentials im Repo.
