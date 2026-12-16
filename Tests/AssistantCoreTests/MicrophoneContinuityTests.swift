import Testing
@testable import AssistantCore

struct MicrophoneContinuityTests {
    @Test func delayedSetupNotificationDoesNotEndListening() {
        var stream = MicrophoneContinuity(selected: 112)
        for delivering in [false, true, false, false, true] {
            #expect(stream.check(input: 112, authorized: true, running: true,
                                 compatible: true, delivering: delivering) == .keep)
        }
    }

    @Test(arguments: [true, false])
    func canRebuildOnceBeforeDelivery(formatChanged: Bool) {
        var stream = MicrophoneContinuity(selected: 112)
        #expect(stream.check(input: 112, authorized: true, running: formatChanged,
                             compatible: !formatChanged, delivering: false) == .rebuild)
        #expect(stream.check(input: 112, authorized: true, running: true,
                             compatible: true, delivering: false) == .keep)
        #expect(stream.check(input: 112, authorized: true, running: false,
                             compatible: false, delivering: false) == .interrupted)
    }

    @Test(arguments: [true, false])
    func neverStitchTwoRecordings(delivering: Bool) {
        var stream = MicrophoneContinuity(selected: 112)
        #expect(stream.check(input: 112, authorized: true, running: true,
                             compatible: true, delivering: true) == .keep)
        #expect(stream.check(input: 112, authorized: true, running: false,
                             compatible: true, delivering: delivering) == .interrupted)
        #expect(stream.check(input: 112, authorized: true, running: true,
                             compatible: false, delivering: delivering) == .interrupted)
    }

    @Test(arguments: [true, false])
    func inputAndPermissionMustStillMatch(running: Bool) {
        var stream = MicrophoneContinuity(selected: 112)
        #expect(stream.check(input: 60, authorized: true, running: running,
                             compatible: true, delivering: true) == .differentInput)
        #expect(stream.check(input: 112, authorized: false, running: running,
                             compatible: true, delivering: false) == .unauthorized)
        for unknown in [nil, UInt32(0)] {
            #expect(stream.check(input: unknown, authorized: true, running: running,
                                 compatible: true, delivering: false) == .unavailable)
        }
    }
}
