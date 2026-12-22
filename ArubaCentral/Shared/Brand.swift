import SwiftUI

/// Everything that makes the app one organization's: name, logo and accent color.
/// To rebrand, add another value and point `current` at it; screens never name a brand color.
struct Brand {
    let organization: String
    let logoAsset: String
    let accentLight: UInt32
    let accentDark: UInt32

    static let current: Brand = .bartlett

    /// Blue from the district crest. The crest's red stays inside the logo: elsewhere in this app,
    /// red means something is wrong.
    static let bartlett = Brand(
        organization: "Bartlett City Schools",
        logoAsset: "BrandLogo",
        accentLight: 0x0047B9,
        accentDark: 0x8FB6FF
    )
}

/// The organization's logo. In dark mode it sits on a white plate, because its blue lettering
/// can't be read on a dark background.
struct BrandLogoView: View {
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(Brand.current.logoAsset)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .padding(colorScheme == .dark ? height * 0.08 : 0)
            .background {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: height * 0.2, style: .continuous).fill(.white)
                }
            }
            .accessibilityLabel(Brand.current.organization)
    }
}

#Preview {
    BrandLogoView(height: 120).padding()
}
