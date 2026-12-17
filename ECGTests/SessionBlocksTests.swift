import Foundation
import Testing
@testable import ECG

/// Which block of the session screen lights up, and which ones wait for it.
struct SessionBlocksTests {
    private func states(
        _ stage: SessionModel.Stage,
        check: [SignalLayer: CheckRowState] = [:],
        failedResultLayer: SignalLayer? = nil,
        moving: Bool = false
    ) -> [SessionBlock: SessionBlockState] {
        SessionBlocks.states(stage: stage, check: check, failedResultLayer: failedResultLayer, moving: moving)
    }

    private func highlighted(_ states: [SessionBlock: SessionBlockState]) -> [SessionBlock] {
        SessionBlock.allCases.filter { states[$0] == .needsFixing }
    }

    @Test func theCheckFillsInLive() {
        let result = states(.checking, check: [.received: .passed, .looksLikeECG: .checking, .electrodes: .waiting])
        #expect(result == [.vest: .working, .heartbeat: .checking, .sensors: .waiting, .movement: .working])
    }

    @Test func beforeTheVestConnectsEverythingWaits() {
        let result = states(.checking, check: [.received: .checking, .looksLikeECG: .waiting, .electrodes: .waiting])
        #expect(result == [.vest: .checking, .heartbeat: .waiting, .sensors: .waiting, .movement: .waiting])
    }

    @Test func aLooseElectrodeInTheCheckLightsUpOnlyTheSensors() {
        let result = states(.checking, check: [.received: .passed, .looksLikeECG: .passed, .electrodes: .failed])
        #expect(highlighted(result) == [.sensors])
    }

    @Test func aPassedCheckIsAllWorking() {
        let result = states(.ready, check: [.received: .passed, .looksLikeECG: .passed, .electrodes: .passed])
        #expect(result.values.allSatisfy { $0 == .working })
    }

    @Test func recordingIsAllWorking() {
        #expect(states(.recording).values.allSatisfy { $0 == .working })
        #expect(states(.checkingResult).values.allSatisfy { $0 == .working })
    }

    @Test func lostContactLightsUpTheSensorsAndTheHeartbeatWaits() {
        let result = states(.signalLost(.sensors([.la])))
        #expect(result == [.sensors: .needsFixing, .heartbeat: .waiting, .vest: .working, .movement: .working])
    }

    @Test func aLostConnectionLightsUpTheVestAndTheRestWait() {
        let result = states(.signalLost(.connection))
        #expect(result == [.vest: .needsFixing, .sensors: .waiting, .heartbeat: .waiting, .movement: .waiting])
    }

    @Test func movementWhileRecordingLightsUpOnlyTheMovement() {
        let result = states(.recording, moving: true)
        #expect(highlighted(result) == [.movement])
        #expect(result.values.filter { $0 == .working }.count == 3)
    }

    @Test func aRecordingThatCanNotBeUsedLightsUpItsBlock() {
        #expect(highlighted(states(.failed, failedResultLayer: .electrodes)) == [.sensors])
        #expect(highlighted(states(.failed, failedResultLayer: .looksLikeECG)) == [.heartbeat])
        #expect(highlighted(states(.failed, failedResultLayer: .received)) == [.vest])
    }
}

/// What the Live Activity shows at each point of the recording.
struct CheckActivityContentTests {
    private let now = Date(timeIntervalSince1970: 1_000)

    private func state(_ stage: SessionModel.Stage, moving: Bool = false, elapsed: Int = 20) -> CheckActivityAttributes.ContentState? {
        CheckActivityContent.state(stage: stage, isMoving: moving, elapsed: elapsed, total: 60, childName: "Ish", now: now)
    }

    @Test func nothingShowsBeforeTheRecordingStarts() {
        #expect(state(.checking) == nil)
        #expect(state(.ready) == nil)
    }

    @Test func aCalmRecordingCountsDownOverTheWholeRecording() throws {
        let calm = try #require(state(.recording, elapsed: 20))
        #expect(calm.countdown == now.addingTimeInterval(-20)...now.addingTimeInterval(40))
        #expect(!calm.needsAttention)
        #expect(calm.title == "Recording")
    }

    @Test func movementIsAWarningButTheCountdownCarriesOn() throws {
        let moving = try #require(state(.recording, moving: true, elapsed: 35))
        #expect(moving.needsAttention)
        #expect(moving.countdown?.upperBound == now.addingTimeInterval(25))
        #expect(moving.title.contains("Ish"))
    }

    @Test func aLostSignalPausesTheCountdownAndAsksForAFix() throws {
        let cases: [(SessionModel.Stage, CheckActivityAttributes.Pause)] = [(.signalLost(.sensors([.la])), .electrode),
                                                                            (.signalLost(.connection), .vest)]
        for (stage, pause) in cases {
            let lost = try #require(state(stage))
            #expect(lost.needsAttention)
            #expect(lost.countdown == nil)
            #expect(lost.pause == pause)
        }
        #expect(state(.recording, moving: true)?.pause == nil)
    }

    @Test func savingAndAStoppedRecordingHaveNoCountdown() throws {
        let saving = try #require(state(.checkingResult))
        #expect(!saving.needsAttention)
        #expect(saving.countdown == nil)
        let stopped = try #require(state(.failed))
        #expect(stopped.needsAttention)
        #expect(stopped.countdown == nil)
        #expect(stopped.pause == .stopped)
        #expect(!saving.saved)
        #expect(CheckActivityContent.saved.countdown == nil)
        #expect(!CheckActivityContent.saved.needsAttention)
        #expect(CheckActivityContent.saved.saved)
    }
}

/// Which warning on the recording screen becomes a notification while Baymo is off screen, and when.
struct SessionAlertTests {
    @Test func onlyAWarningOnTheRecordingScreenCounts() {
        #expect(SessionAlert.current(stage: .checking, isMoving: false) == nil)
        #expect(SessionAlert.current(stage: .ready, isMoving: false) == nil)
        #expect(SessionAlert.current(stage: .recording, isMoving: false) == nil)
        #expect(SessionAlert.current(stage: .checkingResult, isMoving: false) == nil)
        #expect(SessionAlert.current(stage: .recording, isMoving: true) == .moving)
        #expect(SessionAlert.current(stage: .signalLost(.sensors([.la])), isMoving: false) == .electrodes)
        #expect(SessionAlert.current(stage: .signalLost(.connection), isMoving: false) == .vestDisconnected)
        #expect(SessionAlert.current(stage: .failed, isMoving: false) == .recordingStopped)
    }

    @Test func theNotificationWaitsUntilTheWarningHasLastedTenSeconds() {
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(SessionAlertNotifier.delay(since: start, now: start) == 10)
        #expect(SessionAlertNotifier.delay(since: start, now: start.addingTimeInterval(4)) == 6)
    }

    @Test func aWarningAlreadyOlderThanTenSecondsNotifiesAlmostAtOnce() {
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(SessionAlertNotifier.delay(since: start, now: start.addingTimeInterval(10)) == 1)
        #expect(SessionAlertNotifier.delay(since: start, now: start.addingTimeInterval(45)) == 1)
    }

    @Test func everyWarningHasWordingForTheLockScreen() {
        for alert in [SessionAlert.moving, .electrodes, .vestDisconnected, .recordingStopped] {
            #expect(!alert.title(childName: "Ish").isEmpty)
            #expect(!alert.body.isEmpty)
        }
        #expect(SessionAlert.moving.title(childName: "Ish").contains("Ish"))
    }
}
