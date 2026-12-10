cat <<'README_END' > README.md
# ChatGPT AutoPrompt

Android-Automatisierungs-App in **Kotlin**, **Jetpack Compose** und **Material Design 3** zur kontrollierten, zeitgesteuerten Eingabe von Prompts in der ChatGPT-Android-App (`com.openai.chatgpt`) über einen `AccessibilityService`.

* **Application-ID / Namespace:** `de.autoprompt.chatgpt`
* **Version:** `2.0.0` (`versionCode = 1`)
* **SDK-Anforderungen:** `minSdk = 26` (Android 8.0), `targetSdk = 36`, `compileSdk = 37`

---

## Funktionsumfang & technische Umsetzung im Code

### 1. Automatische Prompt-Eingabe (`ChatGptNodeInspector`, `AutomationEngine`)
* Verwaltet eine geordnete Warteschlange aus `PromptItem`-Einträgen (erstellen, bearbeiten, aktivieren/deaktivieren, verschieben, löschen, Standard-Prompts laden).
* `ChatGptNodeInspector` durchsucht den sichtbaren `AccessibilityNodeInfo`-Baum (begrenzt auf Tiefe `35` und maximal `650` Knoten):
  * Findet das aktive Eingabefeld (`isEditable` bzw. `android.widget.EditText`), fokussiert es (`ACTION_FOCUS`) und setzt den Text per `ACTION_SET_TEXT`.
  * Lokalisiert die aktivierte Senden-Schaltfläche anhand deutscher/englischer Schlüsselbegriffe (*„senden“*, *„nachricht senden“*, *„send“*, *„send prompt“*, *„send message“*, *„abschicken“*, Resource-ID `send` oder Fallback über Geschwister-Buttons) und löst `ACTION_CLICK` aus.

### 2. Start-, Stopp- und Not-Aus-Steuerung (`MainScreen`, `AutomationEngine`, `AutomationNotifier`, `EmergencyStopReceiver`)
* **Start / Stopp:** Startet bzw. beendet die Coroutine-Schleife `runAutomationLoop()` regulär.
* **Not-Aus (`triggerEmergencyStop`):** Bricht laufende Jobs sofort ab, gibt Injektionssperren frei und setzt `emergencyLocked = true` (`AutomationPhase.EMERGENCY_STOPPED`). Ein erneuter Start bleibt gesperrt, bis der Benutzer den Zustand explizit über `resetEmergencyStop()` (*„NOT-AUS zurücksetzen“*) freigibt.
* **Zugriff aus der Statusleiste:** `AutomationNotifier` zeigt auf Kanal `autoprompt_control_channel` eine permanente Steuerung mit direkten Aktions-Buttons für **Stopp** (`de.autoprompt.chatgpt.ACTION_GRACEFUL_STOP`) und **NOT-AUS** (`de.autoprompt.chatgpt.ACTION_EMERGENCY_STOP`) über `EmergencyStopReceiver`.

### 3. Einstellbare Zeitintervalle & Zustandsmaschine (`AutoPromptModels`, `AutomationEngine`)
* Durchläuft die Phasen `IDLE` → `WAITING_FOR_APP` → `INJECTING` → `SUBMITTING` → `WAITING_GENERATION_START` → `GENERATING` → `RESPONSE_STABILIZING` → `INTERVAL_COOLDOWN` → `COMPLETED` (bzw. Wiederholung bei `loopQueue = true`).
* Konfigurierbare Zeitparameter:
  * `intervalSeconds`: Pause zwischen zwei Prompts (`3–600 s`, Standard `15 s`)
  * `responseDebounceSeconds`: Stabilitätsfenster nach Antwortende (`1–30 s`, Standard `3 s`)
  * `minWaitAfterSendSeconds`: Mindestwartezeit nach Absenden (`1–20 s`, Standard `3 s`)
  * `generationTimeoutSeconds`: Maximale Wartezeit pro Antwort (`30–600 s`, Standard `180 s`)

### 4. Android AccessibilityService (`ChatGptAutoPromptAccessibilityService`)
* Überwacht `TYPE_WINDOW_STATE_CHANGED`, `TYPE_WINDOW_CONTENT_CHANGED`, `TYPE_VIEW_TEXT_CHANGED` und `TYPE_VIEW_CLICKED` (gedrosselt auf `250 ms` zwischen Inhaltsereignissen).
* Konfiguration in `app/src/main/res/xml/accessibility_service_config.xml` (`canRetrieveWindowContent="true"`, `flagReportViewIds|flagRetrieveInteractiveWindows`).
* Im `AndroidManifest.xml` deklariert mit `android:exported="true"` und geschützt über `android.permission.BIND_ACCESSIBILITY_SERVICE`.

### 5. Erkennung abgeschlossener Antworten (`ChatGptNodeInspector`, `AutomationEngine`)
* `findStopButton()` prüft ausschließlich **anklickbare, aktivierte** Steuerelemente auf Stopp-Schlüsselbegriffe (*„antwort stoppen“*, *„generierung stoppen“*, *„stopp“*, *„stop generating“*, *„stop response“*, *„stop streaming“* bzw. Resource-ID `stop`), sodass entsprechende Wörter im Chatverlauf keine Fehlalarme auslösen.
* Eine Antwort gilt als abgeschlossen, sobald kein Stopp-Button mehr aktiv ist, das Eingabefeld wieder sichtbar bereitsteht und sich der aus sichtbaren Textknoten berechnete `contentFingerprint` über `responseDebounceSeconds` nicht mehr ändert.

### 6. Schutz vor doppelten Eingaben (`DuplicateGuard`)
* Thread-sichere `Mutex`-Absicherung mit drei Prüfungen vor jeder Injektion:
  1. Verhindert parallele Verarbeitung desselben normalisierten Prompts (`activeInjectionHash`).
  2. Blockiert die Eingabe, wenn das Ziel-Eingabefeld bereits den identischen normalisierten Text enthält.
  3. Prüft per SHA-256-Hash gegen den Sitzungs-Cache (`recentHashes`) und den persistenten Verlauf aus DataStore innerhalb von `duplicateCooldownSeconds` (`10–86400 s`, Standard `300 s`).

### 7. Persistente Speicherung (`SettingsRepository`)
* Nutzt **Jetpack DataStore Preferences** (`chatgpt_autoprompt_prefs`) für alle Einstellungen, die JSON-serialisierte Prompt-Liste (`prompts_json`) sowie `last_prompt_hash` und `last_sent_timestamp_ms`.

### 8. Deutsche Benutzeroberfläche (`MainScreen`, `MainViewModel`, `Theme`, `MainActivity`)
* Vollständig deutschsprachige Material-Design-3-Oberfläche (`ChatGptAutoPromptTheme` mit Dynamic Color ab Android 12 / API 31) und Edge-to-Edge-Darstellung (`enableEdgeToEdge()`).
* 3 Navigationstabs: **Steuerung** (Statuskarte, Start/Stopp/Not-Aus, Prompt-Liste), **Einstellungen** (Regler, Schalter, Paketname mit explizitem Speichern) und **Protokoll** (bis zu 150 Einträge mit Zeitstempel und Level).
* Fragt ab Android 13 (`TIRAMISU`) die Laufzeitberechtigung `POST_NOTIFICATIONS` für die Not-Aus-Benachrichtigung an.

---

## Projektstruktur

```text
ChatGPTAutoPrompt/
├── .github/workflows/android-apk.yml
├── app/
│   ├── build.gradle.kts
│   ├── proguard-rules.pro
│   └── src/
│       ├── main/
│       │   ├── AndroidManifest.xml
│       │   ├── res/
│       │   │   ├── values/{strings.xml,themes.xml}
│       │   │   └── xml/{accessibility_service_config.xml,backup_rules.xml,data_extraction_rules.xml}
│       │   └── java/de/autoprompt/chatgpt/
│       │       ├── AutoPromptApplication.kt
│       │       ├── MainActivity.kt
│       │       ├── data/SettingsRepository.kt
│       │       ├── engine/{AutomationEngine.kt,ChatGptNodeInspector.kt,DuplicateGuard.kt}
│       │       ├── model/AutoPromptModels.kt
│       │       ├── service/{AutomationNotifier.kt,ChatGptAutoPromptAccessibilityService.kt,EmergencyStopReceiver.kt}
│       │       └── ui/{MainScreen.kt,MainViewModel.kt,theme/Theme.kt}
│       └── test/java/de/autoprompt/chatgpt/engine/DuplicateGuardTest.kt
├── build.gradle.kts
├── gradle.properties
├── gradle/
│   ├── libs.versions.toml
│   └── wrapper/gradle-wrapper.properties
└── settings.gradle.kts
```

---

## Build, Tests & Signatur

* **Build-Toolchain:** Gradle `9.5.0`, Android Gradle Plugin `9.3.3`, Kotlin `2.4.21`, JDK `17`, Compose BOM `2026.09.00`.
* **Unit-Tests:** `DuplicateGuardTest` prüft die Cooldown-Sperre nach Normalisierung sowie die Eingabefeld-Erkennung.
* **GitHub Actions (`.github/workflows/android-apk.yml`):** Führt `gradle testDebugUnitTest assembleRelease --no-daemon` aus, signiert die APK (über GitHub-Secrets `KEYSTORE_*` oder einen automatisch erzeugten Release-Keystore) und veröffentlicht `app-release.apk` sowie das Quellcode-Archiv unter **Releases**.
* **Lokaler Aufruf (mit installiertem JDK 17 & Android SDK):**
  ```bash
  gradle testDebugUnitTest assembleRelease
  ```

---

## Nutzung auf dem Android-Gerät

1. Signierte `app-release.apk` installieren.
2. Benachrichtigungsberechtigung erlauben (für den dauerhaften Not-Aus-Zugriff).
3. Über den Hinweis in der App die Android-Bedienungshilfen öffnen und **„ChatGPT AutoPrompt Bedienungshilfe“** aktivieren.
4. Prompts anlegen, Intervalle prüfen und in der App auf **Start** tippen.
README_END

git add README.md
git commit -m "README.md aus Quellcode erstellt"
git push