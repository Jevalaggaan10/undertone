import Foundation

/// German words that people living in Germany use in the middle of English sentences. Written for Undertone.
///
/// A word is only typed when the speech model finds it in the sound, so the list can be generous. Words that
/// are spelled the same in English are left out.
enum GermanWords {
    static let all: [String] = list.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

    private static let list = """
    Anmeldung, Abmeldung, Ummeldung, Bürgeramt, Bürgerbüro, Rathaus, Ausländerbehörde, Einwohnermeldeamt, Standesamt, Finanzamt, Jobcenter
    Arbeitsagentur, Bundesagentur, Jugendamt, Ordnungsamt, Zollamt, Behörde, Aufenthaltstitel, Aufenthaltserlaubnis, Niederlassungserlaubnis
    Fiktionsbescheinigung, Verpflichtungserklärung, Einbürgerung, Personalausweis, Reisepass, Führerschein, Führungszeugnis, Geburtsurkunde
    Meldebescheinigung, Bescheinigung, Bescheid, Antrag, Formular, Unterlagen, Unterschrift, Termin, Terminvereinbarung, Wartenummer, Frist
    Steuererklärung, Steuernummer, Steuerbescheid, Steuerberater, Lohnsteuer, Einkommensteuer, Mehrwertsteuer, Umsatzsteuer, Kirchensteuer
    Rundfunkbeitrag, Kindergeld, Elterngeld, Wohngeld, Bürgergeld, Arbeitslosengeld, Widerspruch, Genehmigung, Vollmacht, Beglaubigung
    Krankenkasse, Krankenversicherung, Krankenhaus, Krankmeldung, Krankschreibung, Gesundheitskarte, Hausarzt, Zahnarzt, Frauenarzt, Hautarzt
    Augenarzt, Facharzt, Überweisung, Rezept, Apotheke, Notaufnahme, Notdienst, Impfung, Sprechstunde, Haftpflichtversicherung, Versicherung
    Hausratversicherung, Rentenversicherung, Sozialversicherung, Sozialversicherungsnummer, Pflegeversicherung, Rente
    Wohnung, Wohngemeinschaft, Wohnheim, Studentenwohnheim, Mietvertrag, Untermietvertrag, Untermiete, Miete, Kaltmiete, Warmmiete, Nebenkosten
    Nebenkostenabrechnung, Kaution, Vermieter, Mieter, Hausverwaltung, Hausmeister, Hausordnung, Kündigung, Kündigungsfrist, Einzug, Auszug, Umzug
    Übergabe, Übergabeprotokoll, Wohnungsgeberbestätigung, Besichtigung, Wohnungsbesichtigung, Einbauküche, Keller, Dachboden, Balkon, Treppenhaus
    Schlüssel, Klingel, Briefkasten, Heizung, Strom, Stromanbieter, Stromvertrag, Zähler, Zählerstand, Waschmaschine, Waschküche, Schufa, Nachmieter
    Mülltonne, Mülltrennung, Restmüll, Biomüll, Altpapier, Gelber Sack, Altglas, Pfand, Pfandflasche, Sperrmüll, Wertstoffhof, Ruhezeit, Nachbar
    Universität, Hochschule, Fachhochschule, Studium, Studiengang, Studienbescheinigung, Studierendenausweis, Studentenausweis, Studentenwerk, Studienkolleg
    Immatrikulation, Immatrikulationsbescheinigung, Exmatrikulation, Rückmeldung, Semesterbeitrag, Semesterticket, Semesterferien, Wintersemester
    Sommersemester, Vorlesung, Vorlesungsverzeichnis, Übung, Übungsblatt, Hausaufgabe, Hausarbeit, Klausur, Klausurphase, Nachklausur, Prüfung
    Prüfungsamt, Prüfungsordnung, Prüfungsanmeldung, Abschlussarbeit, Bachelorarbeit, Masterarbeit, Doktorarbeit, Zeugnis, Notenspiegel, Leistungspunkte
    Modulhandbuch, Pflichtmodul, Wahlpflicht, Bibliothek, Mensa, Hörsaal, Seminararbeit, Lehrstuhl, Fachschaft, Dozent, Betreuer, Studienberatung
    Sekretariat, Nebenfach, Hauptfach, Auslandssemester, Stipendium, Bafög, Sprachkurs, Deutschkurs, Sprachschule, Volkshochschule, Gymnasium, Abitur
    Grundschule, Kindergarten, Ausbildung, Ausbildungsplatz, Berufsschule, Abendschule
    Werkstudent, Werkstudentin, Praktikum, Praktikant, Pflichtpraktikum, Bewerbung, Bewerbungsgespräch, Bewerbungsunterlagen, Lebenslauf, Anschreiben
    Motivationsschreiben, Arbeitsvertrag, Arbeitgeber, Arbeitszeugnis, Arbeitserlaubnis, Probezeit, Gehalt, Gehaltsabrechnung, Lohnabrechnung, Überstunden
    Urlaub, Urlaubstage, Urlaubsantrag, Feierabend, Feiertag, Brückentag, Betriebsrat, Teilzeit, Vollzeit, Nebenjob, Aushilfe, Zeitarbeit, Mittagspause
    Vorstellungsgespräch, Stellenanzeige, Kollege, Kollegin, Mitarbeiter, Geschäftsführer, Abteilung, Mindestlohn, Elternzeit, Selbstständig, Gewerbe
    Gewerbeanmeldung, Gewerbeschein, Kleinunternehmer, Rechnung, Rechnungsnummer, Mahnung, Überweisungsträger, Lastschrift, Dauerauftrag, Kontoauszug
    Girokonto, Sparkonto, Sparkasse, Volksbank, Konto, Kontonummer, Geldautomat, Bargeld, Quittung, Kassenbon, Kassenzettel, Rückerstattung, Gutschein
    Rabatt, Angebot, Vertrag, Vertragsverlängerung, Laufzeit, Bestellung, Lieferung, Gutschrift, Verwendungszweck, Betrag, Gebühr, Bußgeld, Strafzettel
    Hauptbahnhof, Bahnhof, Bahnsteig, Gleis, Straßenbahn, Fahrkarte, Fahrkartenautomat, Fahrplan, Fahrschein, Fahrscheinkontrolle, Schwarzfahren
    Deutschlandticket, Deutsche Bahn, Bahncard, Verspätung, Schienenersatzverkehr, Haltestelle, Bushaltestelle, Umsteigen, Ausgang, Eingang, Notausgang
    Autobahn, Landstraße, Baustelle, Umleitung, Kreuzung, Ampel, Parkplatz, Parkhaus, Parkscheibe, Tankstelle, Fahrrad, Fahrradweg, Fahrschule, Fahrprüfung
    Flughafen, Mitfahrgelegenheit, Innenstadt, Altstadt, Stadtmitte, Marktplatz, Fußgängerzone, Schloss, Kirche, Straße, Stau, Fernbus
    Supermarkt, Bäckerei, Metzgerei, Getränkemarkt, Drogerie, Baumarkt, Flohmarkt, Wochenmarkt, Weihnachtsmarkt, Einkaufswagen, Öffnungszeiten, Kasse
    Brötchen, Vollkornbrot, Brezel, Butterbrezel, Laugenstange, Bratwurst, Currywurst, Leberkäse, Schnitzel, Maultaschen, Spätzle, Käsespätzle, Knödel
    Kartoffelsalat, Bratkartoffeln, Sauerkraut, Sauerbraten, Rouladen, Spargel, Quark, Frischkäse, Schmand, Schlagsahne, Apfelschorle, Apfelstrudel
    Kaffee und Kuchen, Käsekuchen, Streuselkuchen, Lebkuchen, Glühwein, Feuerzangenbowle, Weißbier, Hefeweizen, Sprudel, Leitungswasser, Mineralwasser
    Frühstück, Mittagessen, Abendessen, Abendbrot, Speisekarte, Trinkgeld, Biergarten, Kneipe, Stammtisch, Imbiss, Eiscafé, Grillen, Döner
    Oktoberfest, Karneval, Fasching, Silvester, Weihnachten, Ostern, Geburtstag, Sommerfest, Volksfest, Kirmes, Weihnachtsfeier, Wochenende, Spieleabend
    Montag, Dienstag, Mittwoch, Donnerstag, Freitag, Samstag, Sonntag, Januar, Februar, März, Juni, Juli, Oktober, Dezember
    Paket, Paketstation, Packstation, Briefmarke, Briefumschlag, Einschreiben, Postbote, Postleitzahl, Absender, Empfänger, Abholschein, Sendungsnummer
    Polizei, Feuerwehr, Krankenwagen, Anzeige, Rechtsanwalt, Anwalt, Gericht, Gesetz, Vorschrift, Datenschutz, Datenschutzerklärung, Impressum, Verein
    Vereinsmitglied, Mitgliedschaft, Schwimmbad, Freibad, Spielplatz, Wanderung, Wanderweg, Jugendherberge, Ferienwohnung, Ferien, Heimat, Heimweh
    Fernweh, Gemütlichkeit, gemütlich, Schadenfreude, Weltschmerz, Zeitgeist, Fingerspitzengefühl, Torschlusspanik, Kummerspeck, Verschlimmbesserung
    Freundin, Mitbewohner, Mitbewohnerin, Nachbarin, Schwiegermutter, Schwiegereltern, Großeltern, Geschwister, Familie, Hochzeit, Verlobung
    Entschuldigung, Vielen Dank, Danke schön, Bitte schön, Guten Morgen, Guten Tag, Guten Abend, Gute Nacht, Gute Besserung, Schönen Tag, Schönen Abend
    Schönes Wochenende, Auf Wiedersehen, Herzlichen Glückwunsch, Alles Gute, Viel Erfolg, Viel Spaß, Viel Glück, Guten Appetit, Prost, Tschüss, Servus
    Moin, Mahlzeit, Willkommen, Sehr geehrte Damen und Herren, Mit freundlichen Grüßen, Liebe Grüße, Viele Grüße, Beste Grüße
    alles gut, alles klar, kein Problem, keine Ahnung, das ist mir egal, das macht nichts, ist mir egal, geht nicht, es geht, passt schon, na ja, stimmt
    genau, natürlich, vielleicht, wahrscheinlich, eigentlich, übrigens, trotzdem, deswegen, sowieso, unbedingt, endlich, leider, hoffentlich, jedenfalls
    beziehungsweise, zum Beispiel, auf jeden Fall, auf keinen Fall, ich weiß nicht, ich verstehe nicht, wie bitte, was ist das, wie geht's, wie geht es dir
    mir geht es gut, ich habe keine Zeit, ich komme gleich, bis später, bis morgen, bis bald, bis gleich, so ein Mist, verboten, kaputt, wunderbar, ausgezeichnet
    selbstverständlich, richtig, falsch, wichtig, schwierig, langweilig, anstrengend, umsonst, kostenlos, pünktlich, geschlossen, geöffnet
    Deutschland, Österreich, Schweiz, Saarland, Saarbrücken, Universität des Saarlandes, Rheinland-Pfalz, Nordrhein-Westfalen, Baden-Württemberg, Bayern
    Hessen, Sachsen, Thüringen, Niedersachsen, Schleswig-Holstein, Brandenburg, München, Nürnberg, Köln, Düsseldorf, Stuttgart, Karlsruhe, Mannheim
    Heidelberg, Kaiserslautern, Freiburg, Tübingen, Göttingen, Münster, Würzburg, Regensburg, Augsburg, Aachen, Bochum, Duisburg, Osnabrück, Lübeck
    Fenster, Fensterbrett, Schreibtisch, Stuhl, Sessel, Teppich, Vorhang, Kleiderschrank, Kühlschrank, Gefrierschrank, Backofen, Spülmaschine, Wasserkocher
    Steckdose, Mehrfachsteckdose, Verlängerungskabel, Ladekabel, Glühbirne, Lichtschalter, Fernseher, Fernbedienung, Staubsauger, Wäscheständer, Bügeleisen
    Waschmittel, Spülmittel, Putzmittel, Müllbeutel, Toilettenpapier, Taschentuch, Handtuch, Bettwäsche, Bettdecke, Kopfkissen, Matratze, Spiegel, Regal
    Teller, Besteck, Schüssel, Pfanne, Topfdeckel, Löffel, Messer, Tasse, Flasche, Korkenzieher, Dosenöffner, Regenschirm, Rucksack, Handschuhe, Mütze
    Handtasche, Geldbeutel, Portemonnaie, Turnschuhe, Winterjacke, Aufzug, Fahrstuhl, Treppe, Erdgeschoss, Stockwerk, Dachgeschoss, Badezimmer, Wohnzimmer
    Schlafzimmer, Küche, Garten, Terrasse, Haustür, Wohnungstür, Werkzeug, Schraubenzieher, Bohrmaschine, Handwerker, Klempner, Elektriker
    Handyvertrag, Handynummer, Telefonnummer, Datenvolumen, Tarif, Anbieter, Internetanschluss, Bildschirm, Tastatur, Drucker, Ladegerät, Rechner
    Milch, Käse, Schinken, Hackfleisch, Hähnchen, Rindfleisch, Schweinefleisch, Fisch, Kartoffeln, Zwiebeln, Knoblauch, Gurke, Paprika, Möhren
    Erdbeeren, Himbeeren, Äpfel, Zitrone, Zucker, Mehl, Nudeln, Reis, Salz, Pfeffer, Olivenöl, Sahne, Joghurt, Müsli, Haferflocken, Kekse, Schokolade
    Buchhandlung, Reinigung, Friseur, Schlüsseldienst, Reisebüro, Fundbüro, Tierarzt, Schwangerschaft, Kopfschmerzen, Erkältung, Fieber, Husten, Schnupfen
    Halsschmerzen, Tablette, Schmerzmittel, Pflaster, Krankheit, Untersuchung, Blutabnahme, Ergebnis, Befund, Physiotherapie, Orthopäde
    Wettervorhersage, Regen, Schnee, Glatteis, Gewitter, Sonnenschein, Klassenfahrt, Ausflug, Reise, Hinfahrt, Rückfahrt, Abfahrt, Ankunft, Anschlusszug
    Warteschlange, Wartezimmer, Warteliste, Besprechung, Vorstellung, Veranstaltung, Eintritt, Eintrittskarte, Ausstellung, Aufführung, Führung
    Erfahrung, Entscheidung, Bedeutung, Verantwortung, Möglichkeit, Schwierigkeit, Unterschied, Zusammenfassung, Gliederung, Einleitung, Fragestellung
    Aufgabenblatt, Lösung, Musterlösung, Altklausur, Lerngruppe, Gruppenarbeit, Vortrag, Referat, Abgabe, Abgabefrist, Durchschnitt, Bestätigung
    Rostock, Magdeburg, Braunschweig, Zürich, Trier, Homburg, Völklingen, Neunkirchen
    """
}
