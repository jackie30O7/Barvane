import AppKit
import BarvaneCore
import Observation
import os

private let logger = Log.logger("update")

/// Looks for a new version on GitHub: when the user clicks, or once a day if they turned that
/// on. Installs one only when asked to.
@MainActor
@Observable
final class UpdateChecker {
    enum State: Equatable {
        case idle, checking, upToDate, failed
        case available(String)
        case installing(String)
        case notInstalled(String, reason: String)
    }

    private(set) var state = State.idle
    /// What the version on offer brings, once it could be read.
    private(set) var news: [Changelog.Entry] = []
    private var lastOffer: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var daily: NSBackgroundActivityScheduler?
    @ObservationIgnored private let prefs: Preferences

    static let ownVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    init(prefs: Preferences) {
        self.prefs = prefs
        checksDaily = prefs.checksForUpdates
    }

    /// Off by default. A new version is only mentioned in the menu of the Barvane icon.
    var checksDaily: Bool {
        didSet {
            guard checksDaily != oldValue else { return }
            prefs.checksForUpdates = checksDaily
            schedule()
        }
    }

    /// The version waiting to be installed.
    var offered: String? {
        switch state {
        case .available(let version), .installing(let version), .notInstalled(let version, _): version
        // A check that fails doesn't take back what an earlier one found.
        case .checking, .failed: lastOffer
        case .idle, .upToDate: nil
        }
    }

    private var isInstalling: Bool { if case .installing = state { true } else { false } }

    func schedule() {
        daily?.invalidate()
        daily = nil
        guard checksDaily else { return }
        let daily = NSBackgroundActivityScheduler(identifier: "app.barvane.updates")
        daily.repeats = true
        daily.interval = 24 * 3600
        daily.schedule { [weak self] done in
            Task { @MainActor in
                self?.check()
                done(.finished)
            }
        }
        self.daily = daily
    }

    func check() {
        guard state != .checking, !isInstalling else { return }
        lastOffer = offered
        state = .checking
        task = Task {
            let answer = await Self.ask()
            guard !Task.isCancelled else { return }
            if case .available(let version) = answer { news = await Self.news(of: version) }
            guard !Task.isCancelled else { return }
            state = answer
            logger.info("update check: \(String(describing: answer), privacy: .public)")
        }
    }

    /// An answer is only shown until its window closes: tomorrow it may be wrong. A version on
    /// offer stays.
    func reset() {
        if case .failed = state, let lastOffer { return state = .available(lastOffer) }
        guard offered == nil else { return }
        task?.cancel()
        state = .idle
    }

    func install() {
        guard let version = offered, !isInstalling, let archive = UpdateCheck.archive(version) else { return }
        state = .installing(version)
        task = Task {
            // Already in place if only the restart failed.
            let reason =
                Self.versionOnDisk == version ? Self.relaunch() : await Self.install(archive, version: version)
            guard let reason else {
                // Quitting brings the icons back first; the new version hides them again.
                NSApp.terminateFromTask()
                return
            }
            logger.error("update not installed: \(reason, privacy: .public)")
            state = .notInstalled(version, reason: reason)
        }
    }

    // MARK: - GitHub

    private static func session(redirects: Bool) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = redirects ? 300 : 30
        // macOS would add the languages of this Mac.
        configuration.httpAdditionalHeaders = ["Accept-Language": "en", "User-Agent": "Barvane"]
        return URLSession(configuration: configuration, delegate: redirects ? nil : NoRedirect(), delegateQueue: nil)
    }

    private static func ask() async -> State {
        let session = session(redirects: false)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: UpdateCheck.latest)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await session.data(for: request),
            let location = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"),
            let version = UpdateCheck.version(from: location)
        else { return .failed }
        return UpdateCheck.isNewer(version, than: ownVersion) ? .available(version) : .upToDate
    }

    private static func news(of version: String) async -> [Changelog.Entry] {
        let session = session(redirects: false)
        defer { session.finishTasksAndInvalidate() }
        guard let url = UpdateCheck.changelog(version), let (data, response) = try? await session.data(from: url),
            (response as? HTTPURLResponse)?.statusCode == 200, data.count <= Changelog.maxBytes
        else { return [] }
        let entries = Changelog.entries(String(decoding: data, as: UTF8.self), chinese: VersionHistory.isChinese)
        return Changelog.news(entries, since: ownVersion, upTo: version)
    }

    /// Returns why it failed, or nil once the new version is in place and starts after this one.
    private static func install(_ archive: URL, version: String) async -> String? {
        let session = session(redirects: true)
        defer { session.finishTasksAndInvalidate() }
        guard let (file, response) = try? await session.download(from: archive),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return String(localized: "The download failed. Check your internet connection and try again.") }
        defer { try? FileManager.default.removeItem(at: file) }
        let app = Bundle.main.bundleURL
        let problem = await Task.detached { () -> UpdateInstaller.Problem? in
            do throws(UpdateInstaller.Problem) {
                try UpdateInstaller.install(archive: file, over: app, version: version)
                return nil
            } catch { return error }
        }.value
        switch problem {
        case nil: break
        case .notTheApp, .wrongVersion:
            return String(localized: "The downloaded file isn’t the new version of Barvane.")
        case .otherSignature:
            return String(localized: "The new version is signed differently from this copy, so it wasn’t installed.")
        case .notWritable: return String(localized: "macOS doesn’t let Barvane replace itself where it is.")
        case .failed(let details): return details
        }
        LSRegisterURL(app as CFURL, true)
        logger.info("installed \(version, privacy: .public), relaunching")
        return relaunch()
    }

    /// `Bundle` still knows the version that is running.
    private static var versionOnDisk: String? {
        let plist = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        return NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String
    }

    private static func relaunch() -> String? {
        AppMover.relaunch(Bundle.main.bundleURL)
            ? nil : String(localized: "The new version is installed. Quit Barvane and open it again.")
    }
}

/// The address is all that's needed: the page itself is never loaded.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
