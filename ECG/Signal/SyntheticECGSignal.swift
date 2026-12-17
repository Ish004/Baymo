import Foundation

/// Generates an ECG-shaped signal from a formula. Used for the simulated vest and Apple Watch,
/// demo data and tests. Not real data.
nonisolated enum SyntheticECGSignal {
    // Gaussian P, Q, R, S and T waves relative to the R peak: (offset in s, height in mV, width in s).
    private static let waves: [(offset: Double, height: Double, width: Double)] = [
        (-0.16, 0.12, 0.022),
        (-0.03, -0.12, 0.009),
        (0, 1, 0.011),
        (0.03, -0.25, 0.01),
        (0.24, 0.28, 0.04),
    ]

    /// How strongly each simulated vest lead sees the heartbeat. V1 faces away from the heart's main axis.
    static let vestLeadScales: [(lead: ECGLead, scale: Double)] = [(.i, 0.6), (.ii, 1.0), (.v1, -0.5)]

    /// Noise from an electrode that isn't touching the skin, in millivolts.
    static let looseElectrodeNoise = 0.6

    /// R-peak times in seconds. `irregular` spreads the intervals like an irregular rhythm;
    /// `jitter` spreads them by that fraction instead (0.03 is the normal wobble).
    static func beatTimes(heartRate: Double, until end: Double, irregular: Bool, jitter: Double? = nil) -> [Double] {
        let interval = 60 / heartRate
        var times: [Double] = []
        var t = 0.35
        var beat = 0.0
        while t < end {
            times.append(t)
            let wobble: Double
            if let jitter {
                wobble = jitter * sin(beat * 2.7 + 1.3)
            } else {
                wobble = irregular ? 0.35 * sin(beat * 2.7 + 1.3) : 0.03 * sin(beat * 1.9)
            }
            t += interval * (1 + wobble)
            beat += 1
        }
        return times
    }

    /// One beat's voltage `dt` seconds from its R peak.
    static func beatVoltage(at dt: Double) -> Double {
        var value = 0.0
        for wave in waves {
            let d = dt - wave.offset
            value += wave.height * exp(-(d * d) / (2 * wave.width * wave.width))
        }
        return value
    }

    static func voltage(at t: Double, beats: [Double]) -> Double {
        var value = 0.0
        for beat in beats where abs(t - beat) < 0.5 {
            value += beatVoltage(at: t - beat)
        }
        return value
    }

    /// Samples in millivolts. `noise` adds uniform noise of that amplitude; `heartbeat: false` gives noise only.
    static func samples(
        heartRate: Double,
        seconds: Double,
        sampleRate: Double,
        irregular: Bool = false,
        noise: Double = 0,
        heartbeat: Bool = true,
        jitter: Double? = nil,
        seed: UInt64 = 1
    ) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        let beats = heartbeat ? beatTimes(heartRate: heartRate, until: seconds + 1, irregular: irregular, jitter: jitter) : []
        let count = Int(seconds * sampleRate)
        var result: [Float] = []
        result.reserveCapacity(count)
        // Beats are in time order, so only the few within half a second of `t` are visited.
        var firstBeat = 0
        for index in 0..<count {
            let t = Double(index) / sampleRate
            while firstBeat < beats.count, beats[firstBeat] <= t - 0.5 {
                firstBeat += 1
            }
            var voltage = 0.0
            var beat = firstBeat
            while beat < beats.count, beats[beat] < t + 0.5 {
                voltage += beatVoltage(at: t - beats[beat])
                beat += 1
            }
            let wander = 0.05 * sin(2 * .pi * 0.25 * t)
            let jitter = noise > 0 ? Double.random(in: -noise...noise, using: &generator) : 0
            result.append(Float(voltage + wander + jitter))
        }
        return result
    }

    /// Simulated vest leads I, II and V1 from one heartbeat. A loose electrode adds noise to the leads
    /// that use it, as in a real recording: RA to I and II, LA to I, LL to II, V1 to V1, and RL (the
    /// reference) to everything. So derived lead III = II − I stays clean when only RA is loose.
    static func vestChannels(
        heartRate: Double,
        seconds: Double,
        sampleRate: Double = 500,
        irregular: Bool = false,
        noise: Double = 0.01,
        looseElectrodes: Set<Electrode> = [],
        seed: UInt64 = 1
    ) -> [ECGChannel] {
        let heart = samples(heartRate: heartRate, seconds: seconds, sampleRate: sampleRate, irregular: irregular)
        return vestLeads(heart: heart, sampleRate: sampleRate, noise: noise, looseElectrodes: looseElectrodes, seed: seed)
    }

    /// A stretch of a recording at its own heart rate.
    struct Piece: Sendable {
        var seconds: Double
        var heartRate: Double
        /// Spread of the beat intervals as a fraction; nil is the normal wobble.
        var jitter: Double?
    }

    /// Vest leads from pieces at different heart rates joined one after the other.
    /// The joins have small discontinuities, which is fine for a demo.
    static func vestChannels(
        pieces: [Piece],
        sampleRate: Double = 500,
        noise: Double = 0.01,
        looseElectrodes: Set<Electrode> = [],
        seed: UInt64 = 1
    ) -> [ECGChannel] {
        let heart = pieces.flatMap {
            samples(heartRate: $0.heartRate, seconds: $0.seconds, sampleRate: sampleRate, jitter: $0.jitter)
        }
        return vestLeads(heart: heart, sampleRate: sampleRate, noise: noise, looseElectrodes: looseElectrodes, seed: seed)
    }

    private static func vestLeads(
        heart: [Float],
        sampleRate: Double,
        noise: Double,
        looseElectrodes: Set<Electrode>,
        seed: UInt64
    ) -> [ECGChannel] {
        let count = heart.count
        var generator = SeededGenerator(seed: seed &+ 100)
        func noiseTrace(_ amplitude: Double) -> [Double] {
            var trace = [Double](repeating: 0, count: count)
            guard amplitude > 0 else { return trace }
            for index in 0..<count {
                trace[index] = Double.random(in: -amplitude...amplitude, using: &generator)
            }
            return trace
        }
        func electrodeNoise(_ electrode: Electrode) -> [Double] {
            noiseTrace(looseElectrodes.contains(electrode) ? looseElectrodeNoise : 0)
        }
        let ra = electrodeNoise(.ra)
        let la = electrodeNoise(.la)
        let ll = electrodeNoise(.ll)
        let v1 = electrodeNoise(.v1)
        let fromElectrodes: [ECGLead: [Double]] = [
            .i: zip(la, ra).map { $0 - $1 },
            .ii: zip(ll, ra).map { $0 - $1 },
            .v1: v1,
        ]
        return vestLeadScales.map { entry in
            let own = noiseTrace(noise)
            let reference = electrodeNoise(.rl)
            let extra = fromElectrodes[entry.lead] ?? [Double](repeating: 0, count: count)
            var samples: [Float] = []
            samples.reserveCapacity(count)
            for index in 0..<count {
                samples.append(Float(entry.scale * Double(heart[index]) + own[index] + extra[index] + reference[index]))
            }
            return ECGChannel(lead: entry.lead, waveform: Waveform(samples: samples, sampleRate: sampleRate))
        }
    }
}

/// SplitMix64, so generated signals are the same on every run.
nonisolated struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
