# Plezy+

Persönliche Variante von [Plezy](https://github.com/edde746/plezy) mit Erweiterungen für Editionen und Sammlungen. Sie wird neben dem originalen Plezy installiert.

| | |
|---|---|
| Basis | `edde746/plezy` Release `2.26.0`, Commit `671a0d7` (09.11.2026), Version 2.26.0+160 |
| Flutter | 3.47.1 (wie im offiziellen Build-Workflow) |
| Branch | `plezy-plus` |

## Änderungen

Der Branch besteht aus drei Commits auf der Basis:

1. **Build und CI** – Workflow „Plezy+ APK“ und diese Doku
2. **Quellcode** – Editionen-, Sammlungs- und Crew-Reihen, Filmografie über alle Rollen, Besetzung/Crew getrennt, Versionsnamen, Beschriftungen in den Dateiinformationen, Reihenabstand im Raster, Edition und Bewertungen, einheitliche Infozeilen, Suche direkt nach „Start“, Bereichsfilter mit Grenzen, eigene App-ID
3. **Emby/Jellyfin, Serien-Crew** – Crew-Reihe, Besetzung/Crew und Beschriftungen auch für Emby/Jellyfin; Crew-Reihe für Serien aus den Folgen; „Metadaten aktualisieren“ für einzelne Einträge (alle Server)

### Detailseite: Editionen-Reihe
- Alle Editionen eines Films (gleiche guid in derselben Bibliothek), Standard zuerst als `<Standard>`, die übrigen mit ihrem Editionsnamen.
- Erscheint nur, wenn es mehr als eine Edition gibt.
- Direkt unter dem Kopfbereich, vor der Besetzung und bei Serien vor den Episoden – auf TV wie auf Handy/Desktop.
- Auch für Jellyfin, wenn der Server Jellyfin+ ist (`dkreye/jellyfin`, Branch `jellyfin-plus`): Er liefert das Feld `Edition` und die Editionen über `/Movies/<id>/Editions`, für Filme und Serien. Bei Plex gibt es Editionen nur für Filme. Ohne diese Abfrage (normales Jellyfin, Emby) entfällt die Reihe.

### Detailseite: eine Reihe je Sammlung
- Gilt für Plex und Jellyfin (nur mit Jellyfin+ als Server, der alles in einer Abfrage liefert). Jellyfin-Sammlungen reichen über alle Bibliotheken, deshalb wird jede je Bibliothek in eine eigene Reihe aufgeteilt. Bibliotheken mit gemeinsamen Ordnern zeigen dieselben Einträge nicht doppelt.
- Jede manuelle Sammlung des Eintrags bekommt eine eigene Reihe, dazu die gleichnamigen Sammlungen aus anderen Bibliotheken.
- Reihenfolge: die Sammlungen der eigenen Bibliothek, die kleinste zuerst (nach geladener Größe); bei gleicher Größe die mit den kleineren gleichnamigen Sammlungen in den anderen Bibliotheken (zusammengezählt), dann der längere Name, dann alphabetisch. Hinter jeder folgen ihre gleichnamigen Sammlungen aus den anderen Bibliotheken, alphabetisch nach Bibliotheksname.
- Überschrift immer `Titel <Bibliothek>`, auch für die Sammlung aus der eigenen Bibliothek.
- Ausgeblendet wird eine Sammlung, die nur den Eintrag selbst oder genau die Editionen des Films enthält.
- Die Sammlungsreihen, die der Plex-Server selbst liefert, entfallen, sie wären doppelt.

### Detailseite: langsame Verbindung (Jellyfin)
- Editionen, Sammlungen und „Ähnlich“ laden unabhängig voneinander. Nach spätestens zwei Sekunden erscheint, was da ist; der Rest kommt auf der offenen Seite nach.
- Scheitert eine dieser Abfragen an der Verbindung oder einer Zeitüberschreitung, wird sie bis zu fünfmal wiederholt, solange die Seite offen ist.

### Suche: Sammlungen (Jellyfin)
- Die Suche findet auch Sammlungen: je sichtbarer Bibliothek die, die einen Titel daraus enthalten. Aus der Suche geöffnet zeigt eine Sammlung die Titel dieser Bibliothek; liegt sie in mehreren sichtbaren Bibliotheken, zeigt sie alle.

### Weiterschauen: Eintrag entfernen (Jellyfin+)
- „Aus Weiterschauen entfernen“ im Menü des Eintrags gibt es auch für Jellyfin, der Server muss Jellyfin+ sein. Der Titel fehlt dann in „Weiterschauen“ und „Als Nächstes“, bis er wieder abgespielt wird. Die Stelle zum Fortsetzen bleibt. Bei einer Folge gilt es für die ganze Serie.

### Detailseite: Heimvideos (Jellyfin/Emby)
- Heim- und Musikvideos öffnen wie Filme zuerst ihre Detailseite (Titel, Beschreibung, Abspielen, Extras) statt gleich zu starten; „Weiterschauen“ folgt der Einstellung für „Weiterschauen“. Ohne eigenen Hintergrund zeigt die Seite das Vorschaubild. Extras und Trailer starten weiterhin direkt.

### Detailseite: Crew
- Nach der Besetzung eine Reihe „Crew“ (TV, Handy, Desktop) mit Regie, Drehbuch und Produktion: Foto, Name und Aufgabe, je Person einmal mit allen Aufgaben („Regie, Drehbuch“). Auswählen öffnet die Filmografie. Gilt für Plex und Emby/Jellyfin.
- Serien tragen selbst keine Crew. Plezy+ zählt Regie und Drehbuch aus den Folgen und zeigt die häufigsten (höchstens 20) als Crew-Reihe der Serie, nach den übrigen Reihen nachgeladen (Plex und Emby/Jellyfin).
- Die Info-Zeilen am Seitenende (Studio, Regie, Altersfreigabe) entfallen.

### Filmografie
- Die Filmografie einer Person (aus Besetzung oder Crew) zeigt alle ihre Einträge, egal in welcher Rolle: Darsteller, Regie, Drehbuch, Produktion. Plex führt je Rolle ein eigenes Tag; Plezy+ sucht die übrigen Tags derselben Person und führt deren Filme zusammen, jeden Film einmal. Sortiert wird immer nach Jahr, neueste zuerst, innerhalb eines Jahres alphabetisch (auch bei nur einer Rolle).
- Darsteller und Regie findet die Suche über die plex.tv-Personen-ID (`tagKey`), Drehbuch und Produktion die Listen `/library/sections/<id>/writer` bzw. `/producer` über gleichen Namen und gleiches Foto (diese Listen tragen keinen `tagKey`). Die Listen werden 30 Minuten zwischengespeichert.
- Die Filmografie ist in die Abschnitte „Besetzung“ (Darsteller) und „Crew“ (Regie, Drehbuch, Produktion) geteilt, jeder mit Überschrift und für sich nach Jahr sortiert; ein Abschnitt ohne Einträge entfällt. Ein Film kann in beiden stehen. Bei Emby/Jellyfin zählen zur Crew zusätzlich Musik, Schnitt und Idee (Composer, Editor, Creator).
- Schlägt das fehl, bleibt es bei den Einträgen der einen Rolle.
- Liefert der Server für eine Person keine Einträge (`/library/people/<id>/media` leer, beobachtet bei einem verwalteten Benutzer auf einem Server ohne Plex Pass), holt Plezy+ sie wie die Plex-Apps über die Filter der Film- und Serienbibliotheken (`actor`, `director`, `writer`, `producer`).

### Personen aus .nfo-Dateien
- Plex legt Personen aus lokalen .nfo-Dateien als eigene Tags ohne Foto und ohne plex.tv-ID an. Nur für diese Personen sucht Plezy+ ein Foto; von den Agenten erkannte Personen ohne Foto (mit plex.tv-ID) bleiben ohne. Die Suche beginnt erst, wenn die Reihen der Detailseite geladen sind, damit sie das Öffnen nicht bremst. Plezy+ übernimmt beides vom gleichnamigen, von den Metadaten-Agenten erkannten Tag: das Foto in Besetzung und Crew, die plex.tv-ID für die Biografie auf der Personenseite.
- Plex führt Personen je Bibliothek, und verschiedene Personen können denselben Namen tragen (z. B. zwei „Tom Holland“ mit verschiedener plex.tv-ID). Gewählt wird die plex.tv-ID, die unter den gleichnamigen Einträgen derselben Bibliothek eindeutig ist; sonst die einzige mit Foto; sonst die einzige überhaupt. Bleibt es mehrdeutig, bleibt das Foto leer.
- Auch Filmografie und Biografie einer .nfo-Person folgen dieser Zuordnung.
- Drehbuch- und Produktionslisten nur für Personen, die ausschließlich dort vorkommen. Die Fotos erscheinen schrittweise, sobald sie gefunden sind, und werden je Name für die Sitzung gemerkt.

### Raster
- In allen Medienrastern mit Beschriftung liegen 8 Punkte mehr Abstand zwischen den Reihen als zwischen den Spalten. So steht die Beschriftung sichtbar näher an ihrem eigenen Bild als an der nächsten Reihe. Raster ohne Beschriftung (Vollbild-Karten) bleiben unverändert.

### Darstellung
- TV: Ein zu langer Titel in der Kachel läuft auf der ausgewählten Kachel nach 1,5 s als Laufschrift zum Ende und zurück (je 1 s Pause an den Enden). Ohne Fokus und auf Handy/Tablet bleibt es bei „…“.
- „Besetzung“ und „Crew“ tragen in Filmdetails und Filmografie dieselben Symbole wie die TV-Reihen; die Abschnittsüberschriften der Filmdetails sehen aus wie die übrigen Reihen.
- Personenkarten sind beschriftet wie Filmkarten (Name 13 halbfett, Rolle 11 gedämpft, eine Namenszeile), auf Handy und TV.
- Reihenabstände: Besetzung und Crew im Rhythmus der übrigen Reihen; auf TV in den Filmdetails einheitlich 6 Punkte unter jeder Reihe.
- Der Gesehen-Haken ist 18 statt 24 Punkte groß, auf TV rund drei Viertel davon (13).
- Die Symbole der Reihen in den Filmdetails richten sich nach der Art der Reihe: Editionen Schere, Sammlungen Bibliothek, „Ähnlich“ Sterne, „Mehr mit …“ Person.
- Alle Infozeilen folgen derselben Reihenfolge: Jahr, Altersfreigabe, Laufzeit, (Auflösung usw.), eigene Bewertung, externe Bewertungen, Edition – TV-Detailzeile, TV-Kurzinfo, Detail-Kopf (Handy/Desktop, dort mit dem Knopf für die eigene Bewertung an dieser Stelle), Home-Hero, Listenansicht (auch Suchergebnisse) und Ordneransicht. Die Listenansicht zeigt dafür die Bewertungs-Badges statt der Produktionsfirma und blendet bei Platzmangel zuerst Bewertungen, dann Altersfreigabe und Laufzeit aus. Ausnahme ist die Kurzzeile unter Postern im Raster (Bewertung, Jahr, Laufzeit), damit die Bewertung nicht abgeschnitten wird.

### Reihen je Bibliothek (Jellyfin)
- Der Reiter „Empfohlen“ zeigt bei Film- und Serienbibliotheken nach „Zuletzt hinzugefügt“ drei weitere Reihen: „Zuletzt veröffentlicht“, „Ungesehen“ und „Zuletzt gesehen“. Leere Reihen entfallen. Die Startseite zeigt je Bibliothek „Zuletzt hinzugefügt“, „Zuletzt veröffentlicht“ und „Ungesehen“, und zwar nur für Film- und Serienbibliotheken, nicht für Heimvideos, Musikvideos und Musik.
- „Zuletzt veröffentlicht“: Filme nach Erscheinungsdatum; bei Serien die neueste Folge je Serie nach Ausstrahlungsdatum.
- „Ungesehen“: zufällige Auswahl. Sie wechselt bei jedem Start der App; bis dahin fällt nur Gesehenes heraus. Bei Serien nur solche, von denen noch keine Folge gesehen wurde.
- „Zuletzt gesehen“: vollständig gesehene Filme; bei Serien die, von denen zuletzt eine Folge gesehen wurde.
- „Alle anzeigen“ gibt es bei Filmen für alle drei, bei Serien nur für „Zuletzt veröffentlicht“.

### Trakt: Abgleich
- In den Trakt-Einstellungen gibt es zwei einmalige Aktionen. Beide zählen zuerst und ändern erst nach Bestätigung etwas. Zugeordnet wird nur über IMDb-, TMDB- und TVDB-IDs, nie über den Titel. Alle Editionen und Kopien eines Titels zählen mit. Der Bibliotheksfilter der Trakt-Einstellungen gilt auch hier.
- „Gesehen-Status mit Trakt abgleichen“: Filme und Folgen, die auf Trakt oder auf einem der verbundenen Server (Plex, Jellyfin, Emby) gesehen sind, werden überall als gesehen markiert, nie als ungesehen. Jellyfin, Emby und Trakt bekommen den Zeitpunkt der anderen Seite (Trakt ohne bekannten Zeitpunkt: „unknown“), Plex kann nur den aktuellen speichern. Staffeln und Serien ergeben sich aus ihren Folgen; als Ganzes werden sie nie markiert, weil sonst auch ungesehene Folgen dabei wären. Specials gehen nur an Trakt, wenn dessen Antwort welche enthält: Trakt hat sie zeitweise weggelassen, und jeder Abgleich würde sie sonst doppelt eintragen.
- „Bewertungen mit Trakt abgleichen“ ergänzt eigene Bewertungen, die nur auf einer Seite stehen, auf der anderen: Filme, Serien, Staffeln und Folgen. Weichen beide Seiten voneinander ab, bleibt alles, wie es ist. Emby fehlt, weil es keine Zahlenbewertung kennt.
- Schalter „Bewertungen synchronisieren“ (Standard: aus): Eine Bewertung des Server-Eintrags in Plezy+ geht auch an Trakt, ebenso das Entfernen.

### Titelmelodie
- Android (TV, Handy, Tablet): Auf der Detailseite eines Films, einer Serie oder Staffel spielt Plezy+ die Titelmelodie leise ab (Plex: `theme` bzw. die der Serie; Emby/Jellyfin: `/Items/<id>/ThemeSongs`). Sie blendet aus, sobald die Seite verlassen oder verdeckt wird (z. B. beim Start der Wiedergabe); von der Serie zur Staffel läuft sie weiter.
- Nicht während Musikwiedergabe und nicht offline. Einstellung: Wiedergabe → Verhalten → „Titelmelodie in den Details“, Lautstärke in Prozent (Standard 30, 0 = aus).
- Eigener Android-MediaPlayer (`ThemeMusicPlugin`), unabhängig von den mpv-Playern.

### Metadaten aktualisieren
- Das Kontextmenü von Filmen, Serien, Staffeln, Folgen und Heimvideos bietet „Metadaten aktualisieren“ (Plex, Emby, Jellyfin), wie bisher nur die Bibliothek als Ganzes. Sichtbar nur für Benutzer mit Verwaltungsrechten auf dem Server, also nicht für verwaltete Plex-Benutzer.
- Plex: `PUT /library/metadata/<id>/refresh?force=1` wie Plex Web. Emby/Jellyfin: `/Items/<id>/Refresh` im Modus „Fehlende Metadaten suchen“ (Metadaten und Bilder vom Anbieter, eigene Änderungen bleiben), samt Staffeln und Folgen.
- Der Server arbeitet im Hintergrund; die neuen Daten erscheinen beim nächsten Laden des Eintrags.

### Navigation
- Die Suche steht in der Seitenleiste direkt unter „Start“ und in der unteren Leiste (Handy) direkt neben „Start“; der D-Pad-Fokus folgt derselben Reihenfolge.
- Auf dem TV gibt es keine Zurück-Pfeile oben links; die Zurück-Taste der Fernbedienung übernimmt. Betrifft Film-/Serien-Details (samt Ladeansicht), Discover-Details, Wiedergabe, Sammlung, Person, „Alle anzeigen“, Playlist, Künstler, Album und Einstellungs-Unterseiten. ▲ im Infoblock der TV-Detailansicht bleibt dort stehen.
- Sortierauswahl: Auch ein Tipp auf den schon aktiven Richtungspfeil bestätigt und schließt die Auswahl. Bei Bewertungen und Datumsangaben ist „absteigend“ voreingestellt, dort reagierte der Pfeil vorher nicht.

### Filter
- Filter „Nicht zugeordnet“ für Film- und Serienbibliotheken auf Jellyfin+: Titel ohne ID irgendeiner Online-Datenbank, auch nicht über ein Plugin. Umgekehrt (ausschließen) zeigt er nur zugeordnete. Andere Jellyfin-Server ignorieren ihn.
- Filter „Duplikate“ ebenso auf Jellyfin+: Titel mit mehreren Versionen (Videodateien), bei Serien mit mindestens einer solchen Folge. Bei Plex kommt dieser Filter vom Server.
- Filter „Auflösung“ ebenso auf Jellyfin+: 480, 576, 720, 1080 und 2160, mehrere zugleich. Jede Stufe reicht bis zur nächsten, 480 umfasst auch alles Kleinere. Breite oder Höhe entscheidet, damit Filme im Breitbildformat (1920×800) bei 1080 stehen; bei mehreren Versionen zählt die beste. Bei Plex kommt der Filter vom Server.
- Filter „Edition“ ebenso auf Jellyfin+: Freitext, ein Teil des Namens genügt, Groß- und Kleinschreibung ist egal. Dazu „Mit Edition“ für Titel mit irgendeiner Edition, umgekehrt für die ohne.
- Filter „Markierungen“ und „Studios“ auf Jellyfin+ sind ebenso Freitext statt einer Werteliste (außer bei Musik), Akzente sind egal. „Mit Studio“ findet Titel mit irgendeinem Studio oder ohne. Die Felder heißen beim Bearbeiten der Metadaten genauso.
- Filter „Beschreibung“ auf Jellyfin+: sucht im `<plot>`; alle Wörter müssen vorkommen, die Reihenfolge ist egal.
- Filter „Dynamikumfang“ auf Jellyfin+: SDR, HDR10, HDR10+, HLG und Dolby Vision, mehrere zugleich. Dolby Vision mit HDR10+ steht unter beiden; eine passende Version genügt.
- Bereichsfilter („von“/„bis“, etwa Bewertung, Jahr, Laufzeit) schließen bei Plex beide Grenzen ein. Plex wertet `>>=` und `<<=` streng aus (größer/kleiner als); Plezy+ weitet ganzzahlige Grenzen deshalb um eins: „von 9 bis 10“ wird zu `>>=8` und `<<=11`. Relative Datumsfenster bleiben unverändert.
- Filme ohne eigene Bewertung lassen sich bei Plex nicht filtern: Sie haben keinen Wert und fallen aus jedem Vergleich heraus.

### Extras
- Trailer & Extras zeigen die mit dem Film abgelegten Extras (mit Dateipfad) zuerst, danach die Online-Extras von Plex.

### Audio und Untertitel
- Wird das Audio während der Wiedergabe umgestellt, folgen die Untertitel der Kontoregel „Bei fremdsprachigem Audio anzeigen“: fremde Sprache volle Untertitel, eigene Sprache nur erzwungene. Selbst gewählte Untertitel bleiben. Bei allen anderen Regeln ändert sich nichts.
- Nennt ein Jellyfin-Server keine Untertitel, bleiben sie aus; Plezy wählt dann nicht ersatzweise irgendeine Spur.
- Mit Jellyfin+ gilt eine geänderte Spur für die ganze Serie, und gemerkt wird nur, was von der automatischen Wahl abweicht.

### Edition
- In allen Infozeilen ganz am Ende, nach den Bewertungen (TV-Detailzeile, Detail-Kopf auf Handy/Desktop). Bei Platzmangel wird sie zuletzt ausgeblendet.
- Im schmalen Detail-Kopf (Handy hochkant) bekommt die Edition eine eigene Zeile unter der Bewertungszeile, sobald sie in der Infozeile eine andere Angabe verdrängen würde. Jahr, Altersfreigabe, Laufzeit und eigene Bewertung bleiben so stehen.
- Zusätzlich in Home-Hero und Ordneransicht.

### Bewertungen
- Externe Bewertungen wie in den Plex-Apps nur aus dem `Rating[]`-Array des Eintrags, in Server-Reihenfolge. Das skalare `rating`/`audienceRating`-Paar kann von Tools wie Kometa überschrieben sein (fremder Wert unter dem Symbol der Originalquelle) und dient nur noch als Ersatz.
- Die eigene Bewertung steht in TV-Detailzeile und TV-Kurzinfo als eigener Eintrag vor den externen: gelber Stern, Zehner-Skala.
- Die TV-Kurzinfo (Startseite, Bibliotheken) lädt dafür nach kurzer Verweildauer den vollständigen Eintrag; die Ergebnisse werden je Eintrag zwischengespeichert.
- Auch sonst steht die eigene Bewertung überall auf der Zehner-Skala mit gelbem Stern (Bewertungs-Schaltfläche, Episodenkarten). Startseiten-Karussell, Kartenliste und Ordneransicht zeigen statt der namenlosen Listen-Bewertung die eigene; Katalogeinträge (Trakt usw.) behalten die ihrer Quelle.

- Jellyfin: Die eigene Bewertung ist wie bei Plex eine Sterne-Bewertung von 0 bis 10 und ersetzt das Herz (Favorit) in den Details. Emby behält das Herz.
- Mit Jellyfin+ (`dkreye/jellyfin`) zusätzlich alle Bewertungen, die der Server liefert (`Ratings`: IMDb, Rotten Tomatoes Kritiker/Publikum, TMDB, Metacritic, Letterboxd, Trakt). `<userrating>` aus der .nfo-Datei steht als weißer Stern (Textfarbe) an erster Stelle, für alle Benutzer gleich. Der gelbe Stern ist die Bewertung des Benutzers; ist sie gesetzt, entfällt der weiße. Bibliotheken lassen sich nach der eigenen Bewertung und getrennt davon nach der NFO-Bewertung sortieren und filtern.
- Auf den Covern (Reihen und Raster, nicht in Listen) steht unten links die eigene Bewertung mit gelbem Stern, ohne eigene die der .nfo-Datei mit weißem. Auf dem TV ist sie um ein Drittel kleiner. Auf der Serienseite steht dieselbe Bewertung hinter dem Namen jeder Staffel (Handy: Staffel-Reiter, TV: Titel der Folgenreihe). Abschaltbar unter Darstellung → „Bewertungen auf Covern“. Eine in Plezy+ vergebene Bewertung erscheint sofort, auch in schon geladenen Reihen.

### Sammlungen
- Jellyfin: Eine Sammlung, die aus einer Bibliothek heraus geöffnet wird („Sammlungen“ oder „Durchsuchen“), zeigt nur die Einträge dieser Bibliothek; Abspielen, Zufall und Download ebenso. Von anderswo (Suche, Startseite) geöffnet zeigt sie alle.
- Jellyfin: Der Reiter „Sammlungen“ zeigt nur Sammlungen mit mindestens einem Eintrag aus der gewählten Bibliothek. „Zur Sammlung hinzufügen“ bietet weiterhin alle an, denn Jellyfin-Sammlungen gelten bibliotheksübergreifend.

### Versionen
- Die Versionsauswahl (Wiedergabe, Download, Watch Together) zeigt statt der technischen Angaben den Versionsnamen aus dem Dateinamen: den Teil nach dem letzten „ - “ ohne Endung („Buddy Buddy (1981) - 528p.mkv“ → „528p“, auch Sprachkürzel wie „en“).
- Nur bei mehreren Versionen und nur, wenn jede Version einen eigenen, unterschiedlichen Namen ergibt; sonst bleiben die technischen Angaben. Benutzer mit eingeschränktem Zugriff bekommen von Plex keine Dateipfade und sehen ebenfalls die Technik.

### Mehrteilige Videos
- Mit Jellyfin+ laufen alle Teile eines Videos („… - pt1.mkv“, „… - pt2.mkv“) wie eines: gemeinsame Zeitleiste und Laufzeit, automatischer Wechsel zum nächsten Teil, Fortsetzen und Springen über alle Teile, Vorschaubilder je Teil. Download und externer Player nutzen ebenfalls alle Teile bzw. den passenden. Technik ist die vorhandene für Plex (`MediaPartTimeline`), die Teile liefert der Server in `MediaSources[].AdditionalParts`.
- Kapitel und überspringbare Abschnitte kommen nur aus dem ersten Teil. Ein normaler Jellyfin-Server nennt die Teile nicht, dort spielt nur der erste.

### Dateiinformationen
- Die Dateiinformationen zeigen über den Versionen die Beschriftungen des Eintrags (Plex-`Label`, bei Emby/Jellyfin `Tags`).

### Android
- App-ID `biz.kreye.plezy`, Name „Plezy+“. FileProvider- und Artwork-Provider-Authorities sind ebenfalls umbenannt, sonst scheitert die Installation neben dem Original.
- Fire TV Sticks laufen meist mit 32-Bit-System und brauchen die APK `armeabi-v7a`.

### Build
- Workflow `.github/workflows/plezy-plus.yml` baut die APKs `arm64-v8a` und `armeabi-v7a`.
- Der Build wird bei Download-Fehlern bis zu dreimal wiederholt, der Download der FFmpeg-Header (von GitHub) ebenfalls.

## APK bauen

Der Workflow startet bei jedem Push auf `plezy-plus`, oder von Hand unter *Actions → Plezy+ APK → Run workflow*. Zuerst laufen alle Unit-Tests; schlägt einer fehl, wird keine APK gebaut. Daneben prüft `analyze` Code und Formatierung wie das Original; ein Fehler dort färbt den Lauf rot, hält die APK aber nicht auf. Die „CI - Sanity Checks“ des Originals werden nicht mehr gebraucht. Danach liegt im Lauf das Artefakt `plezy-plus-apk` (ZIP mit beiden APKs).

Signiert wird mit diesen Repository-Secrets (*Settings → Secrets and variables → Actions*):

| Secret | Inhalt |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Keystore, Base64-kodiert in einer Zeile |
| `ANDROID_STORE_PASSWORD` | Keystore-Passwort |
| `ANDROID_KEY_PASSWORD` | Schlüssel-Passwort |
| `ANDROID_KEY_ALIAS` | `plezyplus` |

Ohne diese Secrets bricht der Build ab, denn eine unsignierte APK ließe sich nicht installieren. Den Keystore niemals ins Repository einchecken. Er gehört an einen sicheren Ort außerhalb davon, denn Updates müssen mit demselben Schlüssel signiert sein.

## Installation auf der Shield

Voraussetzung: *Entwickleroptionen → Netzwerk-Debugging* ist eingeschaltet.

```
adb connect <IP-der-Shield>:5555
adb shell getprop ro.product.cpu.abilist    # erste Angabe = passende APK
adb install plezy-plus-arm64-v8a.apk        # Erstinstallation
adb install -r plezy-plus-arm64-v8a.apk     # Update, Daten bleiben erhalten
```

## Auf eine neue Plezy-Version heben

```
git remote add upstream https://github.com/edde746/plezy.git   # einmalig
git fetch upstream
git checkout plezy-plus
git rebase upstream/main
git push --force-with-lease origin plezy-plus
```

Bei Konflikten betreffen sie fast immer `lib/services/plex_client.dart` (`fetchRelatedHubs`) oder `lib/screens/media_detail_screen.dart`. Nach dem Rebase die Basis-Angaben oben anpassen.
