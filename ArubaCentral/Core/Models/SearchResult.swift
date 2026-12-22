import Foundation

enum SearchResult: Identifiable {
    case ap(AccessPoint)
    case switch_(CentralSwitch)
    case client(CentralClient)
    case site(Site)

    var id: String {
        switch self {
        case .ap(let ap):         return "ap-\(ap.serial)"
        case .switch_(let sw):    return "sw-\(sw.serial)"
        case .client(let client): return "cl-\(client.macAddress)"
        case .site(let site):     return "site-\(site.id)"
        }
    }

    var displayName: String {
        switch self {
        case .ap(let ap):         return ap.name
        case .switch_(let sw):    return sw.name
        case .client(let client): return client.name ?? client.ipAddress ?? client.macAddress
        case .site(let site):     return site.name
        }
    }

    var systemImage: String {
        switch self {
        case .ap:      return "wifi"
        case .switch_: return "rectangle.connected.to.line.below"
        case .client:  return "person.circle"
        case .site:    return "building.2"
        }
    }

    var siteName: String {
        switch self {
        case .ap(let ap):         return ap.siteName ?? ""
        case .switch_(let sw):    return sw.siteName ?? ""
        case .client(let client): return client.siteName ?? ""
        case .site(let site):     return site.name
        }
    }

    /// Secondary line for the search results list.
    var subtitle: String {
        switch self {
        case .client(let client):
            return Self.joined([client.siteName, client.ipAddress, client.clientOperatingSystem])
        case .ap(let ap):
            return Self.joined([ap.siteName, ap.model])
        case .switch_(let sw):
            return Self.joined([sw.siteName, sw.stackId == nil ? sw.model : "\(sw.model) stack"])
        case .site(let site):
            return "\(site.deviceCount) devices, \(site.clientCount) clients"
        }
    }

    private static func joined(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
