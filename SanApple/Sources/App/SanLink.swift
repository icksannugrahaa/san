#if !APPSTORE
import Foundation

/// Links that open a page of the SAN window, from the website or a README:
/// `san://plans`, `san://cloud`, `san://sanbots`, `san://hire`.
/// A link only ever opens a page: it never changes a setting, runs a Sandroid or sends anything.
enum SanLink {
    static let scheme = "san"

    /// The page a link opens, or nil when it isn't one of SAN's links.
    static func page(for url: URL) -> HubPage? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        // san://plans and san:plans both name the page.
        let name = (url.host ?? url.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        switch name {
        case "plans", "offers", "pricing": return .plans
        case "cloud":                      return .sandroidsCloud
        case "sanbots", "team", "hire":     return .sandroidsTeam
        case "results":                    return .sandroidsResults
        case "memory":                     return .memorySearch
        default:                           return nil
        }
    }
}
#endif
