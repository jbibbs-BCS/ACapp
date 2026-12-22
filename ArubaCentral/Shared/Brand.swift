import SwiftUI

/// Everything that makes the app one organization's: name, logo and accent color.
/// To rebrand, add another value and point `current` at it; screens never name a brand color.
struct Brand {
    let organization: String
    let logoAsset: String
    /// Small square mark, matching the app icon.
    let markAsset: String
    let accentLight: UInt32
    let accentDark: UInt32

    static let current: Brand = .bartlett

    /// Blue from the district crest. The crest's red stays inside the logo: elsewhere in this app,
    /// red means something is wrong.
    static let bartlett = Brand(
        organization: "Bartlett City Schools",
        logoAsset: "BrandLogo",
        markAsset: "BrandMark",
        accentLight: 0x0047B9,
        accentDark: 0x8FB6FF
    )
}

/// The organization's logo. The asset has its own dark version with white lettering, so it can sit
/// directly on either background.
struct BrandLogoView: View {
    let height: CGFloat

    var body: some View {
        Image(Brand.current.logoAsset)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityLabel(Brand.current.organization)
    }
}

/// The app icon's mark for use in headers. It carries its own background, so it looks the same in
/// light and dark mode.
struct BrandMarkView: View {
    let size: CGFloat

    var body: some View {
        Image(Brand.current.markAsset)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityLabel(Brand.current.organization)
    }
}

#Preview {
    VStack(spacing: 24) {
        BrandLogoView(height: 120)
        BrandMarkView(size: 64)
    }
    .padding()
}
