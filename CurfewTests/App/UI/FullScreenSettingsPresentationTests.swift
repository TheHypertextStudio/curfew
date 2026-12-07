@testable import Curfew
@testable import CurfewKit
import Testing

struct FullScreenSettingsPresentationTests {
    @Test("Every FullScreenLockoutMode has distinct sentence-cased title and detail")
    func modeCopyIsDistinctAndSentenceCased() {
        let titles = FullScreenLockoutMode.allCases.map(\.settingsTitle)
        let details = FullScreenLockoutMode.allCases.map(\.settingsDetail)

        #expect(Set(titles).count == FullScreenLockoutMode.allCases.count)
        #expect(Set(details).count == FullScreenLockoutMode.allCases.count)
        for title in titles {
            #expect(!title.isEmpty)
            #expect(title.first?.isUppercase == true)
            #expect(!title.contains("!"))
        }
        for detail in details {
            #expect(!detail.isEmpty)
            #expect(detail.first?.isUppercase == true)
            #expect(!detail.contains("!"))
        }
    }
}
