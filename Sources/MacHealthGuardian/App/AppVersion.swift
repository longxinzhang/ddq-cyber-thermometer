import Foundation

struct AppVersion {
    static var menuTitle: String {
        displayText(infoDictionary: Bundle.main.infoDictionary)
    }

    static func displayText(infoDictionary: [String: Any]?) -> String {
        if let version = infoDictionary?["CFBundleShortVersionString"] as? String,
            !version.isEmpty
        {
            let revision = infoDictionary?["DDQLocalRevision"] as? String
            return "版本 \(version)" + (revision.map { " · \($0)" } ?? "")
        }

        if let build = infoDictionary?["CFBundleVersion"] as? String,
            !build.isEmpty
        {
            return "版本 \(build)"
        }

        return "版本 --"
    }
}
