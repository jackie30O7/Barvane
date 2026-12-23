import BarvaneCore
import Foundation

@MainActor
func changelogTests() {
    section("Changelog: the version history")
    let text = """
        # Changelog

        *[below](#x)*

        ## 1.4.0

        - One **bold**
        - Two

        ## Unreleased

        - Not a version

        ## 1.3.0

        First text.

        ---

        # 更新紀錄

        ## 1.4.0

        - 一
        """
    let english = Changelog.entries(text, chinese: false)
    check(english.map(\.version) == ["1.4.0", "1.3.0"], "versions in order, other headings left out")
    check(english.first?.lines == ["One **bold**", "Two"] && english.last?.lines == ["First text."], "their lines")
    check(Changelog.entries(text, chinese: true).first?.lines == ["一"], "the Chinese half")
    check(Changelog.entries("## 1.0.0\n- a", chinese: true).count == 1, "without one: the only half there is")
    check(Changelog.entries("<html>", chinese: false).isEmpty, "something else is no history")
    let news = Changelog.news(english, since: "1.3.0", upTo: "1.4.0")
    check(news.map(\.version) == ["1.4.0"], "only what the update brings")
    check(Changelog.news(english, since: "1.2.0", upTo: "1.3.0").map(\.version) == ["1.3.0"], "nothing past it")

    section("UpdateCheck: addresses")
    check(
        UpdateCheck.archive("1.4.0")?.absoluteString
            == "https://github.com/jackie30O7/Barvane/releases/download/v1.4.0/Barvane.zip", "the app")
    check(UpdateCheck.archive("../x") == nil && UpdateCheck.changelog("1") == nil, "only for real versions")
}

/// Works on made-up apps in a temporary folder.
@MainActor
func updateInstallerTests() {
    section("UpdateInstaller: what is refused")
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent("barvane-tests-\(UUID().uuidString)")
    defer { try? files.removeItem(at: folder) }
    @discardableResult
    func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
    /// Returns the zipped app; `installed`: put in place instead.
    func app(_ version: String, id: String = "app.test.update", installed: Bool = false) -> URL {
        let place = folder.appendingPathComponent(installed ? "Applications" : UUID().uuidString)
        let bundle = place.appendingPathComponent("Test.app")
        let macOS = bundle.appendingPathComponent("Contents/MacOS")
        try? files.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Test"]
        try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        try? files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("Test"))
        run("/usr/bin/codesign", ["--force", "-s", "-", bundle.path])
        guard !installed else { return bundle }
        let zip = place.appendingPathComponent("Test.zip")
        run("/usr/bin/ditto", ["-c", "-k", "--keepParent", bundle.path, zip.path])
        return zip
    }
    let target = app("1.0.0", installed: true)
    func problem(_ archive: URL, _ version: String) -> UpdateInstaller.Problem? {
        do throws(UpdateInstaller.Problem) {
            try UpdateInstaller.install(archive: archive, over: target, version: version)
            return nil
        } catch { return error }
    }
    check(problem(app("1.1.0", id: "app.test.other"), "1.1.0") == .notTheApp, "another app")
    check(problem(app("1.1.0"), "1.2.0") == .wrongVersion, "not the version that was announced")
    check(problem(app("0.9.0"), "0.9.0") == .wrongVersion, "an older one")
    check(problem(app("1.1.0"), "1.1.0") == .otherSignature, "not signed with the same certificate")
    let junk = folder.appendingPathComponent("junk.zip")
    try? Data("not a zip".utf8).write(to: junk)
    check(problem(junk, "1.1.0") == .notTheApp, "a broken download")
    let plist = target.appendingPathComponent("Contents/Info.plist")
    check(
        (try? String(contentsOf: plist, encoding: .utf8))?.contains("1.0.0") == true, "the installed app is untouched")
    let left = (try? files.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)) ?? []
    check(left == ["Test.app"], "and nothing is left beside it")
}
