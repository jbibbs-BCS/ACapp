import Foundation

/// Which Central troubleshooting API a switch answers to.
enum SwitchPlatform: String, Equatable {
    case cx
    case aosS = "aos-s"

    /// Central lists no per-port power for CX switches and answers "not found" for their port
    /// history, however it is asked (checked on a 6200F and 6300M stack and a standalone 6200F).
    var hasPortReadings: Bool { self != .cx }

    /// Central's own name for the platform, when the switch page has it.
    init?(switchType: String?) {
        switch switchType?.lowercased() {
        case "cx":            self = .cx
        case "pvos", "aos-s": self = .aosS
        default:              return nil
        }
    }

    /// Read from the model number ("AS-2930F", "CX 6300M 24-port"). Nil when it isn't a known
    /// family, so actions stay hidden rather than going to the wrong API.
    init?(model: String) {
        guard let match = model.range(of: #"(?<![0-9])[0-9]{4,5}(?![0-9])"#, options: .regularExpression)
        else { return nil }
        switch model[match] {
        case "2530", "2540", "2920", "2930", "3810", "5406", "5412":
            self = .aosS
        case "4100", "6000", "6100", "6200", "6300", "6400",
             "8100", "8320", "8325", "8360", "8400", "9300", "10000":
            self = .cx
        default:
            return nil
        }
    }
}

enum PortBounceKind: String, Identifiable, Equatable {
    case link  = "portBounce"
    case power = "poeBounce"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .link:  return "Bounce Port"
        case .power: return "Bounce PoE"
        }
    }

    var effect: String {
        switch self {
        case .link:  return "The link goes down and comes back. Everything connected through this port drops briefly."
        case .power: return "PoE power is cut and restored. A device powered by this port restarts."
        }
    }
}

enum PortBounceOutcome: Equatable {
    case bounced
    /// Central accepted the request but hadn't reported a result when the app stopped waiting.
    case unconfirmed
}

/// The switch a bounce is sent to.
struct PortBounceTarget: Equatable {
    let deviceId: String        // stack ID for stacks, serial otherwise
    let switchName: String
    let platform: SwitchPlatform
    /// Ports Central lists as uplinks.
    let uplinks: Set<String>

    init?(_ sw: CentralSwitch, vitals: SwitchVitals? = nil) {
        guard let platform = SwitchPlatform(switchType: vitals?.switchType) ?? SwitchPlatform(model: sw.model) else {
            return nil
        }
        self.uplinks = vitals?.uplinks ?? []
        self.deviceId   = sw.stackId ?? sw.serial
        self.switchName = sw.name
        self.platform   = platform
    }
}

extension PortBounceTarget {
    /// Why bouncing this port needs care, or nil for an ordinary port.
    func warning(for port: SwitchInterface) -> String? {
        uplinks.contains(port.portId) ? SwitchInterface.uplinkWarning : port.bounceWarning
    }
}

extension SwitchInterface {
    static let uplinkWarning = "This looks like an uplink to network equipment. Interrupting it could take other devices offline, "
        + "including your own connection to Central."

    /// The device on the other end is network equipment.
    var isUplink: Bool {
        let role = (neighbourRole ?? "").lowercased().filter(\.isLetter)
        return role.contains("switch") || role.contains("gateway") || role.contains("router")
    }

    /// Why bouncing this port could affect more than one device, or nil for an ordinary port.
    var bounceWarning: String? {
        // Letters only, so "Access Point" and "ACCESS_POINT" read the same.
        let role = (neighbourRole ?? "").lowercased().filter(\.isLetter)
        if isUplink { return Self.uplinkWarning }
        if role.contains("accesspoint") || role == "ap" {
            return "An access point is connected here. Its Wi-Fi clients will drop."
        }
        if let vlans = allowedVlanIds, vlans.count > 1 {
            return "This port carries \(vlans.count) VLANs, so it may be an uplink."
        }
        return nil
    }
}
