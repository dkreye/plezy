Plezy+
======

Fork von https://github.com/edde746/plezy, Basis 2.26.0
Branch: plezy-plus (main bleibt eine Kopie des Originals)
App-ID biz.kreye.plezy, lässt sich neben dem originalen Plezy installieren.
Ausführliche Beschreibung: PLEZY-PLUS.md

Daneben gibt es den Branch plezy-star (Plezy*, App-ID
biz.kreye.plezystar): Plezy 3.0.0-beta.6 ohne funktionale Änderungen,
beschrieben in PLEZY-STAR.md.


INSTALLATION
------------

1. APK holen: GitHub -> Actions -> "Plezy+ APK" -> neuester grüner Lauf
   -> Artefakt plezy-plus-apk (ZIP mit beiden APKs).

     plezy-plus-arm64-v8a.apk     Shield, Handy, Tablet
     plezy-plus-armeabi-v7a.apk   Fire TV Stick (32 Bit)

2. Am Gerät Entwickleroptionen und Netzwerk-Debugging einschalten.

3. Installieren oder aktualisieren, Daten bleiben dabei erhalten:

     adb connect <IP-des-Geräts>:5555
     adb install -r plezy-plus-arm64-v8a.apk

4. In der App den Server anmelden (Plex, Jellyfin oder Emby).

Für Editionen, Sammlungen, Bewertungen, die neuen Filter und "Aus
Weiterschauen entfernen" mit Jellyfin muss der Server Jellyfin+ sein
(dkreye/jellyfin).

Nützliche Einstellungen in der App:

  Wiedergabe -> Verhalten   Titelmelodie in den Details, Lautstärke
                            in Prozent (Vorgabe 30, 0 = aus)
  Darstellung               Bewertungen auf Covern
  Trakt                     Bewertungen synchronisieren (Vorgabe aus),
                            einmalige Abgleiche

APK bauen: Jeder Push auf plezy-plus startet den Workflow. Nötig sind
diese Repository-Secrets (Settings -> Secrets and variables -> Actions):

  ANDROID_KEYSTORE_BASE64   Keystore, Base64 in einer Zeile
  ANDROID_STORE_PASSWORD    Passwort des Keystores
  ANDROID_KEY_PASSWORD      Passwort des Schlüssels
  ANDROID_KEY_ALIAS         plezyplus

Den Keystore sichern, aber nie einchecken: Aktualisierungen nimmt Android
nur mit demselben Schlüssel an.


ANPASSUNGEN IM FORK
-------------------

Detailseite
- Reihe mit allen Editionen des Films (Jellyfin+ auch bei Serien).
- Je Sammlung eine Reihe, auch aus anderen Bibliotheken.
- Reihe "Crew" mit Regie, Drehbuch und Produktion, bei Serien aus den
  Folgen ermittelt.
- Heimvideos öffnen zuerst ihre Detailseite.
- Leise Titelmelodie (nur Android).
- "Metadaten aktualisieren" für einzelne Einträge.

Personen
- Die Filmografie zeigt alle Rollen einer Person, getrennt nach
  Besetzung und Crew, neueste zuerst.
- Fotos und Biografie auch für Personen aus NFO-Dateien (Plex).

Editionen und Versionen
- Die Edition steht am Ende aller Infozeilen.
- Die Versionsauswahl zeigt den Namen aus dem Dateinamen ("528p").

Bewertungen
- Eigene Bewertung als gelber Stern auf der Zehner-Skala, bei Jellyfin
  statt des Herzens. <userrating> der NFO als weißer Stern.
- Bewertung auf den Covern und an den Staffeln.
- Jellyfin+: IMDb und Rotten Tomatoes, Sortieren und Filtern nach eigener
  und NFO-Bewertung.

Mehrteilige Videos (pt1, pt2 ...)
- Jellyfin+: Alle Teile laufen wie ein Video, mit gemeinsamer Zeitleiste,
  Fortsetzen und Springen über alle Teile. Auch beim Download.
- Mit einem normalen Jellyfin-Server spielt nur der erste Teil.

Bibliotheken und Suche
- Jellyfin: Reihen "Zuletzt veröffentlicht", "Ungesehen" und "Zuletzt
  gesehen" im Reiter "Empfohlen", die ersten beiden auch auf der
  Startseite. Dort nur Film- und Serienbibliotheken.
- Jellyfin: Sammlungen zeigen nur Titel der geöffneten Bibliothek, die
  Suche findet auch Sammlungen.
- Filter für Jellyfin+: Nicht zugeordnet, Duplikate, Auflösung,
  Dynamikumfang, Mit Edition, Mit Studio, Freitext in Edition,
  Markierungen, Studios und Beschreibung.
- Jellyfin+: "Aus Weiterschauen entfernen" im Menü des Eintrags. Bei
  einer Folge gilt es für die ganze Serie.
- Plex: Bereichsfilter schließen beide Grenzen ein.

Audio und Untertitel
- Wechselt das Audio, folgen die Untertitel der Regel des Kontos.
- Jellyfin+: Eine geänderte Spur gilt für die ganze Serie.

Trakt
- Einmaliger Abgleich von Gesehen-Status und Bewertungen.
- Bewertungen auf Wunsch auch laufend an Trakt.

Bedienung und Darstellung
- Suche direkt nach "Start", auf dem TV keine Zurück-Pfeile.
- Lange Titel laufen auf dem TV als Laufschrift.
- Sortieren: Der schon aktive Richtungspfeil lässt sich antippen und
  übernimmt die Auswahl.
- Einheitliche Infozeilen, Symbole und Reihenabstände.
