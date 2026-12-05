import AppKit
import SwiftUI

struct QuotaProviderLogo: View {
    @Environment(\.colorScheme) private var colorScheme
    let provider: AgentBarQuotaProvider
    var side: CGFloat = 20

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

    static func sourceImage(for provider: AgentBarQuotaProvider) -> NSImage? {
        images[provider.rawValue.lowercased()]
    }

    static func menuBarImage(for provider: AgentBarQuotaProvider) -> NSImage? {
        guard let source = images[provider.rawValue.lowercased()] else { return nil }
        guard let image = source.copy() as? NSImage else { return source }
        image.isTemplate = true
        image.size = NSSize(width: 12, height: 12)
        return image
    }

    var body: some View {
        Group {
            let name = provider.rawValue.lowercased()
            if let image = Self.images[name] {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: side, height: side)
                    .foregroundStyle(AgentBarStyle.primaryText(colorScheme))
            }
        }
        .frame(width: side + 2, height: side + 2)
        .accessibilityHidden(true)
    }
}
