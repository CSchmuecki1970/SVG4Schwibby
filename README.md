# SVG → LightBurn

Flutter-Anwendung zur lokalen Vorbereitung von SVG-Dateien unter Windows 11.

## Starten

Flutter und die Windows-Desktop-Buildwerkzeuge müssen installiert sein:

```powershell
flutter pub get
flutter run -d windows
```

Für eine ausführbare Release-Version `flutter build windows --release` ausführen und den gesamten Ordner `build/windows/x64/runner/Release` zusammenhalten.

## Bedienung

SVG über die Schaltfläche oder per Drag-and-drop öffnen. Rechts lassen sich Objekte markieren und einzeln, gemeinsam oder über ihr Farbmenü nach ursprünglicher SVG-Farbe zuweisen. Die Kalibrierung bezieht sich auf die Motivbreite bzw. -höhe und skaliert proportional. Bei 72/96 DPI wird die Datei neu importiert; vorhandene Zuweisungen gehen dabei verloren. Breite und gestrichelte Konturen erfordern für Linienbearbeitung die explizite Bestätigung der Mittellinie im Objektmenü. Offene Konturen können nicht als Flächengravur exportiert werden. Importhinweise vor dem Export prüfen. In LightBurn die Modi für C02/C01 auf Line und C00 auf Fill einstellen; die SVG-Farbe selbst speichert keinen LightBurn-Modus.

## Grenzen

Für Farbvorlagen in der Bildvorbereitung „Mehrfarbig vektorisieren“ einschalten. Die automatische Farbzahl lässt sich von 2 bis 16 wählen. Alternativ eine feste Palette mit 2 bis 16 Hexfarben wie `#FF0000, #0000FF, #FFFFFF` eingeben; dann bestimmt die Palette die Farben. Nach dem Vektorisieren zeigt die Vorschau die erkannten Farben und kann auf Bearbeitungsfarben umgeschaltet werden. Mit dem Objektmenü lassen sich alle Bereiche einer Ursprungsfarbe gemeinsam zuweisen oder ignorieren. Der SVG-Export verwendet die LightBurn-Farben für Schnitt und Gravur; er ist kein farbgetreuer Grafikexport. Transparente Bereiche werden im Farbmodus auf Weiß zusammengesetzt. Die Schwarz-Weiß-Hintergrunderkennung und der Schwellenwert gelten nur im Schwarz-Weiß-Modus.

Die Option „Kurven anpassen“ verwendet VTracer 1.0.0 lokal zur Anpassung von Bézierkurven. Die Kurventoleranz steuert die Vereinfachung in Pixeln des vorbereiteten Bildes; höhere Werte können Details verändern. Das Ergebnis muss anhand der Vorlage überprüft werden. Die ausführbare Komponente wird mit dem Windows-x64-Build mitgeliefert und benötigt keine Netzwerkverbindung. Bei ausgeschalteter Option wird die bisherige Pixelkontur verwendet. Die Geometrieprüfung untersucht Bézierkurven näherungsweise und nennt ihre Grenzen im Exporthinweis.

VTracer stammt von [visioncortex/vtracer](https://github.com/visioncortex/vtracer), Version 1.0.0, und steht unter der MIT-Lizenz; der Lizenztext liegt in `windows/VTRACER_LICENSE.txt`. Das mitgelieferte Windows-x64-Programm stammt aus dem offiziellen Release-Archiv `vtracer-x86_64-pc-windows-msvc.zip` (SHA-256 `3aa7a15f816c75d551915c743c01a5b44f042c632a193dd1b2738def5cff2008`); die enthaltene EXE hat SHA-256 `e74b067c89dbd619d6611236f59ee771fc2ebb643dd98b479b4d65801bfce56b`. Ein Wechsel der Version erfordert erneute Funktions- und Exporttests.

In der Bildvorbereitung schlägt „Hintergrund → Automatisch“ anhand der Mehrheit am Rand des gewählten Ausschnitts einen hellen oder dunklen Hintergrund vor. Alternativ lässt sich die Helligkeit manuell wählen. Das Ergebnis nennt den verwendeten Vorschlag; zum Ändern das Bild erneut öffnen und vektorisieren. Die Vorschau der Bildvorbereitung zeigt das Schwellenbild, nicht die endgültig ausgewählten Bereiche. Der Ansatz unterscheidet zwei Helligkeitsklassen und kann bei Motiven am Bildrand falsch liegen. Transparente Pixel werden ausgeschlossen. In der Ergebnisvorschau lassen sich geschlossene Bereiche anklicken, über „Zuweisen → Ignorieren“ ausschließen und über ihr Objektmenü wieder einer Bearbeitung zuweisen. Ganze Farben und entfernte Hintergrundbereiche lassen sich noch nicht separat bearbeiten.

Vor dem Export werden gerade Linien auf Kreuzungen, doppelte oder teilweise überlappende Strecken und Null-Längen geprüft. Bézierkurven werden näherungsweise mit 0,01 mm Toleranz in Teilstücke zerlegt und mitgeprüft. Sehr knappe Abstände und Berührungen können dabei übersehen werden; vollständig ineinanderliegende Flächen sind ebenfalls noch nicht vollständig geprüft. Die Hinweise nennen betroffene Objekte; der Export kann nach Prüfung bestätigt werden. Bei mehr als 250.000 Segmentvergleichen oder 10.000 Teilstücken je Objekt wird die Begrenzung gemeldet. Ausgeschlossene Objekte werden nicht geprüft; ohne ausgewählte Exportobjekte wird nicht gespeichert.

Der Pixelmodus fasst Außenkontur und Aussparungen zu einer Fläche zusammen. Eingeschlossene dunkle Inseln bleiben eigene Flächen. Der Regler „Mindestfläche“ entfernt in beiden Schwarz-Weiß-Modi getrennte Motivflächen unter der angegebenen Zahl von Pixeln im vorbereiteten Bild; Löcher bleiben erhalten. Im Kurvenmodus erfolgt diese Filterung vor der Kurvenanpassung. Im Farbmodus steuert „Farbfilter“ die VTracer-Farbsegmentierung und kann kleine Farbbereiche zusammenführen. Diese Einstellungen wirken erst beim Vektorisieren, nicht auf die Bildvorschau. Bei Motiven mit Aussparungen wird die Vereinfachung im Pixelmodus vorerst ausgesetzt; ein Hinweis erscheint im Ergebnis. Die SVG-Füllregel wird beim Export und erneutem Import erhalten. Diese Fälle sind automatisiert geprüft, die Prüfung in LightBurn steht noch aus.

Dies ist ein erster funktionsfähiger Stand, kein vollständiger SVG-Renderer. CSS-Stylesheets, Clipping, Masken, Text, Rasterbilder und externe Referenzen werden nicht aufgelöst. Gemeldet wird, was der Import erkennt. Verschachtelte SVG-Viewports, Prozentwerte, Filter, Transparenz, Strichkontur-Umrisse und das automatische Schließen offener Flächen werden nicht vollständig unterstützt. SVG-Bögen werden in kubische Bézierkurven angenähert; ein frei einstellbarer Fehlergrenzwert ist noch nicht implementiert. Die Motivgrenzen basieren auf Flutter-Pfadgrenzen und können bei Bézierkurven Kontrollpunkte einschließen; Kalibrierung anhand solcher Grenzen ist daher nicht zuverlässig. Die Interpretation komplexer Füllregeln und überlappender Konturen in LightBurn prüfen. Exportierte Dateien vor der Maschinenbearbeitung in LightBurn auf Maße und Geometrie kontrollieren.


## Manuell nachzeichnen

In der Zeichenansicht stehen „Punkte“ und „Freihand“ zur Auswahl. Freihand und „An Bildkontur anlegen“ sind zunächst aktiv. Bei Freihand die Maustaste gedrückt halten und ziehen; Bewegungen werden etwa alle zwei Bildschirmpixel abgetastet. Ein grüner Kreis zeigt vor dem Zeichnen die erkannte Kante; ein grauer Kreis bedeutet, dass im Suchradius keine passende Kante gefunden wurde. Suchradius und Kantenkontrast lassen sich einstellen. Ohne passende Kante bleiben Punkte an der gezeichneten Stelle. Die Kanten werden aus dem Originalbild anhand von Farb- und Helligkeitsunterschieden ermittelt; schwache Übergänge können übersehen und nahe beieinanderliegende Kanten verwechselt werden. Der Pfad kann offen oder geschlossen abgeschlossen und anschließend exportiert werden.

Mit aktiver Konturhilfe werden zwei angeklickte Stellen über einen zusammenhängenden Bildkantenweg verbunden. Das funktioniert im Modus „Punkte“ und beim einzelnen Klicken im Freihandmodus. Bei mehreren Wegen wird der kürzeste gefundene gewählt; zusätzliche Punkte helfen bei Verzweigungen. Wird keine Verbindung gefunden, erscheint ein Hinweis und es wird kein gerader Ersatz gezeichnet. Ohne Konturhilfe werden die Punkte direkt verbunden.

Nach dem Bildimport „Manuell nachzeichnen“ öffnen. Eine Ebene auswählen und auf dem Originalbild zeichnen. Den Pfad offen oder geschlossen abschließen; weitere Ebenen lassen sich hinzufügen und einer Bearbeitungsart zuweisen. „Pfade übernehmen“ öffnet die SVG-Vorschau und den Export. Ausgeblendete Ebenen werden nicht übernommen. Die Ebenen dienen der Organisation beim Zeichnen; im SVG werden die Pfade einzeln ausgegeben. Die Bildvorbereitung wird beim manuellen Nachzeichnen nicht angewandt.
