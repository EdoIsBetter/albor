// Licensed under GPL-3.0. See LICENSE.
//
//  AlborQuickAnswer.swift
//  Albor
//
//  Smart Search answers (owner, 6 Dec 2026): "12*7" or "5 km in miles" shows the answer on top of
//  the list, drawn as an answer rather than a search, as Safari does. Worked out on the Mac: nothing
//  is sent anywhere. A click copies it; Return still searches what was typed.
//
//  Safari's own answers come from Apple's servers through private frameworks (not WebKit), so
//  they can't be plugged in; this covers the arithmetic and unit part with Foundation.
//

import AppKit
import SwiftUI
import NookDesign

struct AlborQuickAnswer: Equatable {
    enum Kind { case math, units }
    let kind: Kind
    /// What was asked, tidied ("5 km in mi").
    let question: String
    /// The answer as shown ("3.107 mi").
    let answer: String
    /// What a click copies (the number alone for math).
    let copyText: String

    static func answer(for typed: String) -> AlborQuickAnswer? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3, text.count <= 120 else { return nil }
        return units(text) ?? math(text)
    }

    // MARK: Math

    private static func math(_ raw: String) -> AlborQuickAnswer? {
        var text = raw
        if text.hasSuffix("=") { text.removeLast() }
        // Dates and phone-like numbers aren't sums.
        if text.range(of: #"^\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}$"#, options: .regularExpression) != nil { return nil }
        var parser = Parser(text)
        guard let value = parser.parse(), parser.sawOperation, value.isFinite else { return nil }
        let shown = format(value)
        return AlborQuickAnswer(kind: .math, question: text.trimmingCharacters(in: .whitespaces),
                                answer: shown, copyText: shown.replacingOccurrences(of: ",", with: ""))
    }

    /// A small recursive-descent calculator: + − × ÷ ^ %, brackets, sqrt/sin/cos/tan/log/ln, pi, e.
    /// Anything else (a letter, a stray symbol) means it isn't a sum.
    private struct Parser {
        private let chars: [Character]
        private var i = 0
        private(set) var sawOperation = false

        init(_ text: String) {
            chars = Array(text.lowercased().replacingOccurrences(of: ",", with: ""))
        }

        mutating func parse() -> Double? {
            guard let v = expression() else { return nil }
            skipSpaces()
            return i == chars.count ? v : nil
        }

        private mutating func skipSpaces() { while i < chars.count, chars[i] == " " { i += 1 } }
        private mutating func peek() -> Character? { skipSpaces(); return i < chars.count ? chars[i] : nil }

        private mutating func expression() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" || c == "−" {
                i += 1; sawOperation = true
                guard let r = term() else { return nil }
                v = c == "+" ? v + r : v - r
            }
            return v
        }

        private mutating func term() -> Double? {
            guard var v = power() else { return nil }
            while let c = peek(), "*×x/÷".contains(c) {
                i += 1; sawOperation = true
                guard let r = power() else { return nil }
                v = "/÷".contains(c) ? v / r : v * r
            }
            return v
        }

        private mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            if peek() == "^" {
                i += 1; sawOperation = true
                guard let exp = power() else { return nil }
                return pow(base, exp)
            }
            return base
        }

        private mutating func unary() -> Double? {
            if let c = peek(), c == "-" || c == "−" { i += 1; return unary().map { -$0 } }
            guard var v = primary() else { return nil }
            if peek() == "%" { i += 1; sawOperation = true; v /= 100 }
            return v
        }

        private mutating func primary() -> Double? {
            guard let c = peek() else { return nil }
            if c == "(" {
                i += 1
                guard let v = expression(), peek() == ")" else { return nil }
                i += 1
                return v
            }
            if c.isNumber || c == "." {
                let start = i
                while i < chars.count, chars[i].isNumber || chars[i] == "." { i += 1 }
                return Double(String(chars[start..<i]))
            }
            if c.isLetter || c == "√" || c == "π" {
                let start = i
                while i < chars.count, chars[i].isLetter || chars[i] == "√" || chars[i] == "π" { i += 1 }
                let word = String(chars[start..<i])
                switch word {
                case "pi", "π": return .pi
                case "e": return M_E
                default: break
                }
                let functions: [String: (Double) -> Double] = [
                    "sqrt": { $0.squareRoot() }, "√": { $0.squareRoot() },
                    "sin": sin, "cos": cos, "tan": tan, "log": log10, "ln": log,
                ]
                guard let f = functions[word], peek() == "(" else { return nil }
                i += 1
                guard let v = expression(), peek() == ")" else { return nil }
                i += 1; sawOperation = true
                return f(v)
            }
            return nil
        }
    }

    // MARK: Units

    private static func units(_ text: String) -> AlborQuickAnswer? {
        let lower = text.lowercased()
        // The last " in " / " to " splits, so "5 in in cm" reads as inches to centimetres.
        let separators = [" in ", " to ", " into ", " as "]
        guard let split = separators.compactMap({ lower.range(of: $0, options: .backwards) }).max(by: { $0.lowerBound < $1.lowerBound })
        else { return nil }
        let left = lower[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
        let target = lower[split.upperBound...].trimmingCharacters(in: .whitespaces)
        guard let numberEnd = left.firstIndex(where: { !($0.isNumber || $0 == "." || $0 == "," || $0 == "-") }),
              numberEnd > left.startIndex,
              let amount = Double(left[..<numberEnd].replacingOccurrences(of: ",", with: "")) else { return nil }
        let fromName = left[numberEnd...].trimmingCharacters(in: .whitespaces)
        guard let from = unit(named: fromName), let to = unit(named: target),
              type(of: from.unit) == type(of: to.unit) else { return nil }
        let value = Measurement(value: amount, unit: from.unit).converted(to: to.unit).value
        let shown = format(value, fractionDigits: 3)
        return AlborQuickAnswer(kind: .units, question: "\(format(amount)) \(from.symbol) in \(to.symbol)",
                                answer: "\(shown) \(to.symbol)", copyText: shown.replacingOccurrences(of: ",", with: ""))
    }

    private static func unit(named raw: String) -> (unit: Dimension, symbol: String)? {
        let name = raw.replacingOccurrences(of: "°", with: "").replacingOccurrences(of: "degrees ", with: "")
        for (names, unit, symbol) in unitTable where names.contains(name) { return (unit, symbol) }
        return nil
    }

    private static let unitTable: [([String], Dimension, String)] = [
        (["mm", "millimeter", "millimeters", "millimetre", "millimetres"], UnitLength.millimeters, "mm"),
        (["cm", "centimeter", "centimeters", "centimetre", "centimetres"], UnitLength.centimeters, "cm"),
        (["m", "meter", "meters", "metre", "metres"], UnitLength.meters, "m"),
        (["km", "kilometer", "kilometers", "kilometre", "kilometres"], UnitLength.kilometers, "km"),
        (["in", "inch", "inches", "\""], UnitLength.inches, "in"),
        (["ft", "foot", "feet", "'"], UnitLength.feet, "ft"),
        (["yd", "yard", "yards"], UnitLength.yards, "yd"),
        (["mi", "mile", "miles"], UnitLength.miles, "mi"),
        (["nmi", "nautical mile", "nautical miles"], UnitLength.nauticalMiles, "nmi"),
        (["mg", "milligram", "milligrams"], UnitMass.milligrams, "mg"),
        (["g", "gram", "grams"], UnitMass.grams, "g"),
        (["kg", "kilo", "kilos", "kilogram", "kilograms"], UnitMass.kilograms, "kg"),
        (["oz", "ounce", "ounces"], UnitMass.ounces, "oz"),
        (["lb", "lbs", "pound", "pounds"], UnitMass.pounds, "lb"),
        (["st", "stone", "stones"], UnitMass.stones, "st"),
        (["t", "tonne", "tonnes", "metric ton", "metric tons"], UnitMass.metricTons, "t"),
        (["c", "celsius", "centigrade"], UnitTemperature.celsius, "°C"),
        (["f", "fahrenheit"], UnitTemperature.fahrenheit, "°F"),
        (["k", "kelvin"], UnitTemperature.kelvin, "K"),
        (["ml", "milliliter", "milliliters", "millilitre", "millilitres"], UnitVolume.milliliters, "mL"),
        (["l", "liter", "liters", "litre", "litres"], UnitVolume.liters, "L"),
        (["gal", "gallon", "gallons"], UnitVolume.gallons, "gal"),
        (["qt", "quart", "quarts"], UnitVolume.quarts, "qt"),
        (["pt", "pint", "pints"], UnitVolume.pints, "pt"),
        (["cup", "cups"], UnitVolume.cups, "cups"),
        (["fl oz", "floz", "fluid ounce", "fluid ounces"], UnitVolume.fluidOunces, "fl oz"),
        (["tbsp", "tablespoon", "tablespoons"], UnitVolume.tablespoons, "tbsp"),
        (["tsp", "teaspoon", "teaspoons"], UnitVolume.teaspoons, "tsp"),
        (["km/h", "kmh", "kph", "kilometers per hour", "kilometres per hour"], UnitSpeed.kilometersPerHour, "km/h"),
        (["mph", "miles per hour"], UnitSpeed.milesPerHour, "mph"),
        (["m/s", "meters per second", "metres per second"], UnitSpeed.metersPerSecond, "m/s"),
        (["kn", "knot", "knots"], UnitSpeed.knots, "kn"),
        (["s", "sec", "secs", "second", "seconds"], UnitDuration.seconds, "s"),
        (["min", "mins", "minute", "minutes"], UnitDuration.minutes, "min"),
        (["h", "hr", "hrs", "hour", "hours"], UnitDuration.hours, "h"),
        (["kb", "kilobyte", "kilobytes"], UnitInformationStorage.kilobytes, "KB"),
        (["mb", "megabyte", "megabytes"], UnitInformationStorage.megabytes, "MB"),
        (["gb", "gigabyte", "gigabytes"], UnitInformationStorage.gigabytes, "GB"),
        (["tb", "terabyte", "terabytes"], UnitInformationStorage.terabytes, "TB"),
    ]

    /// Sums keep up to 10 significant digits; conversions round to `fractionDigits` (3.107 mi).
    private static func format(_ value: Double, fractionDigits: Int? = nil) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        if let fractionDigits {
            f.maximumFractionDigits = fractionDigits
        } else {
            f.usesSignificantDigits = abs(value) < 1e15
            f.maximumSignificantDigits = 10
        }
        f.locale = Locale(identifier: "en_US")
        if abs(value) >= 1e15 || (abs(value) < 1e-6 && value != 0) {
            f.numberStyle = .scientific
            f.maximumFractionDigits = 6
        }
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }
}

// MARK: - Look

/// The answer on top of the list: the result large, what was asked under it, quieter. Laid out like
/// a list row (24 icon column, 12 gap, 10 in), so it lines up with the rows below.
struct AlborQuickAnswerCard: View {
    let answer: AlborQuickAnswer
    let onCopy: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.sm)
        HStack(spacing: 12) {
            Image(systemName: answer.kind == .math ? "equal" : "arrow.left.arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(answer.answer)
                    .font(NookDesign.Font.titleLarge)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                Text(answer.question + (answer.kind == .math ? "  ·  Calculator" : "  ·  Conversion"))
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("Copy")
                .font(NookDesign.Font.secondary.weight(.semibold))
                .foregroundStyle(.secondary)
                .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(shape.fill(hovering ? NookDesign.Surface.fill : .clear))
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(NookDesign.Motion.quick, value: hovering)
        .onTapGesture {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(answer.copyText, forType: .string)
            onCopy()
        }
        .alborHelp("Copy \(answer.copyText)")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(answer.question) equals \(answer.answer)")
        .accessibilityAddTraits(.isButton)
    }
}
