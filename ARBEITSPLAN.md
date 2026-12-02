# Arbeitsplan: Bilder für LightBurn in SVG umwandeln

## Ziel und Stand

Eine lokal unter Windows 11 nutzbare Anwendung für die Umwandlung von JPG- und PNG-Bildern in SVG für Laserschnitt, Linien- und Flächengravur. Vectorizer.AI dient als funktionale Inspiration; seine proprietäre KI und Ergebnisqualität sind damit nicht automatisch verfügbar. Die lokale Verarbeitung bleibt das Ziel.

Stand: 2. Dezember 2026. Abgehakt bedeutet: im Quellcode vorhanden; ein Häkchen allein bescheinigt keinen abgeschlossenen Windows- oder LightBurn-Praxistest. Teilweise umgesetzte Punkte bleiben offen und nennen ihren Stand.

Windows-Builds nur auf ausdrückliche Anweisung des Nutzers erstellen; automatisierte Tests können unabhängig davon laufen.

## 1. Import und Bildvorbereitung

- [x] JPG und PNG per Dateiauswahl oder Drag-and-drop laden und das Bild anzeigen. SVG-Import ist ebenfalls vorhanden.
- [x] Drehung, Ausschnitt, Kontrast und Schwellenwert bei der automatischen Vektorisierung berücksichtigen. Graustufen- und Schwarz-Weiß-Vorschau sind vorhanden.
- [ ] Zuschneidevorschau und tatsächlichen Bildausschnitt bei unterschiedlichen Seitenverhältnissen und Drehungen abgleichen; die manuelle Zeichenansicht verwendet bislang das unveränderte Original.
- [ ] Weitere Formate wie WebP, BMP und GIF sowie Einfügen aus der Zwischenablage prüfen und bei Bedarf ergänzen.

## 2. Automatische Vektorisierung und Qualität

- [x] Dunkle Bereiche anhand eines Schwellenwerts als geschlossene Konturen erkennen und eine Vektorvorschau erzeugen. Transparenz wird auf Weiß zusammengesetzt.
- [x] Mindestfläche für kleine Konturen und eine Vereinfachung der Linien einstellen; Standardwerte verändern das Ergebnis nicht.
- [ ] Glatte Kurven und sauber erhaltene Ecken statt ausschließlich gerader, vereinfachter Pixelkonturen erzeugen; Qualitäts- und Detailgrad einstellbar machen. Teilstand: VTracer 1.0.0 passt Bézierkurven mit einstellbarer Toleranz an. Tests decken Rechteck, Ring, Insel, getrennte Bereiche, einen engen Abstand, Maße und SVG-Export ab. Die Prüfung auf Kurvenüberschneidungen ist näherungsweise implementiert. Tests mit echten Vorlagen und in LightBurn sowie eine Fehlergrenze gegenüber dem Originalbild stehen noch aus.
- [x] Innenkonturen als Aussparungen den umschließenden Flächen zuordnen; Vorschau und SVG erhalten Löcher und eingeschlossene Inseln. SVG-Füllregeln bleiben auch beim erneuten Import erhalten. Mindestfläche bezieht sich auf die gefüllte Fläche; kleine Löcher bleiben erhalten.
- [ ] Topologieerhaltende Vereinfachung für Motive mit Aussparungen nachweisen. Der Pixelmodus setzt sie bei solchen Motiven aus; der Kurvenmodus verarbeitet Aussparungen, benötigt aber weitere geometrische Prüfungen.
- [ ] Vereinfachung auf Selbstüberschneidungen, verlorene Details und veränderte Aussparungen prüfen; bei problematischer Geometrie warnen.
- [ ] Die Bildauflösung und Verarbeitung großer Bilder verbessern. Aktuell wird die längste Seite für die Konturerkennung auf höchstens 800 Bildpunkte reduziert.
- [ ] Optional Mittellinien für Zeichnungen untersuchen: Die bestehende Erkennung erzeugt Umrisse. Auch Vectorizer.AI dokumentiert derzeit keine Mittellinien-Vektorisierung.

## 3. Farben, Hintergrund und Bereiche

- [x] Mehrfarbige Bilder mit VTracer in geschlossene Farbbereiche aufteilen; automatische Farbzahl von 2 bis 16 oder eine feste Palette aus 2 bis 16 Hexfarben einstellen. Die Vorschau zeigt Ursprungsfarben; beim Export werden die LightBurn-Bearbeitungsfarben verwendet.
- [x] KI-Freistellung für Fotos: U²-NetP wird lokal ausgeführt; Motivgrenze, Vorschau und Vektorisierung der Maske oder der Farben sind implementiert. Der Nutzer hat den Praxistest bestätigt; feine Haare und transparente Gegenstände bleiben eine Einschränkung.
- [x] Freistellung manuell nachbearbeiten: kreisförmige Auswahl mit einstellbarer Farbabweichung, Entfernen, Wiederherstellen, Zoom und Rückgängig sind implementiert. Der Nutzer hat den Praxistest bestätigt.
- [ ] Farbvektorisierung mit echten Vorlagen und in LightBurn prüfen, insbesondere gemeinsame Grenzen, Transparenz und kleine Details. Ohne Freistellung wird Transparenz auf Weiß zusammengesetzt; mit Freistellung bleiben entfernte Bereiche ausgespart. Die längste Seite wird auf 800 Bildpunkte begrenzt.
- [x] Für Schwarz-Weiß-Motive hellen oder dunklen Hintergrund anhand der Mehrheit am Rand des gewählten Ausschnitts vorschlagen und manuell umstellen. Transparente Pixel bleiben ausgeschlossen.
- [x] Geschlossene erkannte Motivbereiche in der Vorschau auswählen und über „Zuweisen → Ignorieren“ vom Export ausschließen; eine erneute Zuweisung nimmt den Ausschluss zurück.
- [ ] Automatisch erkannte Hintergrundbereiche einzeln wiederherstellen und ganze Farben entfernen oder behalten. Aktuell werden alle Pixel der gewählten Hintergrundhelligkeit ausgeschlossen; die Regel erkennt keine semantischen Bildinhalte und kann bei randfüllenden Motiven falsch liegen.
- [ ] Bereiche in der Vorschau auswählen, entfernen, zusammenführen und umfärben; benachbarte Flächen an gemeinsamen Grenzen ohne Lücken oder Überschneidungen erzeugen. Teilstand: Bei importierten SVGs lassen sich sicher trennbare Teilbereiche von zusammengesetzten Pfaden auswählen, entfernen und wiederherstellen. Der Hintergrund von waschi1.svg wurde dabei geprüft. Komplexe Pfade über 200.000 Zeichen sowie nicht sicher trennbare Überlappungen werden derzeit abgelehnt; ein Hintergrund-Geometrieprozess und breitere Praxistests stehen aus.
- [ ] Transparente und halbtransparente Bildbereiche bei der Farbverarbeitung geeignet behandeln.

## 4. Manuelles Nachzeichnen und Ebenen

- [x] Auf dem Originalbild Punkte setzen und offene oder geschlossene Pfade aus geraden Linien erstellen; letzten Punkt zurücknehmen oder aktuellen Pfad verwerfen.
- [x] Zeichenebenen hinzufügen, auswählen und ein- oder ausblenden; pro Ebene eine Bearbeitungsart festlegen und sichtbare Pfade übernehmen.
- [x] Punkte einzeln setzen oder Freihand mit feiner Bewegungsabtastung zeichnen; optional auf kontrastreiche Kanten des Originalbildes innerhalb eines einstellbaren Radius einrasten.
- [ ] Konturhilfe mit echten Vorlagen und Stift-/Mauseingabe praktisch prüfen und bei Bedarf um Zoom und eine Vorschau des Kantenwegs ergänzen. Im Punktmodus verbindet sie Anker entlang zusammenhängender Farb- oder Helligkeitskanten; im Freihandmodus rasten die einzelnen Abtastpunkte lokal ein. Radius und Kantenempfindlichkeit sind einstellbar; ein Marker zeigt die gefundene Kante vor dem Zeichnen an.
- [ ] Vorhandene Punkte und Pfade auswählen, verschieben und löschen; Kurven und Griffe für manuelle Pfade ergänzen.
- [ ] Ebenen umbenennen, löschen und sortieren sowie nach der Übernahme weiterbearbeiten. Aktuell sind sie nur während des Nachzeichnens vorhanden; SVG-Pfade werden einzeln ausgegeben.
- [ ] Automatische Vektorisierung und manuelle Pfade in einer gemeinsamen, erneut bearbeitbaren Ansicht kombinieren.

## 5. LightBurn, Größe und Vorschau

- [x] Einzelne oder mehrere Konturen für Schnitt, Liniengravur, Flächengravur oder Ausschluss zuweisen.
- [ ] Konturansicht nach Vorbild von Vectorizer.AI: Einblendung der Vektorpfade über dem passend gedrehten und zugeschnittenen Bild sowie Zoom sind implementiert; Ausrichtung und Darstellung sind automatisiert geprüft. Praktische Prüfung mit echten Bildern und unter Windows steht aus. Die Bilddarstellung nutzt dieselbe reduzierte Auflösung wie die Vektorisierung.
- [ ] Für den Linienexport prüfen, wie gemeinsame Grenzen benachbarter Farbflächen zuverlässig nur einmal ausgegeben werden können. Der bisherige Export schreibt die Konturen der einzelnen Objekte und garantiert keine gemeinsam modellierten Grenzen.
- [x] C02-Rot für Schnitt, C01-Blau für Liniengravur und C00-Schwarz für Flächengravur im SVG verwenden. Den Bearbeitungsmodus in LightBurn separat einstellen.
- [x] Motivbreite oder -höhe in Millimetern proportional kalibrieren; beim Bild wird zunächst eine Zeichenflächenbreite von 100 mm angenommen.
- [ ] Original und Ergebnis gleichzeitig oder synchron vergleichbar anzeigen; Zoom und Verschieben für Detailkontrolle ergänzen.
- [ ] Auswahl offener Pfade direkt auf der Vorschau sowie eine klare Unterscheidung zwischen Zeichenflächen- und Motivmaßen ergänzen. Geschlossene Bereiche lassen sich bereits anklicken.
- [ ] Motivgrenzen bei Bézierkurven genauer bestimmen und Kalibrierung anhand solcher Grenzen verlässlich machen.

## 6. Export und geometrische Prüfung

- [x] SVG mit Linien beziehungsweise Flächen in den zugewiesenen Farben exportieren; offene Pfade für Flächengravur blockieren und bekannte Importhinweise vor dem Export anzeigen.
- [ ] Offene Konturen und problematische Geometrie vollständig prüfen, insbesondere Selbstüberschneidungen, doppelte Linien, Aussparungen und Überlappungen.
- [x] Vor dem Export gerade Linien auf Selbstüberschneidungen, Kreuzungen zwischen Objekten, doppelte/teilweise überlappende Strecken und Null-Längen prüfen; betroffene Objekte im Exportdialog nennen. Ignorierte Objekte werden nicht geprüft, ein leerer Export wird verhindert.
- [ ] Die Prüfung für vollständig ineinanderliegende Flächen und komplexe Berührungen erweitern. Kurven werden näherungsweise mit 0,01 mm Toleranz geprüft; sehr enge Abstände und Tangenten sind nicht zuverlässig. Die Prüfung begrenzt sich auf 250.000 Segmentvergleiche und höchstens 10.000 Teilstücke je Objekt; Grenzen werden gemeldet. Gemeinsame Endpunkte allein gelten nicht als Fehler.
- [ ] Exportierte Maße, Formen und Farbzuordnung anhand echter Dateien in LightBurn prüfen und dokumentieren.
- [ ] DXF als ergänzendes Format für Laser und CNC hinsichtlich Bedarf und Kurvenkompatibilität prüfen; weitere Formate wie PDF und EPS nur bei passendem Bedarf vorsehen.

## 7. Tests und Windows-Bereitstellung

- [x] Automatisierte Grundtests für SVG-Verarbeitung, Konturerkennung, Drehung, Transparenz, kleine Konturen und Vereinfachung sind vorhanden.
- [ ] Mit echten JPG- und PNG-Vorlagen testen: Logos, Zeichnungen, Fotos, transparente Bilder und Motive mit Löchern; Ergebnisse visuell und in LightBurn vergleichen.
- [ ] Manuelles Nachzeichnen, Ebenen, Dateiauswahl und Drag-and-drop interaktiv unter Windows testen; geeignete Oberflächen- und Regressionstests ergänzen.
- [ ] Windows-Release-Build erstellen und auf einem Zielsystem prüfen; Bedienung und bekannte Grenzen vollständig dokumentieren.
- [ ] Alle sichtbaren deutschen Texte und die Dokumentation auf korrekte Umlaute und Sonderzeichen prüfen; vorhandene Kodierungsfehler beheben.
- [ ] Analysehinweise und Plugin-Warnungen prüfen und bereinigen.

## Priorisierte Umsetzung nach Schwierigkeit und Umfang

Die folgenden Arbeitspakete bestimmen die Reihenfolge; die fachlichen Checklisten oben behalten ihren Status. Schwierigkeit beschreibt die technische Komplexität, Umfang die erwartete Menge an Implementierung und Prüfung. Die Einstufungen sind relative Planungsschätzungen, keine Zeitversprechen. Hohe Fehlerfolgen und Abhängigkeiten gehen vor neuen Komfortfunktionen.

| Rang | Arbeitspaket und Bezug | Schwierigkeit | Umfang | Voraussetzung und Abschlusskriterium |
|---|---|---|---|---|
| P0.1 | Aussparungen und Füllregeln korrigieren (§2, §6) | Hoch | Mittel | Außenkonturen, Löcher und eingeschlossene Inseln zuordnen; Vorschau und SVG stimmen bei verschachtelten Testmotiven überein. Auch Mindestfläche und Vereinfachung prüfen. |
| P0.2 | Geometrieprüfung absichern (§2, §6) | Hoch | Groß | Auf P0.1 aufbauen; Selbstüberschneidungen, doppelte Linien und ungültige Flächen erkennen. Fehlerfälle werden verhindert oder verständlich gemeldet. |
| P0.3 | Bildausschnitt, Drehung und Maße konsistent machen (§1, §5) | Mittel | Mittel | Gemeinsame Koordinaten für Verarbeitung und Vorschau; bekannte Testmaße und Ausschnitte stimmen im Export. |
| P0.4 | Echten Import–Export-Ablauf prüfen (§6, §7) | Mittel | Mittel | Nach P0.1 und P0.3 mit Logos, Löchern und transparenten Vorlagen unter Windows und in LightBurn prüfen. Reale Fehler fließen sofort zurück. |
| P1.1 | Originalvergleich, Zoom und Verschieben (§5) | Mittel | Mittel | P0.3; Original und Ergebnis bleiben beim Vergleich räumlich ausgerichtet. |
| P1.2 | Kurvenanpassung, Ecken und genaue Motivgrenzen (§2, §5) | Sehr hoch | Groß | P0.1–P0.3; einstellbare Genauigkeit mit Regressionstests, korrekten Aussparungen und verlässlicher Kalibrierung. |
| P1.3 | Größere Bilder verarbeiten (§2) | Hoch | Groß | Qualität aus P1.2 bewahren; Speicherbedarf, Laufzeit und Bedienbarkeit mit großen Dateien messen. |
| P2.1 | Gemeinsames bearbeitbares Dokument und Ebenen (§4) | Hoch | Groß | Bild, automatische Konturen und manuelle Pfade zusammenhalten; Ebenen nach Übernahme weiterbearbeiten, umbenennen, sortieren und löschen. |
| P2.2 | Direktauswahl und Pfadbearbeitung (§4, §5) | Hoch | Groß | P1.1 und P2.1; Punkte und Pfade auswählen, verschieben und löschen, anschließend Kurvengriffe ergänzen. |
| P3.1 | Farbsegmentierung, Palette und Transparenz (§3) | Sehr hoch | Sehr groß | Grundfunktion mit automatischer oder fester Palette implementiert. Gemeinsame Grenzen, Transparenz und komplexe echte Vorlagen weiter prüfen. |
| P3.2 | Hintergrund und Bereiche bearbeiten (§3) | Hoch | Groß | P3.1 und P2.2; Bereiche/Farben entfernen, behalten, umfärben und zusammenführen, ohne Nachbarflächen zu beschädigen. |
| P4.1 | Zusätzliche Eingabeformate und Zwischenablage (§1) | Niedrig–mittel | Klein–mittel | Kernablauf stabil; jedes ergänzte Format mit echten Beispielen prüfen. |
| P4.2 | DXF, gegebenenfalls PDF/EPS (§6) | Hoch | Groß | Erst bei konkretem Bedarf; Maße und unterstützte Kurven im Zielprogramm nachweisen. |
| P4.3 | Mittellinien-Vektorisierung untersuchen (§2) | Sehr hoch | Offen / Forschung | Separaten Prototyp mit dünnen Linien, Verzweigungen und variierenden Strichbreiten bewerten, bevor Integration zugesagt wird. |

Begleitend ab P0: Kodierungsfehler und Dokumentation korrigieren (niedrige Schwierigkeit, kleiner Umfang), Analyse- und Plugin-Warnungen prüfen (mittlere Schwierigkeit, kleiner bis mittlerer Umfang) und passende Regressionstests ergänzen. Release-Build und vollständige Bedienprüfung sind ein eigener Abschluss vor jeder Veröffentlichung; P3/P4 müssen dafür nicht zwingend fertig sein.

P0.1 ist im Code umgesetzt und automatisiert geprüft: Ring, eingeschlossene Insel, Mindestflächenfilter sowie sämtliche 512 Schwarz-Weiß-Muster eines 3×3-Rasters einschließlich SVG-Export und erneutem Import. Ein Praxistest in LightBurn bleibt offen. Nächster konkreter Schritt: P0.2 (geometrische Prüfung); die Vereinfachung von Motiven mit Löchern bleibt bis zu einer zuverlässigen Prüfung ausgesetzt.

## Modellempfehlung für die Entwicklung

Empfehlung bei Fokus auf Qualität und möglichst wenig Nacharbeit: **GPT-6.2 Astra** für die schwierige Geometrie, Kurvenanpassung, Dokumentarchitektur und Farbsegmentierung. Für dieses Projekt würde ich diese Arbeitspakete mit hoher Reasoning-Einstellung bearbeiten. Das ist eine auf die Aufgaben abgeleitete Empfehlung, kein gemessener Modellvergleich an diesem Projekt.

Für ein ausgewogenes Verhältnis von Aufwand und Ergebnis: **GPT-6.2 Sol** für Oberflächen, Import, Tests und normale Fehlerkorrekturen; mittlere Reasoning-Einstellung als Ausgangspunkt. **GPT-6 Luna** eignet sich für klar begrenzte Text- und Dokumentationskorrekturen. **GPT-6.1 Terra** ist eine ergänzende Wahl für visuelle Prüfungen und Bedienung der Windows-Anwendung.

Wenn nur ein Modell für das gesamte Projekt gewählt werden soll: GPT-6.2 Astra, da die anspruchsvollsten offenen Aufgaben geometrische Korrektheit und Architektur betreffen. Die Empfehlung betrifft den Entwicklungsassistenten, nicht eine KI-Komponente in der lokalen Anwendung. Die Verfügbarkeit im konkreten Modellmenü ist nicht geprüft; ein Modellwechsel wurde nicht vorgenommen.

Quelle, geprüft am 2. Dezember 2026: [OpenAI – Model selection](https://developers.openai.com/api/docs/guides/model-selection). Die Dokumentation empfiehlt Astra für komplexe Projekte, Sol als allgemeinen Codex-Einstieg, Luna für kleine wiederholbare Aufgaben und Terra für visuelles Arbeiten.

## Quellen und Einordnung

- [Vectorizer.AI – Funktionen und Arbeitsablauf](https://vectorizer.ai/): unter anderem Form- und Kurvenanpassung, Ecken, Hintergrund, Bereiche, Palette und Vergleichsvorschau.
- [Vectorizer.AI – Ausgabeoptionen](https://vectorizer.ai/api/outputOptions): Aussparungen, Zeichenreihenfolge, Kurventypen und die dokumentierte Einschränkung bei Mittellinien.
- [Vectorizer.AI – technische Einordnung](https://vectorizer.ai/about): proprietäre Deep-Learning-Modelle und geometrisches Modell. Eine vergleichbare KI-Qualität erfordert gesonderte Forschung und ist kein bereits zugesagtes Ergebnis.
