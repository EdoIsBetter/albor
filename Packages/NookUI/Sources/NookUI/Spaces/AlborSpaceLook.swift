// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSpaceLook.swift
//  Albor
//
//  The icon and colour a space's name asks for (owner, 26 Dec 2026): for a space being made, until the person
//  picks their own, and for one brought from another browser that had none. The icons are the icon picker's own
//  and the colours Albor's colourways, so either can be found again and changed. English, Italian, Spanish,
//  French and German words.
//

import Foundation
import NookTabsCore

public struct AlborSpaceLook: Equatable, Sendable {
    public let icon: String
    /// An `AlborColorway`.
    public let color: String

    private static let table: [(words: String, icon: String, color: String)] = [
        ("work office job business company team startup client clients lavoro ufficio azienda trabajo oficina empresa travail bureau entreprise arbeit büro firma", "briefcase", "blue"),
        ("school uni university college class classes study studies homework exam exams ib scuola università studio compiti escuela universidad estudio école ecole université études schule universität studium", "graduationcap", "mint"),
        ("personal home me private family life main default personale casa famiglia vita privato familia vida privado personnel maison famille vie perso privat zuhause familie leben", "house.fill", "peach"),
        ("shop shopping store buy deals shoes clothes fashion wishlist negozio acquisti compras tienda achats boutique einkaufen", "bag", "coral"),
        ("ai claude chatgpt gpt gemini llm ia ki", "sparkles", "iris"),
        ("dev development code coding github programming engineering software developer codice programmazione código programación développement entwicklung", "chevron.left.forwardslash.chevron.right", "navy"),
        ("music spotify songs playlist musica música musique musik", "music.note", "berry"),
        ("game games gaming steam giochi juegos jeux spiele", "gamecontroller", "lilac"),
        ("travel trip trips holiday holidays vacation flights viaggio viaggi vacanza vacanze viaje viajes vacaciones voyage voyages vacances reise reisen urlaub", "airplane", "sky"),
        ("money finance finances bank banking budget taxes investing accounting soldi finanza banca tasse dinero finanzas banco argent banque geld finanzen", "creditcard", "pine"),
        ("news read reading articles notizie lettura leggere noticias lectura actualités lecture nachrichten lesen", "newspaper", "paper"),
        ("design art creative create drawing ui ux arte creativo dessin kunst", "paintpalette", "blush"),
        ("photo photos photography foto fotos fotografia", "camera", "smoke"),
        ("video videos youtube film films movie movies tv netflix streaming cinema cine kino", "film", "berry"),
        ("fitness gym sport sports workout running palestra gimnasio deporte allenamento", "dumbbell", "ocean"),
        ("health medical doctor wellness salute medico salud santé gesundheit", "heart", "blush"),
        ("social friends chat community amici amigos amis freunde", "bubble.left", "shell"),
        ("research science lab ricerca scienza investigación ciencia recherche forschung", "atom", "heather"),
        ("food cooking recipes recipe kitchen cucina ricette cocina recetas cuisine recettes kochen rezepte", "fork.knife", "dawn"),
        ("marketing ads growth seo", "megaphone", "coral"),
        ("writing blog notes journal scrittura escritura écriture schreiben", "pencil", "linen"),
        ("mail email inbox posta correo", "envelope", "silver"),
        ("project projects side progetto progetti proyecto proyectos projet projets projekt projekte", "lightbulb", "dawn"),
        ("garden plants nature giardino natura jardín naturaleza jardin garten natur", "leaf", "pine"),
        ("car cars auto moto coche voiture", "car", "smoke"),
        ("pets dog cat animals animali mascotas", "pawprint", "shell"),
    ]

    private static let byWord: [String: AlborSpaceLook] = {
        var out: [String: AlborSpaceLook] = [:]
        for row in table {
            for word in row.words.split(separator: " ") { out[fold(String(word))] = out[fold(String(word))] ?? AlborSpaceLook(icon: row.icon, color: row.color) }
        }
        return out
    }()

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).lowercased()
    }

    /// What the name says, by its first word that says anything; nil when none does.
    public static func suggested(for name: String) -> AlborSpaceLook? {
        fold(name).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).lazy.compactMap { byWord[String($0)] }.first
    }

    /// A colour for a space whose name says nothing: the first of these no space wears yet, so neighbours differ.
    private static let spare = ["sky", "peach", "mint", "lilac", "coral", "blue", "pine", "iris", "blush", "dawn", "ocean", "berry"]

    /// The suggested colour's theme. One another space wears gives way to a free one.
    public static func theme(for name: String, worn: [String]) -> SpaceTheme? {
        if let look = suggested(for: name), !worn.contains(look.color) { return AlborColorway.named(look.color)?.theme }
        let free = spare.first { !worn.contains($0) } ?? spare[worn.count % spare.count]
        return AlborColorway.named(free)?.theme
    }
}
