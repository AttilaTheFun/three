// Build the two inputs to sign apple in a private temporary directory.
// The signer substitutes the profile prefix for each platform and stamps BuildVariant.
import Foundation

func required(_ key: String) -> String {
    guard let value = ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
          !value.isEmpty else {
        print("Missing required release setting \(key)")
        exit(1)
    }
    return value
}

func write(_ object: [String: Any], to file: String) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    try data.write(to: URL(fileURLWithPath: file), options: .withoutOverwriting)
}

@main
struct GallerySettings {
    static func main() throws {
        let group = required("THREE_APP_GROUP")
        let service = required("THREE_SHARED_SERVICE")
        let keychain = "$(AppIdentifierPrefix)" + service
        let applications = required("THREE_APPLICATIONS_BUNDLE_IDS").components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard applications.allSatisfy({ !$0.isEmpty }) else {
            print("Empty bundle identifier in THREE_APPLICATIONS_BUNDLE_IDS")
            exit(1)
        }

        try write([
            "GitHubSharedClientID": required("THREE_SHARED_CLIENT_ID"),
            "GitHubSharedKeychainGroup": keychain,
            "GitHubSharedKeychainService": service,
            "GitHubSharedLockGroup": group,
            "ShakeKitScope": "public_repo",
            "ShireworksRepository": required("GITHUB_REPOSITORY"),
            "UpdateKitAppGroup": group,
            "UpdateKitApplicationsBundleIDs": applications,
        ], to: "info.json")
        try write(["app": [group], "keychain": [keychain]], to: "groups.json")
    }
}
