import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class BotQAvatarLoader {
    private(set) var images: [String: UIImage] = [:]

    @ObservationIgnored
    private var etags: [String: String] = [:]

    @ObservationIgnored
    private var inFlight: Set<String> = []

    @ObservationIgnored
    private let client: BotQClient

    init(client: BotQClient = BotQClient()) {
        self.client = client
    }

    func image(for profileID: String) -> UIImage? {
        images[profileID]
    }

    func loadAvatar(
        for profile: BotQProfile,
        connection: BotQConnection,
        forceRefresh: Bool = false
    ) async {
        guard profile.hasAvatar else {
            images.removeValue(forKey: profile.id)
            etags.removeValue(forKey: profile.id)
            return
        }

        if !forceRefresh {
            if let existingETag = etags[profile.id],
               let serverETag = profile.avatarETag,
               existingETag == serverETag,
               images[profile.id] != nil {
                return
            }
            if images[profile.id] != nil && profile.avatarETag == nil {
                return
            }
        }

        guard !inFlight.contains(profile.id) else { return }
        inFlight.insert(profile.id)
        defer { inFlight.remove(profile.id) }

        let knownETag = etags[profile.id]
        do {
            let result = try await client.fetchAvatar(
                connection: connection,
                profileID: profile.id,
                etag: knownETag
            )
            switch result {
            case .image(let data, let newETag):
                if let decoded = UIImage(data: data) {
                    images[profile.id] = decoded
                    if let tag = newETag ?? profile.avatarETag {
                        etags[profile.id] = tag
                    }
                }
            case .notModified:
                break
            case .notFound:
                images.removeValue(forKey: profile.id)
                etags.removeValue(forKey: profile.id)
            }
        } catch {
            // Leave any previously cached avatar intact on transient network failure.
        }
    }

    func clearAll() {
        images.removeAll()
        etags.removeAll()
        inFlight.removeAll()
    }
}
