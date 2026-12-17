import Foundation
import Testing
@testable import ECG

struct SessionModelTests {
    private let healthy = DeviceStatus(
        isConnected: true,
        electrodeContact: Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) }),
        heartbeatDetected: true,
        isRecording: true
    )

    private func recording(total: Int = 10) -> SessionModel {
        var model = SessionModel(total: total)
        model.checkPassed()
        model.start()
        return model
    }

    private func ticks(_ model: inout SessionModel, _ count: Int) {
        for _ in 0..<count { model.tick() }
    }

    @Test func theCheckPassesIntoReadyThenRecording() {
        var model = SessionModel(total: 10)
        #expect(model.stage == .checking)
        model.checkPassed()
        #expect(model.stage == .ready)
        model.start()
        #expect(model.stage == .recording)
    }

    @Test func secondsMissedWhileBaymoWasPausedAreCountedAtOnce() {
        var model = recording()
        model.receive(healthy)
        model.tick(seconds: 4)
        #expect(model.elapsed == 4)
        #expect(model.stage == .recording)
        model.tick(seconds: 25)
        #expect(model.elapsed == 10)
        #expect(model.stage == .checkingResult)
        model.tick(seconds: 0)
        #expect(model.elapsed == 10)
    }

    @Test func healthyTicksCountUpAndFinishTheRecording() {
        var model = recording()
        model.receive(healthy)
        ticks(&model, 9)
        #expect(model.elapsed == 9)
        #expect(model.stage == .recording)
        model.tick()
        #expect(model.stage == .checkingResult)
    }

    @Test func aLooseElectrodeLosesTheSignalAndTheRecordingStartsAgainOnceFixed() {
        var model = recording()
        model.receive(healthy)
        ticks(&model, 4)
        var status = healthy
        status.electrodeContact?[.la] = false
        model.receive(status)
        #expect(model.stage == .signalLost(.sensors([.la])))
        #expect(model.stage != .recording)
        #expect(model.elapsed == 0)
        ticks(&model, 3)
        #expect(model.elapsed == 0)
        #expect(model.lostFor == 3)
        model.receive(healthy)
        #expect(model.stage == .recording)
        #expect(model.restarts == 1)
        #expect(model.stage == .recording)
        #expect(model.elapsed == 0)
        model.tick()
        #expect(model.elapsed == 1)
        #expect(model.lostFor == 0)
    }

    @Test func aSignalLostAtTwelveSecondsOfTwentyStartsAgainFromTheTop() async throws {
        var model = recording(total: 20)
        model.receive(healthy)
        ticks(&model, 12)
        #expect(model.total - model.elapsed == 8)
        let vest = SimulatedVestSource(settings: { SimulationSettings(stepDelay: .milliseconds(200)) })
        try await vest.startRecording(duration: .seconds(20))

        var status = healthy
        status.electrodeContact?[.ra] = false
        model.receive(status)
        model.receive(healthy)
        #expect(model.stage == .recording)
        #expect(model.restarts == 1)
        #expect(model.total - model.elapsed == 20)

        let fixedAt = Date.now
        try await vest.restartRecording(duration: .seconds(20))
        let delivered = try #require(await vest.nextRecording(after: .distantPast, timeout: .seconds(1)))
        #expect(delivered.startDate >= fixedAt.addingTimeInterval(-0.001))
        #expect(delivered.duration == 20)
    }

    @Test func anExternalVestKeepsTheAttemptUntilTheVestFinishes() {
        var model = recording()
        model.followsVest = true
        model.receive(healthy)
        ticks(&model, 4)
        var loose = healthy
        loose.electrodeContact?[.la] = false
        model.receive(loose)
        #expect(model.stage == .recording)
        #expect(model.elapsed == 4)
        model.receive(DeviceStatus(isConnected: false, isRecording: true))
        #expect(model.stage == .recording)
        ticks(&model, 20)
        #expect(model.stage == .recording)
        #expect(model.elapsed == 24)
        model.reviseTotal(30)
        #expect(model.total == 30)
        model.completeFromVest()
        #expect(model.stage == .checkingResult)
    }

    @Test func movementNeverPausesTheTimerAndClearsItself() {
        var model = recording()
        model.receive(healthy)
        ticks(&model, 3)
        var moving = healthy
        moving.movementDetected = true
        model.receive(moving)
        #expect(model.stage == .recording)
        #expect(model.isMoving)
        ticks(&model, 4)
        #expect(model.elapsed == 7)
        model.receive(healthy)
        #expect(!model.isMoving)
        model.tick()
        #expect(model.elapsed == 8)
        #expect(model.restarts == 0)
    }

    @Test func aDisconnectedVestLosesTheSignalAndStartsAgainOnceReconnected() {
        var model = recording()
        model.receive(healthy)
        ticks(&model, 3)
        model.receive(DeviceStatus(isConnected: false, isRecording: true))
        #expect(model.stage == .signalLost(.connection))
        #expect(model.elapsed == 0)
        model.receive(healthy)
        #expect(model.stage == .recording)
        #expect(model.restarts == 1)
        #expect(model.elapsed == 0)
    }

    @Test func aTwoMinuteSignalLossOffersToGiveUp() {
        var model = recording()
        model.receive(DeviceStatus(isConnected: false, isRecording: true))
        ticks(&model, 119)
        #expect(!model.offersGiveUp)
        model.tick()
        #expect(model.offersGiveUp)
    }

    @Test func restartGoesBackToTheCheck() {
        var model = recording()
        model.receive(healthy)
        ticks(&model, 4)
        model.receive(DeviceStatus(isConnected: false, isRecording: true))
        model.restart()
        #expect(model.stage == .checking)
        #expect(model.elapsed == 0)
        #expect(model.lostFor == 0)
    }

    @Test func statusBeforeRecordingChangesNothing() {
        var model = SessionModel(total: 10)
        model.receive(DeviceStatus(isConnected: false))
        #expect(model.stage == .checking)
    }
}
