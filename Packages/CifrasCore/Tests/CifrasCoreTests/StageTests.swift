import Foundation
import Testing
@testable import CifrasCore

@Suite struct StageTests {
    @Test func messageRoundTripsAndAcceptsAndroidJson() throws {
        let content = ChordSheetTextParser.parse("Am G\nOlá mundo").content
        let m = StageMessage(title: "Música", artist: "Banda", key: "Am", info: "Capo 2", content: content, scroll: 0.25, position: "3/12 · Culto")
        let line = try m.line()
        #expect(line.last == 10)
        #expect(StageMessage.decode(line: line.dropLast()) == m)
        // O Android omite o que está no padrão.
        let android = Data(#"{"title":"Só título"}"#.utf8)
        #expect(StageMessage.decode(line: android) == StageMessage(title: "Só título"))
        let score = Data(#"{"title":"P","scoreTitle":"Ave Maria","page":2,"scroll":0.5}"#.utf8)
        #expect(StageMessage.decode(line: score)?.page == 2)
        #expect(StageMessage.decode(line: Data("lixo".utf8)) == nil)
    }

    @Test func lineBufferSplitsChunks() {
        var b = StageLineBuffer()
        #expect(b.append(Data("{\"a\":1}\n{\"b".utf8)).count == 1)
        let rest = b.append(Data("\":2}\n\n".utf8))
        #expect(rest.map { String(decoding: $0, as: UTF8.self) } == ["{\"b\":2}"])
        #expect(b.append(Data("x".utf8)).isEmpty)
    }

    @Test func addressParsing() {
        #expect(StageAddress.parse(" 192.168.0.12:41234 ")?.port == 41234)
        #expect(StageAddress.parse("192.168.0.12") == nil && StageAddress.parse("a:0") == nil && StageAddress.parse(":80") == nil)
        #expect(StageAddress.parse("a:70000") == nil)
    }

    @Test func autoBackupIntervals() {
        let day: Int64 = 24 * 3600 * 1000
        #expect(AutoBackup.due(last: nil, now: 5, interval: .weekly))
        #expect(!AutoBackup.due(last: 0, now: day - 1, interval: .daily) && AutoBackup.due(last: 0, now: day, interval: .daily))
        #expect(!AutoBackup.due(last: 0, now: 6 * day, interval: .weekly) && AutoBackup.due(last: 0, now: 7 * day, interval: .weekly))
        #expect(AutoBackup.due(last: 10, now: 10, interval: .always))
        #expect(!AutoBackup.localDue(last: 0, now: 19 * 3600 * 1000) && AutoBackup.localDue(last: 0, now: 20 * 3600 * 1000))
    }
}
