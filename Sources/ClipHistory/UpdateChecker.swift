import ClipHistoryCore
import Foundation
import Observation

/// Checks the GitHub Releases API for a newer version of ClipHistory.
/// The result is exposed as observable properties so the popup can show
/// a subtle banner when an update is available.
@Observable
final class UpdateChecker {

    /// Marketing version shown in Settings. Defined once in `AppVersion`.
    static var currentVersion: String { AppVersion.current }

    // MARK: - Observable state

    /// Non-nil when a newer release was found on GitHub.
    var latestVersion: String?
    /// Direct URL to the release page (for the user to open).
    var releaseURL: URL?

    var updateAvailable: Bool { latestVersion != nil }

    // MARK: - Check

    /// Fires a single request to the GitHub Releases API.
    /// Safe to call from any thread; updates are dispatched to main.
    func checkForUpdate() {
        let urlString = "https://api.github.com/repos/weiykong/ClipHistory/releases/latest"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // Keep the request lightweight — no auth needed for public repos.
        request.timeoutInterval = 10

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            guard let data, error == nil else { return }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String,
                  let htmlURL = json["html_url"] as? String
            else { return }

            let remote = AppVersion.normalized(tagName)
            if AppVersion.isNewer(remote: remote, current: AppVersion.current) {
                DispatchQueue.main.async {
                    self?.latestVersion = remote
                    self?.releaseURL    = URL(string: htmlURL)
                }
            }
        }.resume()
    }

}
