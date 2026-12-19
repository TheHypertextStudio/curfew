@testable import CurfewKit
import Foundation
import Testing

@Suite("Work block context")
struct WorkBlockContextTests {
    @Test("A calendar event's notes become details and its links become required sites")
    func calendarEvent() {
        let context = WorkBlockContext.calendarEvent(
            title: "Snorkel sync",
            notes: "Agenda in https://docs.google.com/document/d/abc/edit and "
                + "the repo at github.com/snorkel. Not a link: hello@",
            url: URL(string: "https://meet.google.com/xyz-abcd-efg")
        )
        #expect(context.title == "Snorkel sync")
        #expect(context.details.hasPrefix("Agenda in"))
        let origins = Set(context.requiredSites.map(\.origin))
        #expect(origins.contains("https://docs.google.com"))
        #expect(origins.contains("https://meet.google.com"))
        #expect(origins.contains("https://github.com"))
    }

    @Test("An event without notes or a link has only its title")
    func calendarEventWithoutNotes() {
        let context = WorkBlockContext.calendarEvent(title: "Write", notes: nil, url: nil)
        #expect(context == WorkBlockContext(title: "Write"))
    }

    @Test("A mail or file link is not a site")
    func nonWebLinks() {
        let context = WorkBlockContext.calendarEvent(
            title: "Write", notes: "mailto:a@b.com file:///tmp/x", url: nil
        )
        #expect(context.requiredSites.isEmpty)
    }

    @Test("A Docket task's description becomes the details")
    func docketTask() {
        let context = WorkBlockContext.docketTask(title: "Ship", description: "Finish the judge")
        #expect(context.details == "Finish the judge")
        #expect(WorkBlockContext.docketTask(title: "Ship", description: nil).details == "")
    }

    @Test("A snapshot from before descriptions existed still decodes")
    func legacySnapshotTask() throws {
        let data = Data(#"{"id":"t","title":"Ship"}"#.utf8)
        let task = try JSONDecoder().decode(BrowserVisibleTask.self, from: data)
        #expect(task.description == nil)
    }
}
