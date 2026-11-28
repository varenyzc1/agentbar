import AppKit
import SwiftUI

struct QuotaProviderLogo: View {
    @Environment(\.colorScheme) private var colorScheme
    let provider: AgentBarQuotaProvider

    private static let images: [String: NSImage] = {
        let names = AgentBarQuotaProvider.allCases.map { $0.rawValue.lowercased() }
        var images: [String: NSImage] = [:]
        for name in names {
            let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "ProviderIcons")
                ?? Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "ProviderIcons")
            if let url { images[name] = NSImage(contentsOf: url) }
        }
        return images
    }()

    var body: some View {
        Group {
            let name = provider.rawValue.lowercased()
            if let image = Self.images[name] {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .foregroundStyle(AgentBarStyle.primaryText(colorScheme))
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}
