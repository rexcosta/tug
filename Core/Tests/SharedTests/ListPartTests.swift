import Shared
import Testing
import TestSupport

@MainActor @Suite struct ListPartTests {
    @Test(arguments: [
        (0, nil, nil), (1, nil, "1 event can’t be read"), (2, nil, "2 events can’t be read"),
        (0, "events.json", nil), (1, "events.json", "1 event in events.json can’t be read"), (2, "events.json", "2 events in events.json can’t be read"),
    ])
    func theLineSaysHowManyEntriesTugCanNotRead(count: Int, file: String?, text: String?) {
        #expect(spoken(in: draw(UnreadableLine(count, "event", in: file))).first { $0.hasSuffix("can’t be read") } == text)
    }
}
