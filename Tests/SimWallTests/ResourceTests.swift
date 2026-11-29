import AppKit
import Foundation
import Testing
@testable import SimWall

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let resources = repoRoot.appendingPathComponent("Resources")

private func strings(_ lang: String) -> [String: String] {
    let url = resources.appendingPathComponent("\(lang).lproj/Localizable.strings")
    return NSDictionary(contentsOf: url) as? [String: String] ?? [:]
}

private let languages: [String] = (try? FileManager.default.contentsOfDirectory(atPath: resources.path))
    .map { $0.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted() } ?? []

private func formatSpecifiers(_ s: String) -> [String] {
    let regex = try! NSRegularExpression(pattern: "%(@|d|ld|lu|f)")
    return regex.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { (s as NSString).substring(with: $0.range) }
}

@Suite struct LocalizationResourceTests {
    @Test func shipsTwentyTwoLanguages() {
        #expect(languages.count == 22)
        #expect(languages.contains("en"))
    }

    @Test func englishIsComplete() {
        let en = strings("en")
        #expect(!en.isEmpty)
        for (key, value) in en { #expect(key == value, "English value for \(key) should equal its key") }
    }

    @Test(arguments: languages)
    func everyLanguageTranslatesEveryKey(lang: String) {
        let en = strings("en")
        let t = strings(lang)
        #expect(Set(t.keys) == Set(en.keys), "\(lang) keys differ")
        for (key, value) in t {
            #expect(!value.trimmingCharacters(in: .whitespaces).isEmpty, "\(lang): empty \(key)")
            #expect(formatSpecifiers(value) == formatSpecifiers(key), "\(lang): format mismatch in \(key)")
        }
    }

    @Test func infoPlistDeclaresEveryLanguage() throws {
        let info = try #require(NSDictionary(contentsOf: repoRoot.appendingPathComponent("Info.plist")))
        let declared = try #require(info["CFBundleLocalizations"] as? [String])
        #expect(Set(declared) == Set(languages))
        #expect(info["CFBundleDevelopmentRegion"] as? String == "en")
        #expect(info["LSUIElement"] as? Bool == true)
    }

    @Test func sourceOnlyUsesKnownKeys() throws {
        let en = Set(strings("en").keys)
        let sources = repoRoot.appendingPathComponent("Sources/SimWall")
        let regex = try NSRegularExpression(pattern: #"L\("((?:[^"\\]|\\.)*)"\)"#)
        var used = Set<String>()
        for file in try FileManager.default.contentsOfDirectory(atPath: sources.path) where file.hasSuffix(".swift") {
            let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                used.insert((text as NSString).substring(with: m.range(at: 1)))
            }
        }
        #expect(!used.isEmpty)
        #expect(used.subtracting(en).isEmpty, "Missing translations: \(used.subtracting(en))")
        #expect(en.subtracting(used).isEmpty, "Unused keys: \(en.subtracting(used))")
    }
}

@Suite struct LocalizationTests {
    @Test func fallsBackToTheKey() {
        #expect(L("No simulators are running") == "No simulators are running")
    }

    @Test(arguments: [("ja", "日本語"), ("vi", "Tiếng Việt"), ("de", "Deutsch"), ("zh-Hans", "简体中文")])
    func namesLanguagesInTheirOwnScript(code: String, name: String) {
        #expect(Localization.displayName(code) == name)
    }
}

@Suite struct AssetTests {
    @Test func appIconExists() {
        for name in ["AppIcon.svg", "AppIcon.png", "AppIcon.icns"] {
            #expect(FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent("Assets/\(name)").path))
        }
    }

    @Test func infoPlistPointsAtTheIcon() throws {
        let info = try #require(NSDictionary(contentsOf: repoRoot.appendingPathComponent("Info.plist")))
        #expect(info["CFBundleIconFile"] as? String == "AppIcon")
        #expect(info["CFBundleIdentifier"] as? String == LoginAgent.label)
    }
}
