import Foundation

// `swift run BarvaneTests` runs every suite; `swift run BarvaneTests switch panel` runs the
// suites whose names contain one of the words. Exit code 0 means every check passed.

/// Every suite, in the order they run. A new `func …Tests()` in this folder must be
/// listed here: the full run fails if one is missing.
let suites: [(name: String, run: @MainActor () -> Void)] = [
    ("allowlistTests", { allowlistTests() }),
    ("missingIconTests", { missingIconTests() }),
    ("installLocationTests", { installLocationTests() }),
    ("preferencesTests", { preferencesTests() }),
    ("presserTests", { presserTests() }),
    ("foldedOpenerTests", { foldedOpenerTests() }),
    ("agentBarTests", { agentBarTests() }),
    ("foldDetectionTests", { foldDetectionTests() }),
    ("menuCopyTests", { menuCopyTests() }),
    ("scannerTests", { scannerTests() }),
    ("accessibilityTrustTests", { accessibilityTrustTests() }),
    ("accessibilitySetupTests", { accessibilitySetupTests() }),
    ("accessRecheckTests", { accessRecheckTests() }),
    ("regressionTests", { regressionTests() }),
    ("outsideClickTests", { outsideClickTests() }),
    ("keyComboTests", { keyComboTests() }),
    ("panelSearchTests", { panelSearchTests() }),
    ("keyboardTests", { keyboardTests() }),
    ("panelNotesTests", { panelNotesTests() }),
    ("menuBarAgentWatchTests", { menuBarAgentWatchTests() }),
    ("reliabilityTests", { reliabilityTests() }),
    ("trackedApplicationsTests", { trackedApplicationsTests() }),
    ("listAccessTests", { listAccessTests() }),
    ("switchPlanTests", { switchPlanTests() }),
    ("menuBarSwitchesTests", { menuBarSwitchesTests() }),
    ("menuBarStallTests", { menuBarStallTests() }),
    ("shownRowsTests", { shownRowsTests() }),
    ("iconTierTests", { iconTierTests() }),
    ("systemItemTests", { systemItemTests() }),
    ("showRuleTests", { showRuleTests() }),
    ("profileTests", { profileTests() }),
    ("layoutSwitchTests", { layoutSwitchTests() }),
    ("linkTests", { linkTests() }),
    ("appProfileSessionTests", { appProfileSessionTests() }),
    ("renamingTests", { renamingTests() }),
    ("appProfileTests", { appProfileTests() }),
    ("barOptionTests", { barOptionTests() }),
    ("changelogTests", { changelogTests() }),
    ("updateInstallerTests", { updateInstallerTests() }),
    ("opensOnlyShownTests", { opensOnlyShownTests() }),
    ("numberKeyTests", { numberKeyTests() }),
    ("profileTriggerTests", { profileTriggerTests() }),
    ("runningAppChangesTests", { runningAppChangesTests() }),
]

/// Suite functions declared in this folder's files: top-level, non-private `func …Tests()`.
@MainActor
func declaredSuites() -> Set<String> {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    var names: Set<String> = []
    for file in files where file.pathExtension == "swift" {
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        for match in text.matches(of: /(?m)^func (\w+Tests)\(\)/) { names.insert(String(match.1)) }
    }
    return names
}

let filters = CommandLine.arguments.dropFirst().map { $0.lowercased() }
let selected = suites.filter { suite in
    filters.isEmpty || filters.contains { suite.name.lowercased().contains($0) }
}
if selected.isEmpty {
    print("No suite matches \(filters.joined(separator: " ")). Suites:")
    suites.forEach { print("  \($0.name)") }
    exit(1)
}

for suite in selected { suite.run() }

if filters.isEmpty {
    section("Test harness")
    let declared = declaredSuites()
    let listed = Set(suites.map(\.name))
    check(!declared.isEmpty, "suite functions are found in the test sources")
    check(
        declared.isSubset(of: listed),
        "every suite in the folder runs (missing: \(declared.subtracting(listed).sorted()))")
    check(listed.isSubset(of: declared), "every listed suite exists (stale: \(listed.subtracting(declared).sorted()))")
}

if passed == 0, failures == 0 {
    print("\nno checks ran")
    exit(1)
}
print(failures == 0 ? "\nall \(passed) passed" : "\n\(failures) failed, \(passed) passed")
try? FileManager.default.removeItem(at: testDefaultsFolder)
exit(failures == 0 ? 0 : 1)
