import Foundation

enum AppGroup {
    static let id = "group.com.orchard.ios"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }
}
