import Testing
@testable import CifrasCore

@Suite struct LiveTests {
    @Test func defaultKeysRoundTrip() {
        let c = PedalConfig()
        #expect(PedalConfig.decodeKeys(c.encodeKeys()) == c.keys)
        #expect(PedalConfig.decodeKeys(nil) == PedalConfig.defaultKeys)
        #expect(PedalConfig.decodeKeys("1=NEXT_SONG;x=NEXT_PAGE;2=NADA") == [1: .nextSong])
    }

    @Test func pedalFiresOnDownAndDebounces() {
        var p = PedalDecider()
        #expect(p.handle(key: PedalConfig.pageDown, phase: .down, now: 10) == .init(handled: true, action: .nextPage))
        #expect(p.handle(key: PedalConfig.pageDown, phase: .down, now: 10.1).action == nil)   // toque duplo
        #expect(p.handle(key: PedalConfig.pageDown, phase: .down, now: 10.4).action == .nextPage)
        #expect(p.handle(key: 9999, phase: .down, now: 11).handled == false)
    }

    @Test func holdChangesSong() {
        var p = PedalDecider(config: { var c = PedalConfig(); c.holdChangesSong = true; return c }())
        _ = p.handle(key: PedalConfig.pageDown, phase: .down, now: 0)
        #expect(p.handle(key: PedalConfig.pageDown, phase: .up, now: 0.2).action == .nextPage)
        _ = p.handle(key: PedalConfig.pageUp, phase: .down, now: 5)
        _ = p.handle(key: PedalConfig.pageUp, phase: .repeatDown, now: 5.5)
        #expect(p.handle(key: PedalConfig.pageUp, phase: .up, now: 5.9).action == .prevSong)
    }

    @Test func bpmTap() {
        var t = BpmTap()
        #expect(t.tap(at: 0) == nil)
        #expect(t.tap(at: 0.5) == 120)
        #expect(t.tap(at: 1.0) == 120)
        #expect(t.tap(at: 10) == nil)            // passou de 2,5 s: recomeça
        #expect(t.tap(at: 10.01) == 300)         // limitado a 300
        var slow = BpmTap()
        _ = slow.tap(at: 0)
        #expect(slow.tap(at: 2.4) == 25)
        #expect(Metronome.interval(bpm: 120) == 0.5 && Metronome.isAccent(beat: 4) && !Metronome.isAccent(beat: 5))
    }
}
