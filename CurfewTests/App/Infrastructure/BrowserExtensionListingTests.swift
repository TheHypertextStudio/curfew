@testable import Curfew
import Foundation
import Testing

struct BrowserExtensionListingTests {
    @Test("A build with the extension's ID links to its Chrome Web Store page")
    func linksToListing() {
        let id = String(repeating: "abcdefgp", count: 4)
        #expect(
            BrowserExtensionListing.url(extensionID: id)?.absoluteString
                == "https://chromewebstore.google.com/detail/\(id)"
        )
    }

    @Test(
        "A build without a usable ID has no page to open",
        arguments: ["", "abc", "$(EXTENSION_ID)"]
    )
    func hidesMissingListing(id: String) {
        #expect(BrowserExtensionListing.url(extensionID: id) == nil)
    }

    @Test("Chrome settings stay hidden until people can add the extension")
    func hidesChromeSettingsWithoutListing() throws {
        let listing = try #require(
            BrowserExtensionListing.url(extensionID: String(repeating: "abcdefgp", count: 4))
        )
        #expect(!BrowserExtensionListing.showsChromeSettings(setupIsComplete: false, listing: nil))
        #expect(BrowserExtensionListing.showsChromeSettings(
            setupIsComplete: false,
            listing: listing
        ))
        #expect(BrowserExtensionListing.showsChromeSettings(setupIsComplete: true, listing: nil))
    }
}
