import Foundation
import Security

/// Puts a downloaded version in the place of the installed one. Everything is checked before
/// the installed app is touched: it must be the same app, the announced version, newer, and
/// signed with the same certificate (which also keeps the permissions).
package enum UpdateInstaller {
    package enum Problem: Error, Equatable {
        case notTheApp, wrongVersion, otherSignature, notWritable
        case failed(String)
    }

    package static func install(archive: URL, over installed: URL, version: String) throws(Problem) {
        let files = FileManager.default
        guard let own = info(installed), (try? files.destinationOfSymbolicLink(atPath: installed.path)) == nil
        else { throw .notTheApp }
        let folder = installed.deletingLastPathComponent()
        guard files.isWritableFile(atPath: folder.path) else { throw .notWritable }
        // Next to the installed app, so putting it in place is a rename on the same disk.
        let work = folder.appendingPathComponent(".\(own.name)-update-\(UUID().uuidString)")
        defer { try? files.removeItem(at: work) }
        do {
            try files.createDirectory(at: work, withIntermediateDirectories: false)
        } catch { throw .notWritable }
        guard run("/usr/bin/ditto", ["-x", "-k", archive.path, work.path]),
            let app = (try? files.contentsOfDirectory(at: work, includingPropertiesForKeys: nil))?
                .first(where: { $0.pathExtension == "app" }), let new = info(app), new.id == own.id
        else { throw .notTheApp }
        guard new.version == version, UpdateCheck.isNewer(new.version, than: own.version) else { throw .wrongVersion }
        guard isSigned(app, like: installed) else { throw .otherSignature }
        do {
            _ = try files.replaceItemAt(installed, withItemAt: app, options: .usingNewMetadataOnly)
        } catch {
            let code = (error as? CocoaError)?.code
            throw code == .fileWriteNoPermission ? .notWritable : .failed(error.localizedDescription)
        }
    }

    private static func info(_ app: URL) -> (id: String, version: String, name: String)? {
        // Read from the file: `Bundle` keeps what it read first for the same path.
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
            let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
            let id = plist["CFBundleIdentifier"] as? String,
            let version = plist["CFBundleShortVersionString"] as? String
        else { return nil }
        return (id, version, app.deletingPathExtension().lastPathComponent)
    }

    /// `app` is intact and meets the installed app's designated requirement: the same
    /// identifier and the same certificate. A copy signed ad hoc accepts nothing but itself.
    private static func isSigned(_ app: URL, like installed: URL) -> Bool {
        var own: SecStaticCode?
        var requirement: SecRequirement?
        var new: SecStaticCode?
        guard SecStaticCodeCreateWithPath(installed as CFURL, [], &own) == errSecSuccess, let own,
            SecCodeCopyDesignatedRequirement(own, [], &requirement) == errSecSuccess, let requirement,
            SecStaticCodeCreateWithPath(app as CFURL, [], &new) == errSecSuccess, let new
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(new, flags, requirement) == errSecSuccess
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
