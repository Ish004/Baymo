import CoreBluetooth
import Foundation
import UIKit

/// Bluetooth peripheral for the vest stand-in. Advertising starts only after `activate()`, so the Wi-Fi mode does not prompt for Bluetooth.
@MainActor
@Observable
final class VestBLEPeripheral: NSObject {
    enum RadioState: String {
        case unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn
    }

    var radioState: RadioState = .unknown
    var isAdvertising = false
    var subscribedCentralCount = 0
    var streamState: VestBLEStreamState = .idle
    var sessionId: UInt32 = 0
    var packetsSent = 0
    var packetsDroppedByScenario = 0
    var statusMessage = "Bluetooth is off until you choose this link."
    var strips: [VestStrip] = []
    var selectedStripId: String?
    var selectedDuration: UInt16 = 30
    var demoOutcome: VestDemoOutcome = .savedOnly
    private var captureOutcome: VestDemoOutcome = .savedOnly
    var scenarioKind: VestBLEScenarioKind = .clean
    var scenarioLead: VestBLELead = .II
    var flatlineAllChannels = false

    var selectedScenario: VestBLEScenario {
        VestBLEScenario.from(kind: scenarioKind, lead: scenarioLead, allChannels: flatlineAllChannels)
    }

    var canStart: Bool {
        radioState == .poweredOn && selectedStripId != nil && streamState != .streaming
    }

    private var manager: CBPeripheralManager?
    private let queue = DispatchQueue(label: "com.jmx.ecg.vest-ble")
    private var waveformChar: CBMutableCharacteristic?
    private var statusChar: CBMutableCharacteristic?
    private var controlChar: CBMutableCharacteristic?
    private var subscribedCentrals: [UUID: CBCentral] = [:]
    private var cursor: VestBLECursor?
    private var sendTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?
    private var disconnectTask: Task<Void, Never>?
    private var pendingPacket: Data?
    private var lastLeadOffMask: UInt8 = 0
    private var lastFlags: UInt8 = 0
    private var activated = false

    func activate() {
        guard !activated else { return }
        activated = true
        strips = VestStrip.loadBundled()
        selectedStripId = selectedStripId ?? strips.first?.id
        statusMessage = "Starting Bluetooth…"
        manager = CBPeripheralManager(delegate: self, queue: queue)
        statusTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.publishStatus()
            }
        }
    }

    func deactivate() {
        stopStreaming(reason: "Bluetooth link off")
        statusTask?.cancel()
        statusTask = nil
        manager?.stopAdvertising()
        manager?.removeAllServices()
        manager = nil
        activated = false
        isAdvertising = false
        radioState = .unknown
        subscribedCentrals.removeAll()
        subscribedCentralCount = 0
        streamState = .idle
        statusMessage = "Bluetooth is off until you choose this link."
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func startStreaming() {
        guard canStart, let strip = strips.first(where: { $0.id == selectedStripId }) else {
            statusMessage = strips.isEmpty ? "Vest strips are missing." : "Choose a strip."
            return
        }
        var cursor = VestBLECursor(fixture: strip.bleFixture())
        guard cursor.start(durationSeconds: selectedDuration) else {
            statusMessage = "Invalid duration."
            return
        }
        captureOutcome = demoOutcome
        self.cursor = cursor
        sessionId = cursor.sessionId
        packetsSent = 0
        packetsDroppedByScenario = 0
        pendingPacket = nil
        streamState = .streaming
        statusMessage = "Streaming \(strip.name)"
        UIApplication.shared.isIdleTimerDisabled = true
        publishStatus()
        startSendLoop()
        if case .disconnect = selectedScenario {
            disconnectTask?.cancel()
            disconnectTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.performDisconnectScenario()
            }
        }
    }

    func stopStreaming(reason: String = "Stopped") {
        sendTask?.cancel()
        sendTask = nil
        disconnectTask?.cancel()
        disconnectTask = nil
        pendingPacket = nil
        cursor?.stop()
        let wasStreaming = streamState == .streaming
        streamState = wasStreaming || streamState == .stopped ? .stopped : streamState
        if wasStreaming || reason != "Bluetooth link off" {
            statusMessage = reason
        }
        UIApplication.shared.isIdleTimerDisabled = isAdvertising
        publishStatus()
    }

    private func setupServiceAndAdvertise() {
        guard let manager else { return }
        let waveform = CBMutableCharacteristic(
            type: CBUUID(string: VestBLE.waveformCharacteristicUUID),
            properties: [.notify],
            value: nil,
            permissions: [.readable]
        )
        let status = CBMutableCharacteristic(
            type: CBUUID(string: VestBLE.statusCharacteristicUUID),
            properties: [.notify, .read],
            value: nil,
            permissions: [.readable]
        )
        let control = CBMutableCharacteristic(
            type: CBUUID(string: VestBLE.controlCharacteristicUUID),
            properties: [.write, .writeWithoutResponse],
            value: nil,
            permissions: [.writeable]
        )
        let service = CBMutableService(type: CBUUID(string: VestBLE.serviceUUID), primary: true)
        service.characteristics = [waveform, status, control]
        waveformChar = waveform
        statusChar = status
        controlChar = control
        manager.removeAllServices()
        manager.add(service)
    }

    private func startAdvertising() {
        guard let manager else { return }
        manager.startAdvertising([
            CBAdvertisementDataLocalNameKey: VestBLE.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: VestBLE.serviceUUID)],
        ])
        isAdvertising = true
        if streamState != .streaming { streamState = .advertising }
        statusMessage = "Advertising as \(VestBLE.advertisedName)"
        publishStatus()
    }

    private func publishStatus() {
        guard let manager, let statusChar else { return }
        let packet = VestBLEPacket.encodeStatus(VestBLEPacket.Status(
            state: streamState,
            scenarioId: selectedScenario.scenarioId,
            sessionId: sessionId,
            lastSequence: cursor.map { $0.isActive ? $0.sequence &- 1 : 0 } ?? 0xFFFF,
            leadOffMask: lastLeadOffMask,
            flags: lastFlags | captureOutcome.statusFlags,
            durationSeconds: cursor?.durationSeconds ?? selectedDuration
        ))
        statusChar.value = packet
        _ = manager.updateValue(packet, for: statusChar, onSubscribedCentrals: nil)
    }

    private func startSendLoop() {
        sendTask?.cancel()
        let interval = Double(VestBLE.defaultFramesPerPacket) / Double(VestBLE.sampleRateHz)
        sendTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tickSend()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func tickSend() {
        guard streamState == .streaming, var cursor else { return }
        if cursor.hasExpired(now: .now) {
            self.cursor = cursor
            stopStreaming(reason: "Duration elapsed")
            return
        }
        if let pending = pendingPacket {
            if flush(packet: pending) {
                pendingPacket = nil
                packetsSent += 1
            }
            self.cursor = cursor
            return
        }
        let packet = cursor.nextWaveform(scenario: selectedScenario)
        self.cursor = cursor
        if !cursor.isActive {
            stopStreaming(reason: "Duration elapsed")
            return
        }
        guard let packet else {
            packetsDroppedByScenario += 1
            return
        }
        if let decoded = VestBLEPacket.decodeWaveform(packet) {
            lastFlags = decoded.flags
            lastLeadOffMask = decoded.leadOffMask
        }
        if flush(packet: packet) {
            packetsSent += 1
        } else {
            pendingPacket = packet
        }
    }

    private func flush(packet: Data) -> Bool {
        guard let manager, let waveformChar else { return false }
        return manager.updateValue(packet, for: waveformChar, onSubscribedCentrals: nil)
    }

    func reviseDuration(_ seconds: UInt16) {
        let requested = min(VestBLE.maximumDuration, max(VestBLE.minimumDuration, seconds))
        if var cursor, cursor.isActive {
            let revised = max(requested, cursor.minimumDuration())
            guard cursor.revise(durationSeconds: revised) else { return }
            self.cursor = cursor
            selectedDuration = cursor.durationSeconds
        } else {
            selectedDuration = requested
        }
        publishStatus()
    }

    /// Publishes the fault that will shape the next packets. Disconnect drops the link immediately.
    func scenarioChanged() {
        if streamState == .streaming, case .disconnect = selectedScenario {
            publishStatus()
            performDisconnectScenario()
            return
        }
        disconnectTask?.cancel()
        disconnectTask = nil
        publishStatus()
    }

    private func performDisconnectScenario() {
        sendTask?.cancel()
        sendTask = nil
        streamState = .stopped
        statusMessage = "Disconnect scenario — dropping link"
        UIApplication.shared.isIdleTimerDisabled = isAdvertising
        publishStatus()
        manager?.removeAllServices()
        isAdvertising = false
        subscribedCentrals.removeAll()
        subscribedCentralCount = 0
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.setupServiceAndAdvertise()
        }
    }

    private func handleControlWrite(_ data: Data) {
        guard let control = VestBLEPacket.decodeControl(data) else { return }
        switch control.command {
        case .start:
            if VestBLE.accepts(duration: control.durationSeconds) {
                selectedDuration = control.durationSeconds
            }
            if streamState == .streaming { stopStreaming(reason: "Restarting") }
            startStreaming()
        case .stop:
            stopStreaming(reason: "Stopped by Baymo")
        }
    }
}

extension VestBLEPeripheral: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        let state = peripheral.state
        Task { @MainActor in
            guard self.manager != nil else { return }
            switch state {
            case .unknown: radioState = .unknown
            case .resetting: radioState = .resetting; statusMessage = "Bluetooth resetting"
            case .unsupported: radioState = .unsupported; statusMessage = "Bluetooth unsupported"
            case .unauthorized: radioState = .unauthorized; statusMessage = "Allow Bluetooth for Vest Simulator in Settings."
            case .poweredOff: radioState = .poweredOff; statusMessage = "Bluetooth is off"; isAdvertising = false
            case .poweredOn: radioState = .poweredOn; setupServiceAndAdvertise()
            @unknown default: radioState = .unknown
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        Task { @MainActor in
            if let error {
                statusMessage = "Failed to add service: \(error.localizedDescription)"
            } else {
                startAdvertising()
            }
        }
    }

    nonisolated func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        Task { @MainActor in
            if let error {
                isAdvertising = false
                statusMessage = "Advertising failed: \(error.localizedDescription)"
            } else {
                isAdvertising = true
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        Task { @MainActor in
            subscribedCentrals[central.identifier] = central
            subscribedCentralCount = subscribedCentrals.count
            statusMessage = "Baymo subscribed"
            publishStatus()
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        Task { @MainActor in
            subscribedCentrals.removeValue(forKey: central.identifier)
            subscribedCentralCount = subscribedCentrals.count
        }
    }

    nonisolated func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        Task { @MainActor in
            if let pending = pendingPacket, flush(packet: pending) {
                pendingPacket = nil
                packetsSent += 1
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        let isStatus = request.characteristic.uuid == CBUUID(string: VestBLE.statusCharacteristicUUID)
        Task { @MainActor in
            guard isStatus else {
                peripheral.respond(to: request, withResult: .requestNotSupported)
                return
            }
            request.value = VestBLEPacket.encodeStatus(VestBLEPacket.Status(
                state: streamState,
                scenarioId: selectedScenario.scenarioId,
                sessionId: sessionId,
                lastSequence: 0,
                leadOffMask: lastLeadOffMask,
                flags: lastFlags | captureOutcome.statusFlags,
                durationSeconds: cursor?.durationSeconds ?? selectedDuration
            ))
            peripheral.respond(to: request, withResult: .success)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        let payloads: [Data] = requests.compactMap { request in
            request.characteristic.uuid == CBUUID(string: VestBLE.controlCharacteristicUUID) ? request.value : nil
        }
        Task { @MainActor in
            for payload in payloads { handleControlWrite(payload) }
            if let first = requests.first {
                peripheral.respond(to: first, withResult: .success)
            }
        }
    }
}
