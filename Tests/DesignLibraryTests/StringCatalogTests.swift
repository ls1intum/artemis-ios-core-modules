import Foundation
import XCTest

private struct CatalogFile: Decodable {
    let sourceLanguage: String
    let strings: [String: CatalogEntry]

    /// The keys that are texts. Xcode adds an entry that needs no translation for a literal like `"\(first) \(second)"`.
    var texts: [String: CatalogEntry] {
        strings.filter { $0.value.shouldTranslate != false }
    }
}

private struct CatalogEntry: Decodable {
    let shouldTranslate: Bool?
    let localizations: [String: CatalogLocalization]?
}

private struct CatalogLocalization: Decodable {
    let stringUnit: CatalogUnit?
    let variations: CatalogVariations?

    /// The text, or the text of every plural form.
    var units: [CatalogUnit] {
        if let stringUnit { return [stringUnit] }
        return variations?.plural.values.map(\.stringUnit) ?? []
    }
}

private struct CatalogUnit: Decodable {
    let state: String
    let value: String
}

private struct CatalogVariations: Decodable {
    let plural: [String: CatalogPluralForm]
}

/// A form without a text does not decode, so the test names it instead of skipping it.
private struct CatalogPluralForm: Decodable {
    let stringUnit: CatalogUnit
}

/// The String Catalogs of all modules are complete in English and German. The test reads the files, so it covers the modules without a test target too.
final class StringCatalogTests: XCTestCase {
    /// The languages of the app and the plural forms that each of them uses. A catalog needs `other`, the rest is optional.
    private let pluralForms: [String: Set<String>] = ["de": ["zero", "one", "other"], "en": ["zero", "one", "other"]]

    private var sourcesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources")
    }

    private func catalogs() throws -> [String: CatalogFile] {
        let modules = try FileManager.default.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil)
        var result: [String: CatalogFile] = [:]
        for module in modules {
            let url = module.appending(path: "Resources/Localizable.xcstrings")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            result[module.lastPathComponent] = try JSONDecoder().decode(CatalogFile.self, from: Data(contentsOf: url))
        }
        return result
    }

    /// The type of every format argument by its position, so that a translation may use another order (`%2$@ … %1$@`).
    private func formatArguments(in text: String) -> [Int: String] {
        var arguments: [Int: String] = [:]
        var next = 1
        for match in text.matches(of: /%(?:%|(?:(\d+)\$)?(@|l{0,2}[diu]|\.?\d*l?f))/) {
            guard let type = match.output.2 else { continue }
            let position = match.output.1.flatMap { Int($0) } ?? next
            arguments[position] = String(type)
            next += 1
        }
        return arguments
    }

    func testCatalogsAreInEnglishAndGerman() throws {
        let catalogs = try catalogs()
        XCTAssertFalse(catalogs.isEmpty, "No catalog found in \(sourcesDirectory.path)")
        for (module, catalog) in catalogs {
            XCTAssertEqual(catalog.sourceLanguage, "en", "\(module) must use English as the source language")
            for (key, entry) in catalog.texts {
                XCTAssertEqual(entry.localizations?.keys.sorted(), pluralForms.keys.sorted(), "\(module).\(key) must have English and German text only")
            }
        }
    }

    func testEveryKeyIsTranslatedInEveryLanguage() throws {
        for (module, catalog) in try catalogs() {
            for (key, entry) in catalog.texts {
                for (language, allowedForms) in pluralForms {
                    let name = "\(module).\(key) (\(language))"
                    guard let localization = entry.localizations?[language] else {
                        XCTFail("\(name) has no text")
                        continue
                    }
                    if localization.stringUnit == nil {
                        let forms = Set(try XCTUnwrap(localization.variations?.plural, "\(name) has neither text nor plural forms").keys)
                        XCTAssertTrue(forms.contains("other"), "\(name) needs the plural form other")
                        XCTAssertTrue(forms.isSubset(of: allowedForms), "\(name) has plural forms that the language does not use")
                    }
                    for unit in localization.units {
                        XCTAssertEqual(unit.state, "translated", name)
                        XCTAssertFalse(unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(name) is empty")
                    }
                }
            }
        }
    }

    func testTranslationsTakeTheSameArguments() throws {
        for (module, catalog) in try catalogs() {
            for (key, entry) in catalog.texts {
                let texts = (entry.localizations ?? [:]).values.flatMap(\.units).map(\.value)
                let arguments = Set(texts.map(formatArguments))
                XCTAssertEqual(arguments.count, 1, "\(module).\(key) must have the same format arguments in every text: \(texts)")
            }
        }
    }

    func testArgumentsAreComparedByPosition() {
        XCTAssertEqual(formatArguments(in: "%@ of %lld"), [1: "@", 2: "lld"])
        XCTAssertEqual(formatArguments(in: "%2$lld von %1$@"), [1: "@", 2: "lld"])
        XCTAssertEqual(formatArguments(in: "%lld von %@"), [1: "lld", 2: "@"])
        XCTAssertEqual(formatArguments(in: "%@%%, 5 % davon"), [1: "@"])
    }
}
