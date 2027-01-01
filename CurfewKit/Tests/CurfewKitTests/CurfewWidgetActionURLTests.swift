@testable import CurfewKit
import Foundation
import Testing

struct CurfewWidgetActionURLTests {
    @Test("Builds the exact flavor-scoped URL for requesting more time")
    func buildsExpectedURL() {
        #expect(
            CurfewWidgetActionURL.moreTimeURL(for: .production).absoluteString
                == "curfew://more-time"
        )
        #expect(
            CurfewWidgetActionURL.moreTimeURL(for: .development).absoluteString
                == "curfew-dev://more-time"
        )
    }

    @Test("Accepts only the exact flavor-scoped more-time URL")
    func parsesStrictly() throws {
        #expect(
            try CurfewWidgetActionURL.action(
                from: #require(URL(string: "curfew://more-time")),
                flavor: .production
            ) == .moreTime
        )
        #expect(
            try CurfewWidgetActionURL.action(
                from: #require(URL(string: "curfew-dev://more-time")),
                flavor: .development
            ) == .moreTime
        )

        let rejected = [
            "curfew-dev://more-time",
            "curfew://other",
            "curfew://more-time/extra",
            "curfew://more-time?minutes=60",
            "curfew://more-time#section",
            "curfew://user@more-time",
            "curfew://more-time:80",
            "https://thecurfew.app/more-time"
        ]
        for raw in rejected {
            let url = try #require(URL(string: raw))
            #expect(CurfewWidgetActionURL.action(from: url, flavor: .production) == nil)
        }
    }
}
