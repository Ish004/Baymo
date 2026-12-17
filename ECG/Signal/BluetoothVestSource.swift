import CoreBluetooth
import Foundation
import Observation

/// Baymo's Bluetooth client for the vest simulator on the other phone.
@MainActor
@Observable
final class BluetoothVestSource: NSObject, ECGStatusReporting, ECGRecordingControl {
    struct NearbyVest: Identifiable, Hashable {
        let id: UUID
        var name: String
        var rssi: Int
    }

    let device = RecordingDevice.vest
    /// The belt does not report beats. VestSim does.
    var reportsHeartbeat: Bool { link != .physicalBelt }
    /// The belt does not report which electrodes touch the skin. VestSim does.
    var reportsElectrodeContact: Bool { link != .physicalBelt }
    private(set) var isReady = false
    private(set) var peerName = "VestSim"
    private(set) var nearby: [NearbyVest] = []
    private(set) var statusMessage = "Scan for the vest simulator."
    private(set) var isScanning = false
    private(set) var isConnecting = false
    private(set) var radioState: CBManagerState = .unknown
    private(set) var sessionFailure: String?
    /// Length announced by the peripheral, including a revision while streaming.
    private(set) var liveDuration: Int?
    /// True once this attempt has a finished recording.
    private(set) var recordingFinished = false
    /// 1–100 from the belt. Nil when the vest does not report a usable percentage.
    private(set) var batteryPercent: Int?
    /// Facilitator switch. Notifies are kept only while this is on.
    var recordsVestDebug = false
    private(set) var vestDebug = VestDebugFeed()

    private var manager: CBCentralManager?
    private let queue = DispatchQueue(label: "com.jmx.ecg.vest-central")
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connected: CBPeripheral?
    private var waveformChar: CBCharacteristic?
    private var statusChar: CBCharacteristic?
    private var controlChar: CBCharacteristic?
    private var batteryChar: CBCharacteristic?
    private var assembler = VestBLEAssembler()
    private var observers: [UUID: AsyncStream<DeviceStatus>.Continuation] = [:]
    private var latest = DeviceStatus()
    private var targetFrames = 0
    private var remoteStreaming = false
    private var previousCaptureSessionID: UInt32?
    private var startedAt: Date?
    private var finishedRecording: ECGRecording?
    private var streaming = false
    private var link: VestRadio = .simulator
    private var beltFrames: [[Int32]] = []
    private var beltStartedAt: Date?
    private var beltSeconds = 0
    private(set) var captureDemoOutcome: VestDemoOutcome?
    /// One-phone demo: scanning and pairing are acted out on this phone, with no radio.
    /// The check itself then uses `SimulatedVestSource`, so this never streams samples.
    private(set) var simulatesPairing = false
    private var simulatedVestID = UUID()

    private enum VestRadio {
        case simulator
        case physicalBelt
    }

    #if DEBUG
    /// UI snapshots only. Does not provide ECG samples or emulate a peripheral connection.
    func showUITestState(_ state: String) {
        radioState = state == "denied" ? .unauthorized : state == "poweredOff" ? .poweredOff : .poweredOn
        isScanning = state == "searching" || state == "found"
        isReady = state == "connected"
        peerName = "VEST-0783"
        statusMessage = "Searching for your vest…"
        nearby = state == "found" ? [NearbyVest(id: UUID(), name: peerName, rssi: -40)] : []
    }
    #endif

    /// Switches this source to the one-phone demo, so onboarding shows the real pairing screens without Bluetooth.
    func beginSimulatedPairing() {
        guard !simulatesPairing else { return }
        stopScan()
        simulatesPairing = true
        radioState = .poweredOn
        peerName = "BAYMO-0783"
        statusMessage = "Searching for your vest…"
    }

    private func simulateScan() {
        nearby.removeAll()
        isScanning = true
        statusMessage = "Searching for your vest…"
        let id = simulatedVestID
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.simulatesPairing, self.isScanning, !self.isReady else { return }
            self.nearby = [NearbyVest(id: id, name: self.peerName, rssi: -42)]
        }
    }

    private func simulateConnect() {
        isScanning = false
        nearby.removeAll()
        isConnecting = true
        statusMessage = "Connecting to \(peerName)…"
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, self.simulatesPairing, self.isConnecting else { return }
            self.isConnecting = false
            self.isReady = true
        }
    }

    func startScan() {
        guard !isReady, !isConnecting else { return }
        if simulatesPairing { simulateScan(); return }
        if manager == nil {
            isScanning = true
            statusMessage = "Starting Bluetooth…"
            manager = CBCentralManager(delegate: self, queue: queue)
            return
        }
        guard let manager, manager.state == .poweredOn else {
            statusMessage = "Bluetooth is unavailable."
            return
        }
        nearby.removeAll()
        peripherals.removeAll()
        isScanning = true
        statusMessage = "Scanning for your vest…"
        // The belt does not advertise its service UUID, so the scan cannot filter on it.
        manager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    func stopScan() {
        if !simulatesPairing { manager?.stopScan() }
        isScanning = false
    }

    func connect(_ id: UUID) {
        if simulatesPairing {
            if id == simulatedVestID { simulateConnect() }
            return
        }
        guard let peripheral = peripherals[id] else { return }
        stopScan()
        assembler = VestBLEAssembler()
        beltFrames.removeAll()
        beltStartedAt = nil
        beltSeconds = 0
        finishedRecording = nil
        captureDemoOutcome = nil
        sessionFailure = nil
        connected = peripheral
        peerName = nearby.first { $0.id == id }?.name ?? VestBLE.advertisedName
        link = peerName == PhysicalBelt.advertisedName ? .physicalBelt : .simulator
        statusMessage = "Connecting to \(peerName)…"
        isReady = false
        isConnecting = true
        manager?.connect(peripheral, options: nil)
    }

    func disconnect() {
        interruptForBackground()
    }

    func interruptForBackground() {
        stopScan()
        isConnecting = false
        let captureInProgress = targetFrames > 0 || (link == .physicalBelt && streaming && finishedRecording == nil)
        if let peripheral = connected {
            manager?.cancelPeripheralConnection(peripheral)
        }
        connected = nil
        waveformChar = nil
        statusChar = nil
        controlChar = nil
        batteryChar = nil
        batteryPercent = nil
        isReady = false
        streaming = false
        link = .simulator
        beltFrames.removeAll()
        beltStartedAt = nil
        beltSeconds = 0
        finishedRecording = nil
        captureDemoOutcome = nil
        if captureInProgress {
            sessionFailure = "Recording interrupted. Reconnect and start a new recording."
        }
        targetFrames = 0
        remoteStreaming = false
        liveDuration = nil
        recordingFinished = false
        statusMessage = "Disconnected"
        publish(DeviceStatus())
    }

    func prepare() async throws {
        guard isReady else {
            throw VestLinkError.invalid(link == .physicalBelt ? "Connect the ECG vest first." : "Connect the Bluetooth vest simulator first.")
        }
        if let sessionFailure { throw VestLinkError.invalid(sessionFailure) }
    }

    func startRecording(duration: Duration) async throws {
        try await prepare()
        let seconds = Int(duration.inSeconds.rounded(.up))
        guard (1...Int(VestBLE.maximumDuration)).contains(seconds) else {
            throw VestLinkError.invalid("Unsupported recording duration.")
        }
        if link == .physicalBelt {
            guard connected != nil else { throw VestLinkError.invalid("Connect the ECG vest first.") }
            beginBeltCapture(seconds: seconds)
            publishStatus()
            return
        }
        guard let peripheral = connected, let controlChar else {
            throw VestLinkError.invalid("Connect the Bluetooth vest simulator first.")
        }
        beginCapture(seconds: seconds)
        let packet = VestBLEPacket.encodeControl(VestBLEPacket.Control(command: .start, durationSeconds: UInt16(seconds)))
        peripheral.writeValue(packet, for: controlChar, type: .withoutResponse)
        publishStatus()
    }

    /// Capture state is independent of the radio so packet-order edge cases can be tested.
    func beginCapture(seconds: Int) {
        vestFlowTrace("BLE begin capture seconds=\(seconds)")
        previousCaptureSessionID = assembler.sessionId
        assembler = VestBLEAssembler()
        finishedRecording = nil
        captureDemoOutcome = nil
        sessionFailure = nil
        recordingFinished = false
        remoteStreaming = false
        liveDuration = seconds
        targetFrames = seconds * Int(VestBLE.sampleRateHz)
        startedAt = Date()
        streaming = true
    }

    /// The belt is already notifying. This only starts keeping samples.
    func beginBeltCapture(seconds: Int, at time: Date = .now) {
        link = .physicalBelt
        beltFrames.removeAll()
        beltStartedAt = time
        beltSeconds = seconds
        finishedRecording = nil
        sessionFailure = nil
        recordingFinished = false
        liveDuration = seconds
        streaming = true
        targetFrames = 0
        remoteStreaming = false
        startedAt = time
    }

    /// Samples that arrive before `beginBeltCapture` are ignored. A late packet closes the recording.
    func receiveBeltPacket(_ data: Data, at time: Date = .now) {
        let frames = PhysicalBelt.decode(data)
        if recordsVestDebug { vestDebug.noteWaveform(data, frames: frames, at: time) }
        guard link == .physicalBelt, streaming, finishedRecording == nil, let start = beltStartedAt, beltSeconds > 0 else { return }
        if time.timeIntervalSince(start) >= Double(beltSeconds) {
            finishBeltCapture()
            return
        }
        guard let frames else { return }
        beltFrames.append(contentsOf: frames)
        publishStatus()
    }

    /// Keeps a percentage only when the belt reports 1–100.
    func noteBeltBattery(_ data: Data) {
        if recordsVestDebug { vestDebug.noteBattery(data, at: .now) }
        guard link == .physicalBelt else { return }
        batteryPercent = PhysicalBelt.batteryPercent(from: data)
        publishStatus()
    }

    func clearVestDebug() {
        vestDebug = VestDebugFeed()
    }

    /// What the debug screen calls the connected radio. Unconnected stays blank of a device kind.
    var debugLinkTitle: String {
        guard isReady || isConnecting || connected != nil else { return "Not connected" }
        return link == .physicalBelt ? "ECG belt" : "VestSim"
    }

    var debugRSSI: Int? {
        guard let id = connected?.identifier else { return nil }
        return nearby.first { $0.id == id }?.rssi
    }

    private func subscribeBeltBattery() {
        guard let peripheral = connected, let batteryChar else { return }
        if batteryChar.properties.contains(.read) {
            peripheral.readValue(for: batteryChar)
        }
        if batteryChar.properties.contains(.notify) || batteryChar.properties.contains(.indicate) {
            peripheral.setNotifyValue(true, for: batteryChar)
        }
    }

    func restartRecording(duration: Duration) async throws {
        try await startRecording(duration: duration)
    }

    func cancelRecording() async {
        targetFrames = 0
        remoteStreaming = false
        liveDuration = nil
        recordingFinished = false
        finishedRecording = nil
        captureDemoOutcome = nil
        streaming = false
        beltFrames.removeAll()
        beltStartedAt = nil
        beltSeconds = 0
        if link != .physicalBelt, let peripheral = connected, let controlChar {
            let packet = VestBLEPacket.encodeControl(VestBLEPacket.Control(command: .stop, durationSeconds: 0))
            peripheral.writeValue(packet, for: controlChar, type: .withoutResponse)
        }
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        vestFlowTrace("BLE waiting for completion frames=\(assembler.frames.count) target=\(targetFrames)")
        // The countdown has already elapsed. Re-read the readable status characteristic:
        // the final notification can be missed while the waveform queue is full.
        let deadline = ContinuousClock.now.advanced(by: min(timeout, .seconds(12)))
        var nextStatusRead = ContinuousClock.now
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if link == .physicalBelt, let start = beltStartedAt, beltSeconds > 0,
               Date().timeIntervalSince(start) >= Double(beltSeconds) {
                finishBeltCapture()
            }
            if let sessionFailure { throw VestLinkError.invalid(sessionFailure) }
            if let finishedRecording {
                vestFlowTrace("BLE returning recording duration=\(finishedRecording.duration)")
                return finishedRecording
            }
            if ContinuousClock.now >= nextStatusRead {
                if let connected, let statusChar { connected.readValue(for: statusChar) }
                nextStatusRead = ContinuousClock.now.advanced(by: .seconds(1))
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        vestFlowTrace("BLE completion timed out frames=\(assembler.frames.count) target=\(targetFrames)")
        if link == .physicalBelt {
            throw VestLinkError.timedOut("The belt did not finish the recording. Keep the app open and try again.")
        }
        throw VestLinkError.timedOut("The Bluetooth simulator did not finish the recording. Keep both apps open and try again.")
    }

    func statusUpdates() -> AsyncStream<DeviceStatus> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(32)) { continuation in
            observers[id] = continuation
            continuation.yield(latest)
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor [weak self] in self?.observers[id] = nil }
            }
        }
    }

    private func publishStatus() {
        if link == .physicalBelt {
            publish(DeviceStatus(
                isConnected: isReady,
                electrodeContact: nil,
                heartbeatDetected: nil,
                isRecording: streaming && finishedRecording == nil,
                movementDetected: false,
                batteryPercent: batteryPercent
            ))
            return
        }
        publish(DeviceStatus(
            isConnected: isReady,
            electrodeContact: VestBLECapture.contacts(leadOffMask: assembler.lastLeadOffMask),
            heartbeatDetected: !assembler.flatline,
            isRecording: streaming && finishedRecording == nil,
            movementDetected: assembler.noiseFlag
        ))
    }

    private func finishBeltCapture() {
        guard streaming, finishedRecording == nil, beltSeconds > 0 else { return }
        let minimum = beltSeconds * PhysicalBelt.minimumFramesPerSecond
        if beltFrames.count < minimum {
            sessionFailure = "The vest stopped without sending a readable ECG. Check the connection and record again."
            streaming = false
            beltSeconds = 0
            publishStatus()
            return
        }
        let started = beltStartedAt ?? Date()
        let rate = Double(beltFrames.count) / Double(beltSeconds)
        finishedRecording = PhysicalBeltCapture.recording(frames: beltFrames, started: started, sampleRate: rate)
        streaming = false
        recordingFinished = true
        beltSeconds = 0
        publishStatus()
    }

    private func publish(_ status: DeviceStatus) {
        latest = status
        for observer in observers.values { observer.yield(status) }
    }

    /// Shared by notifications and explicit status reads, including a late stop acknowledgement.
    func receivePacket(_ data: Data, waveform: Bool) {
        if recordsVestDebug {
            if waveform, let packet = VestBLEPacket.decodeWaveform(data) {
                let frames = (0..<Int(packet.frameCount)).map { packet.frame($0) }
                vestDebug.noteVestSim(frames, data: data, at: .now)
            } else {
                let kind = waveform ? "VestSim waveform" : "VestSim status"
                vestDebug.noteOther(kind: kind, data: data, summary: "\(data.count) bytes", at: .now)
            }
        }
        if waveform {
            _ = assembler.ingestWaveform(data)
            considerFinished(state: nil)
            publishStatus()
        } else if let packet = VestBLEPacket.decodeStatus(data) {
            // A queued stop from the previous session is not the new recording's completion.
            if targetFrames > 0, packet.state == .stopped, packet.sessionId == previousCaptureSessionID { return }
            if targetFrames > 0, captureDemoOutcome == nil,
               packet.sessionId != previousCaptureSessionID,
               packet.state == .streaming || packet.state == .stopped {
                captureDemoOutcome = VestDemoOutcome.from(statusFlags: packet.flags)
            }
            assembler.noteSession(packet.sessionId)
            assembler.noteStatus(leadOffMask: packet.leadOffMask, flags: packet.flags)
            if VestBLE.accepts(duration: packet.durationSeconds), packet.durationSeconds > 0 {
                liveDuration = Int(packet.durationSeconds)
                if packet.state == .streaming {
                    targetFrames = Int(packet.durationSeconds) * Int(VestBLE.sampleRateHz)
                }
            }
            remoteStreaming = packet.state == .streaming
            streaming = packet.state == .streaming
            considerFinished(state: packet.state)
            publishStatus()
        }
    }

    private func considerFinished(state: VestBLEStreamState?) {
        guard targetFrames > 0, finishedRecording == nil else { return }
        if state == .stopped { vestFlowTrace("BLE received stopped frames=\(assembler.frames.count) target=\(targetFrames)") }
        if state == .stopped && assembler.frames.isEmpty {
            sessionFailure = "The vest stopped without sending a readable ECG. Check the connection and record again."
            streaming = false
            remoteStreaming = false
            targetFrames = 0
            return
        }
        let stopped = state == .stopped
        // While the vest is still streaming, a longer length can arrive after the original frame count.
        let enough = !remoteStreaming && assembler.frames.count >= targetFrames
        guard stopped || enough else { return }
        finishedRecording = VestBLECapture.recording(
            frames: assembler.frames,
            leadOffMask: assembler.lastLeadOffMask,
            flatline: assembler.flatline,
            started: startedAt ?? Date()
        )
        streaming = false
        recordingFinished = true
        targetFrames = 0
        remoteStreaming = false
        publishStatus()
    }
}

extension BluetoothVestSource: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            radioState = state
            if state == .poweredOn, isScanning {
                startScan()
            } else if state != .unknown && state != .resetting && state != .poweredOn {
                if isReady || isConnecting { interruptForBackground() }
                isScanning = false
                isConnecting = false
                statusMessage = state == .unauthorized ? "Allow Bluetooth access in iPhone Settings." : state == .poweredOff ? "Bluetooth is turned off." : "Bluetooth is unavailable on this device."
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let resolved = advertised ?? peripheral.name
        let serviceIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let isBelt = resolved == PhysicalBelt.advertisedName
        let isSimulator = serviceIDs.contains(CBUUID(string: VestBLE.serviceUUID)) || resolved == VestBLE.advertisedName
        guard isBelt || isSimulator else { return }
        let name = resolved ?? (isBelt ? PhysicalBelt.advertisedName : VestBLE.advertisedName)
        let id = peripheral.identifier
        let rssi = RSSI.intValue
        Task { @MainActor in
            peripherals[id] = peripheral
            let vest = NearbyVest(id: id, name: name, rssi: rssi)
            if let index = nearby.firstIndex(where: { $0.id == id }) {
                nearby[index] = vest
            } else {
                nearby.append(vest)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            statusMessage = "Discovering services…"
            peripheral.delegate = self
            if link == .physicalBelt {
                peripheral.discoverServices([
                    CBUUID(string: PhysicalBelt.serviceUUID),
                    CBUUID(string: PhysicalBelt.batteryServiceUUID),
                ])
            } else {
                peripheral.discoverServices([CBUUID(string: VestBLE.serviceUUID)])
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            isReady = false
            isConnecting = false
            statusMessage = error?.localizedDescription ?? "Couldn't connect."
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            isConnecting = false
            let interrupted = finishedRecording == nil && (targetFrames > 0 || (link == .physicalBelt && streaming))
            connected = nil
            waveformChar = nil
            statusChar = nil
            controlChar = nil
            isReady = false
            streaming = false
            beltSeconds = 0
            batteryChar = nil
            batteryPercent = nil
            if interrupted {
                sessionFailure = "The Bluetooth vest disconnected. Reconnect and start a new recording."
            }
            link = .simulator
            beltFrames.removeAll()
            beltStartedAt = nil
            targetFrames = 0
            remoteStreaming = false
            statusMessage = "Disconnected"
            publish(DeviceStatus())
        }
    }
}

extension BluetoothVestSource: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard error == nil else {
                statusMessage = "Couldn't read the vest service."
                manager?.cancelPeripheralConnection(peripheral)
                return
            }
            if let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: PhysicalBelt.serviceUUID) }) {
                link = .physicalBelt
                peripheral.discoverCharacteristics([CBUUID(string: PhysicalBelt.waveformCharacteristicUUID)], for: service)
                if let battery = peripheral.services?.first(where: { $0.uuid == CBUUID(string: PhysicalBelt.batteryServiceUUID) }) {
                    peripheral.discoverCharacteristics([CBUUID(string: PhysicalBelt.batteryCharacteristicUUID)], for: battery)
                }
                return
            }
            guard let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: VestBLE.serviceUUID) }) else {
                statusMessage = "This Bluetooth device isn't the vest simulator."
                manager?.cancelPeripheralConnection(peripheral)
                return
            }
            link = .simulator
            peripheral.discoverCharacteristics(
                [
                    CBUUID(string: VestBLE.waveformCharacteristicUUID),
                    CBUUID(string: VestBLE.statusCharacteristicUUID),
                    CBUUID(string: VestBLE.controlCharacteristicUUID),
                ],
                for: service
            )
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil else {
                statusMessage = "Couldn't read the vest service."
                manager?.cancelPeripheralConnection(peripheral)
                return
            }
            if service.uuid == CBUUID(string: PhysicalBelt.batteryServiceUUID) {
                batteryChar = service.characteristics?.first { $0.uuid == CBUUID(string: PhysicalBelt.batteryCharacteristicUUID) }
                if isReady { subscribeBeltBattery() }
                return
            }
            if service.uuid == CBUUID(string: PhysicalBelt.serviceUUID) {
                guard let waveform = service.characteristics?.first(where: { $0.uuid == CBUUID(string: PhysicalBelt.waveformCharacteristicUUID) }) else {
                    statusMessage = "This Bluetooth device isn't the ECG vest."
                    manager?.cancelPeripheralConnection(peripheral)
                    return
                }
                waveformChar = waveform
                statusChar = nil
                controlChar = nil
                peripheral.setNotifyValue(true, for: waveform)
                return
            }
            waveformChar = service.characteristics?.first { $0.uuid == CBUUID(string: VestBLE.waveformCharacteristicUUID) }
            statusChar = service.characteristics?.first { $0.uuid == CBUUID(string: VestBLE.statusCharacteristicUUID) }
            controlChar = service.characteristics?.first { $0.uuid == CBUUID(string: VestBLE.controlCharacteristicUUID) }
            guard let waveformChar, let statusChar, controlChar != nil else {
                statusMessage = "This Bluetooth device isn't the vest simulator."
                manager?.cancelPeripheralConnection(peripheral)
                return
            }
            peripheral.setNotifyValue(true, for: waveformChar)
            peripheral.setNotifyValue(true, for: statusChar)
            peripheral.readValue(for: statusChar)
            isReady = true
            isConnecting = false
            statusMessage = "Connected to \(peerName)"
            publishStatus()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == CBUUID(string: PhysicalBelt.waveformCharacteristicUUID) else { return }
        Task { @MainActor in
            if let error {
                statusMessage = error.localizedDescription
                isReady = false
                isConnecting = false
                manager?.cancelPeripheralConnection(peripheral)
                return
            }
            guard characteristic.isNotifying else { return }
            isReady = true
            isConnecting = false
            statusMessage = "Connected to \(peerName)"
            subscribeBeltBattery()
            publishStatus()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        if characteristic.uuid == CBUUID(string: PhysicalBelt.waveformCharacteristicUUID) {
            Task { @MainActor in receiveBeltPacket(data) }
            return
        }
        if characteristic.uuid == CBUUID(string: PhysicalBelt.batteryCharacteristicUUID) {
            Task { @MainActor in noteBeltBattery(data) }
            return
        }
        let waveform = characteristic.uuid == CBUUID(string: VestBLE.waveformCharacteristicUUID)
        let status = characteristic.uuid == CBUUID(string: VestBLE.statusCharacteristicUUID)
        guard waveform || status else { return }
        Task { @MainActor in receivePacket(data, waveform: waveform) }
    }
}

/// One notify on the vest debug screen.
nonisolated struct VestDebugLine: Identifiable, Equatable {
    let id: UUID
    let time: Date
    let kind: String
    let byteCount: Int
    let summary: String
}

/// The last 10 seconds of leads I, II and V1. Belt values are ADC counts. VestSim values are millivolts.
nonisolated struct VestDebugLive: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case belt
        case vestSim
    }

    static let windowSeconds = 10.0
    static let shownLeads: [ECGLead] = [.i, .ii, .v1]

    var kind: Kind?
    var samples: [ECGLead: [Float]] = [:]
    var token = 0

    mutating func appendBelt(frames: [[Int32]]) {
        if kind != .belt {
            samples = [:]
            kind = .belt
        }
        for frame in frames {
            for (lead, value) in zip(PhysicalBelt.leads, frame) where shown(lead) {
                samples[lead, default: []].append(Float(value))
            }
        }
        trim(to: Int(BeltMillivolts.sampleRateHertz * Self.windowSeconds))
        token &+= 1
    }

    /// VestSim frames are Int16 microvolts, in `VestBLE.leads` order.
    mutating func appendVestSim(frames: [[Int16]]) {
        if kind != .vestSim {
            samples = [:]
            kind = .vestSim
        }
        let indexByLead: [(ECGLead, Int)] = [(.i, 0), (.ii, 1), (.v1, 4)]
        for frame in frames {
            for (lead, index) in indexByLead where index < frame.count {
                samples[lead, default: []].append(Float(frame[index]) / 1000)
            }
        }
        trim(to: Int(Double(VestBLE.sampleRateHz) * Self.windowSeconds))
        token &+= 1
    }

    private func shown(_ lead: ECGLead) -> Bool {
        Self.shownLeads.contains(lead)
    }

    private mutating func trim(to limit: Int) {
        for lead in samples.keys {
            guard let values = samples[lead], values.count > limit else { continue }
            samples[lead] = Array(values.suffix(limit))
        }
    }
}

/// Turns the live window into paper leads. Belt counts use the same display filter as Full recording.
nonisolated enum VestDebugPaper {
    static func leads(from live: VestDebugLive) -> [PaperLead] {
        switch live.kind {
        case .belt:
            return belt(live.samples)
        case .vestSim:
            return millivolts(live.samples, rate: Double(VestBLE.sampleRateHz))
        case nil:
            return []
        }
    }

    private static func belt(_ samples: [ECGLead: [Float]]) -> [PaperLead] {
        let channels = PhysicalBelt.leads.compactMap { lead -> ECGChannel? in
            guard let values = samples[lead], values.count > 1 else { return nil }
            return ECGChannel(lead: lead, waveform: Waveform(samples: values, sampleRate: BeltMillivolts.sampleRateHertz))
        }
        guard channels.count == PhysicalBelt.leads.count else { return [] }
        let recording = ECGRecording(
            device: .vest,
            deviceModel: "RCBE belt",
            startDate: .distantPast,
            channels: channels,
            origin: .device,
            acquisition: ECGAcquisition(
                protocolVersion: 1, generatorVersion: "rcbe-belt-1", unit: "ADC counts",
                remoteStartedAt: .distantPast, receivedAt: .distantPast, telemetry: []
            )
        )
        guard let display = BeltMillivolts.forDisplay(recording) else { return [] }
        return paper(display.channels)
    }

    private static func millivolts(_ samples: [ECGLead: [Float]], rate: Double) -> [PaperLead] {
        VestDebugLive.shownLeads.compactMap { lead in
            guard let values = samples[lead], values.count > 1, rate > 0 else { return nil }
            return PaperLead(name: lead.rawValue, samples: values, sampleRate: rate, level: PaperTrace.level(of: values))
        }
    }

    private static func paper(_ channels: [ECGChannel]) -> [PaperLead] {
        channels.compactMap { channel in
            let waveform = channel.waveform
            guard waveform.sampleRate > 0, waveform.samples.count > 1 else { return nil }
            return PaperLead(
                name: channel.lead.rawValue,
                samples: waveform.samples,
                sampleRate: waveform.sampleRate,
                level: PaperTrace.level(of: waveform.samples)
            )
        }
    }
}

/// A short live log of vest notifies. The oldest lines are dropped past `lineLimit`.
nonisolated struct VestDebugFeed: Equatable {
    static let lineLimit = 30

    var packetCount = 0
    var byteCount = 0
    var decodedFrames = 0
    var lastPacketAt: Date?
    var packetsPerSecond = 0.0
    var lastPacketLength = 0
    var lastPacketAccepted = false
    var lastCounts: [Int32] = []
    var lastBatteryByte: UInt8?
    var lines: [VestDebugLine] = []
    var packetTimes: [Date] = []
    var live = VestDebugLive()

    mutating func noteWaveform(_ data: Data, frames: [[Int32]]?, at time: Date) {
        packetCount += 1
        byteCount += data.count
        lastPacketAt = time
        lastPacketLength = data.count
        lastPacketAccepted = frames != nil
        if let frames {
            decodedFrames += frames.count
            if let last = frames.last { lastCounts = last }
            live.appendBelt(frames: frames)
        }
        noteRate(at: time)
        let summary: String
        if let frames, let last = frames.last {
            let counts = last.map(String.init).joined(separator: " ")
            summary = "accepted \(frames.count) frames, latest \(counts)"
        } else {
            summary = "ignored \(data.count) bytes"
        }
        append(kind: "Waveform", byteCount: data.count, summary: summary, at: time)
    }

    mutating func noteVestSim(_ frames: [[Int16]], data: Data, at time: Date) {
        packetCount += 1
        byteCount += data.count
        lastPacketAt = time
        lastPacketLength = data.count
        lastPacketAccepted = true
        decodedFrames += frames.count
        live.appendVestSim(frames: frames)
        noteRate(at: time)
        append(kind: "VestSim waveform", byteCount: data.count, summary: "accepted \(frames.count) frames", at: time)
    }

    mutating func noteBattery(_ data: Data, at time: Date) {
        let raw = data.first
        lastBatteryByte = raw
        append(kind: "Battery", byteCount: data.count, summary: "raw \(raw.map(String.init) ?? "none")", at: time)
    }

    mutating func noteOther(kind: String, data: Data, summary: String, at time: Date) {
        packetCount += 1
        byteCount += data.count
        lastPacketAt = time
        lastPacketLength = data.count
        noteRate(at: time)
        append(kind: kind, byteCount: data.count, summary: summary, at: time)
    }

    private mutating func noteRate(at time: Date) {
        packetTimes.append(time)
        packetTimes.removeAll { time.timeIntervalSince($0) > 1 }
        packetsPerSecond = Double(packetTimes.count)
    }

    private mutating func append(kind: String, byteCount: Int, summary: String, at time: Date) {
        lines.insert(VestDebugLine(id: UUID(), time: time, kind: kind, byteCount: byteCount, summary: summary), at: 0)
        if lines.count > Self.lineLimit { lines.removeLast(lines.count - Self.lineLimit) }
    }
}

/// Opt-in device-test trace: timing and counts only, never patient or waveform data.
func vestFlowTrace(_ event: String) {
    #if DEBUG
    guard ProcessInfo.processInfo.arguments.contains("-testExternalFlow") else { return }
    let url = URL.applicationSupportDirectory.appending(path: "VestFlow-UITests.log")
    let line = Data("\(Date.now.ISO8601Format()) \(event)\n".utf8)
    if let file = try? FileHandle(forWritingTo: url) {
        defer { try? file.close() }
        try? file.seekToEnd()
        try? file.write(contentsOf: line)
    } else { try? line.write(to: url) }
    #endif
}
