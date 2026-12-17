import Foundation
import HealthKit

/// Reads Apple Watch ECGs from the Health app. The watch records; Health syncs it to the iPhone.
/// Read-only: the app never writes to Health.
final class HealthKitECGSource: ECGSource {
    let device = RecordingDevice.appleWatch
    private let store = HKHealthStore()

    func prepare() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw ECGSourceError.healthUnavailable }
        try await store.requestAuthorization(toShare: [], read: [HKObjectType.electrocardiogramType()])
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        try await withThrowingTaskGroup(of: ECGRecording?.self) { group in
            group.addTask { try await self.waitForRecording(after: date) }
            group.addTask {
                try await Task.sleep(for: timeout)
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Watches Health live, so a recording is picked up as soon as the watch syncs it.
    private func waitForRecording(after date: Date) async throws -> ECGRecording? {
        let predicate = HKQuery.predicateForSamples(withStart: date, end: nil, options: .strictStartDate)
        let query = HKAnchoredObjectQueryDescriptor(predicates: [.electrocardiogram(predicate)], anchor: nil)
        for try await update in query.results(for: store) {
            if let latest = update.addedSamples.max(by: { $0.startDate < $1.startDate }) {
                return try await makeRecording(from: latest)
            }
        }
        return nil
    }

    private func makeRecording(from ecg: HKElectrocardiogram) async throws -> ECGRecording {
        var samples: [Float] = []
        samples.reserveCapacity(ecg.numberOfVoltageMeasurements)
        for try await measurement in HKElectrocardiogramQueryDescriptor(ecg).results(for: store) {
            if let quantity = measurement.quantity(for: .appleWatchSimilarToLeadI) {
                samples.append(Float(quantity.doubleValue(for: .volt()) * 1000))
            }
        }
        let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())
        let model = [ecg.device?.name, ecg.device?.hardwareVersion].compactMap { $0 }.joined(separator: " · ")
        return ECGRecording(
            id: ecg.uuid,
            device: .appleWatch,
            deviceModel: model.isEmpty ? "Apple Watch" : model,
            startDate: ecg.startDate,
            channels: [ECGChannel(
                lead: .i,
                waveform: Waveform(samples: samples, sampleRate: ecg.samplingFrequency?.doubleValue(for: .hertz()) ?? 512)
            )],
            deviceInterpretation: DeviceInterpretation(
                rhythm: DeviceRhythm(ecg.classification),
                heartRate: ecg.averageHeartRate?.doubleValue(for: beatsPerMinute)
            )
        )
    }
}

private extension DeviceRhythm {
    init(_ classification: HKElectrocardiogram.Classification) {
        switch classification {
        case .sinusRhythm: self = .sinusRhythm
        case .atrialFibrillation: self = .atrialFibrillation
        case .inconclusiveLowHeartRate: self = .inconclusiveLowHeartRate
        case .inconclusiveHighHeartRate: self = .inconclusiveHighHeartRate
        case .inconclusivePoorReading: self = .inconclusivePoorReading
        case .inconclusiveOther, .unrecognized: self = .inconclusiveOther
        case .notSet: self = .notSet
        @unknown default: self = .inconclusiveOther
        }
    }
}
