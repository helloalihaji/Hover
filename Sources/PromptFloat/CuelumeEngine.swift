import AVFoundation
import Accelerate
import Foundation

// MARK: - Context-Aware Shaping (cuelume/dist/sounds/context.js)

struct CuelumeShape: Equatable, Sendable {
    var pitch: Double = 1.0
    var level: Double = 1.0
    var length: Double = 1.0
    var bright: Double = 1.0
    var tail: Double = 1.0
    var sweep: Double = 1.0
    var time: Double = 1.0

    static let identity = CuelumeShape()

    private static let brightHz: Double = 2500.0
    private static let directionStep: Double = 0.05
    private static let fastMs: Double = 70.0
    private static let slowMs: Double = 220.0
    private static let countMs: Double = 800.0
    private static let countMinMs: Double = 300.0
    private static let countMaxMs: Double = 2000.0
    private static let cadenceCues: Set<CuelumeSound> = [.type, .select, .tap, .toggle, .navigate]
    private static let reversibleCues: Set<CuelumeSound> = [.navigate, .toggle, .count]

    static func arrangement(_ layers: [CuelumeLayer], emphasis: CuelumeEmphasis) -> [CuelumeLayer] {
        layers.filter { emphasis.rank >= ($0.from ?? .subtle).rank }
    }

    static func shapeFor(
        sound: CuelumeSound,
        options: CuelumePlayOptions?,
        emphasis: CuelumeEmphasis,
        sinceLastMs: Double
    ) -> CuelumeShape {
        var shape = CuelumeShape.identity

        switch emphasis {
        case .subtle:
            shape.level *= 0.8
            shape.length *= 0.85
            shape.bright *= 0.75
        case .normal:
            break
        case .strong:
            shape.pitch *= 0.98
            shape.level *= 1.08
            shape.length *= 1.2
            shape.bright *= 1.1
        }

        if cadenceCues.contains(sound) {
            let speed = min(1.0, max(0.0, (slowMs - sinceLastMs) / (slowMs - fastMs)))
            shape.level *= (1.0 - 0.22 * speed)
            shape.length *= (1.0 - 0.25 * speed)
            shape.bright *= (1.0 - 0.20 * speed)
            shape.tail *= (1.0 - 0.80 * speed)
        }

        if sound == .type, let key = options?.key {
            switch key {
            case .printable: break
            case .space:
                shape.pitch *= 0.86; shape.level *= 1.08; shape.length *= 1.15
            case .delete:
                shape.pitch *= 0.92; shape.level *= 0.90; shape.bright *= 0.80
            case .enter:
                shape.pitch *= 0.80; shape.level *= 1.12; shape.length *= 1.25
            }
        }

        if sound == .tap, let input = options?.input {
            switch input {
            case .mouse: break
            case .touch:
                shape.pitch *= 0.97; shape.level *= 0.92; shape.bright *= 0.45
            case .pen:
                shape.pitch *= 1.02; shape.bright *= 1.30
            case .keyboard:
                shape.pitch *= 0.94; shape.length *= 0.85; shape.bright *= 0.70
            }
        }

        if sound == .select, let dir = options?.direction {
            shape.pitch *= (1.0 + directionStep * dir.sign)
        }

        if sound == .count, let rawDuration = options?.duration, rawDuration.isFinite {
            let clamped = min(countMaxMs, max(countMinMs, rawDuration))
            shape.time *= (clamped / countMs)
        }

        if reversibleCues.contains(sound), options?.direction == .back {
            shape.sweep *= -1.0
        }

        return shape
    }

    static func layerFactors(layer: CuelumeLayer, shape: CuelumeShape) -> (pitch: Double, gain: Double, length: Double) {
        let freq = layer.kind == .tone ? layer.frequency : layer.filterFrequency
        let rawGain = shape.level * (freq >= brightHz ? shape.bright : 1.0) * (layer.offset > 0 ? shape.tail : 1.0)
        return (
            pitch: min(1.25, max(0.75, shape.pitch)),
            gain: min(1.5, max(0.0, rawGain)),
            length: min(1.6, max(0.6, shape.length))
        )
    }
}

// MARK: - Live Synthesizer & Room Output Bus (cuelume/dist/audio/render.js + output.js)

enum CuelumeDSP {
    static let sampleRate: Double = 48_000.0
    static let outputGain: Double = 5.8
    static let clipKnee: Double = 0.7
    static let subsonicHz: Double = 40.0
    static let noiseSeconds: Double = 2.0
    static let roomSeconds: Double = 0.25
    static let roomPredelay: Double = 0.008
    static let roomLowpass: Double = 3500.0
    static let roomSend: Double = 0.08
    static let sourceStopPadding: Double = 0.05
    static let releaseGap: Double = 0.09
    private static let decayConstant: Double = (60.0 / 20.0) * log(10.0)

    static let sharedNoise: [Float] = {
        let count = Int(noiseSeconds * sampleRate)
        var rng = Mulberry32(seed: 1)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            out[i] = Float(2.0 * rng.nextDouble() - 1.0)
        }
        return out
    }()

    static let sharedRoomLeft: [Float] = makeRoomImpulse(seed: 3110)
    static let sharedRoomRight: [Float] = makeRoomImpulse(seed: 5639)

    private struct Mulberry32 {
        var state: UInt32
        init(seed: UInt32) { self.state = seed }
        mutating func nextDouble() -> Double {
            state = state &+ 0x6D2B79F5
            var mixed = imul(state ^ (state >> 15), 1 | state)
            mixed = (mixed &+ imul(mixed ^ (mixed >> 7), 61 | mixed)) ^ mixed
            return Double(mixed ^ (mixed >> 14)) / 4_294_967_296.0
        }
        private func imul(_ a: UInt32, _ b: UInt32) -> UInt32 {
            UInt32(truncatingIfNeeded: Int64(Int32(bitPattern: a)) &* Int64(Int32(bitPattern: b)))
        }
    }

    private static func makeRoomImpulse(seed: UInt32) -> [Float] {
        let count = Int(roomSeconds * sampleRate)
        var rng = Mulberry32(seed: seed)
        var raw = [Double](repeating: 0, count: count)
        var energy = 0.0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            if t >= roomPredelay {
                let sample = (2.0 * rng.nextDouble() - 1.0) * exp((-decayConstant * t) / roomSeconds)
                raw[i] = sample
                energy += sample * sample
            }
        }
        let scale = energy > 0 ? (1.0 / sqrt(energy)) : 1.0
        var filter = BiquadFilter(type: .lowpass, frequency: roomLowpass, q: CuelumeBuilders.flatQ, sampleRate: sampleRate)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            out[i] = Float(filter.process(raw[i] * scale))
        }
        return out
    }

    struct BiquadFilter {
        var b0: Double = 1, b1: Double = 0, b2: Double = 0
        var a1: Double = 0, a2: Double = 0
        var z1: Double = 0, z2: Double = 0

        init(type: CuelumeFilterType, frequency: Double, q: Double?, sampleRate: Double) {
            update(type: type, frequency: frequency, q: q, sampleRate: sampleRate)
        }

        mutating func update(type: CuelumeFilterType, frequency: Double, q: Double?, sampleRate: Double) {
            let clampedHz = min(sampleRate * 0.49, max(10.0, frequency))
            let w0 = 2.0 * .pi * clampedHz / sampleRate
            let cosw = cos(w0)
            let sinw = sin(w0)
            let qVal = q ?? 1.0
            let rawB0: Double, rawB1: Double, rawB2: Double, a0: Double

            switch type {
            case .lowpass:
                let alpha = (sinw / 2.0) * pow(10.0, -qVal / 20.0)
                rawB0 = (1.0 - cosw) / 2.0
                rawB1 = 1.0 - cosw
                rawB2 = (1.0 - cosw) / 2.0
                a0 = 1.0 + alpha
                a1 = (-2.0 * cosw) / a0
                a2 = (1.0 - alpha) / a0
            case .highpass:
                let alpha = (sinw / 2.0) * pow(10.0, -qVal / 20.0)
                rawB0 = (1.0 + cosw) / 2.0
                rawB1 = -(1.0 + cosw)
                rawB2 = (1.0 + cosw) / 2.0
                a0 = 1.0 + alpha
                a1 = (-2.0 * cosw) / a0
                a2 = (1.0 - alpha) / a0
            case .bandpass:
                let alpha = sinw / (2.0 * max(0.0001, qVal))
                rawB0 = alpha
                rawB1 = 0.0
                rawB2 = -alpha
                a0 = 1.0 + alpha
                a1 = (-2.0 * cosw) / a0
                a2 = (1.0 - alpha) / a0
            }
            b0 = rawB0 / a0
            b1 = rawB1 / a0
            b2 = rawB2 / a0
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    static func softClip(_ level: Double) -> Float {
        let clamped = min(1.0, max(-1.0, level))
        let over = abs(clamped) - clipKnee
        if over <= 0 { return Float(clamped) }
        let shoulder = 1.0 - clipKnee
        let shaped = clipKnee + over - (over * over) / (2.0 * shoulder)
        return Float(clamped >= 0 ? shaped : -shaped)
    }

    private static func nudge(_ amount: Double) -> Double {
        1.0 + (Double.random(in: -1.0...1.0) * amount)
    }

    static func layersFor(
        recipe: CuelumeRecipe,
        emphasis: CuelumeEmphasis,
        shape: CuelumeShape,
        step: Int,
        part: CuelumePart,
        deterministic: Bool = false
    ) -> [CuelumeLayer] {
        var groups: [([CuelumeLayer], Double)] = []
        if part != .release {
            groups.append((recipe.layers, 0.0))
        }
        if part != .press, let rel = recipe.release {
            groups.append((rel, part == .both ? releaseGap : 0.0))
        }
        let semitones = (recipe.walk != nil && step < recipe.walk!.count) ? recipe.walk![step] : 0.0
        let walk = pow(2.0, semitones / 12.0)
        let strikePitch = (!deterministic && recipe.vary != nil) ? nudge(recipe.vary!.pitch) : 1.0
        let strikeForce = (!deterministic && recipe.vary != nil) ? nudge(recipe.vary!.level) : 1.0

        return groups.flatMap { partLayers, delay in
            CuelumeShape.arrangement(partLayers, emphasis: emphasis).map { layer in
                let factors = CuelumeShape.layerFactors(layer: layer, shape: shape)
                let tune: Double
                if layer.kind == .tone {
                    tune = (!deterministic && recipe.vary != nil) ? nudge(0.005) : 1.0
                } else {
                    tune = strikeForce
                }
                let pitch = factors.pitch * strikePitch * tune * (layer.note ? walk : 1.0)
                let peak = layer.peak * factors.gain * strikeForce
                let stretch = layer.stretch ? shape.time : 1.0
                let decayJitter = (!deterministic && recipe.vary != nil) ? nudge(0.1) : 1.0
                let decay = layer.decay * factors.length * stretch * decayJitter
                let startHz = layer.kind == .tone ? layer.frequency : layer.filterFrequency
                let (fromHz, toHz): (Double, Double?) = (shape.sweep < 0 && layer.glideTo != nil)
                    ? (layer.glideTo!, startHz)
                    : (startHz, layer.glideTo)
                let bentGlideTo = toHz.map { $0 * pitch }

                var copy = layer
                copy.offset = layer.offset * shape.time + delay
                copy.attack = layer.attack * stretch
                copy.decay = decay
                copy.peak = peak
                copy.glideTo = bentGlideTo
                copy.glideTime = layer.glideTime.map { $0 * stretch }
                if copy.kind == .tone {
                    copy.frequency = fromHz * pitch
                } else {
                    copy.filterFrequency = fromHz * pitch
                }
                return copy
            }
        }
    }

    static func synthesizeStereo(
        recipe: CuelumeRecipe,
        volume: Double,
        emphasis: CuelumeEmphasis,
        shape: CuelumeShape,
        step: Int,
        part: CuelumePart,
        deterministic: Bool = false
    ) -> (left: [Float], right: [Float])? {
        let layers = layersFor(
            recipe: recipe, emphasis: emphasis, shape: shape,
            step: step, part: part, deterministic: deterministic
        )
        guard !layers.isEmpty else { return nil }

        let maxSourceEnd = layers.map { $0.offset + $0.attack + $0.decay + sourceStopPadding }.max() ?? 0.1
        let dryFrames = max(1, Int(ceil(maxSourceEnd * sampleRate)))
        var dry = [Float](repeating: 0, count: dryFrames)
        let masterScale = recipe.masterGain * volume
        let noiseLen = sharedNoise.count

        for (layerIndex, layer) in layers.enumerated() {
            let startFrame = max(0, Int((layer.offset * sampleRate).rounded()))
            let durFrames = max(1, Int(((layer.attack + layer.decay + sourceStopPadding) * sampleRate).rounded()))
            let endFrame = min(dryFrames, startFrame + durFrames)
            guard endFrame > startFrame else { continue }

            let attackSec = max(0.0002, layer.attack)
            let tau = max(0.0002, layer.decay / decayConstant)
            let baseHz = max(10.0, layer.kind == .tone ? layer.frequency : layer.filterFrequency)
            let targetHz = layer.glideTo.map { max(10.0, $0) }
            let glideSec = max(0.0005, layer.glideTime ?? (layer.attack + layer.decay))
            let logRatio = targetHz.map { log($0 / baseHz) } ?? 0.0

            if layer.kind == .tone {
                var phase = 0.0
                for frame in startFrame..<endFrame {
                    let t = Double(frame - startFrame) / sampleRate
                    let env: Double = t <= attackSec
                        ? layer.peak * (t / attackSec)
                        : layer.peak * exp(-(t - attackSec) / tau)
                    let hz: Double
                    if targetHz != nil {
                        let p = min(1.0, t / glideSec)
                        hz = baseHz * exp(logRatio * p)
                    } else {
                        hz = baseHz
                    }
                    let sample = sin(phase) * env * masterScale
                    dry[frame] += Float(sample)
                    phase += 2.0 * .pi * hz / sampleRate
                    if phase >= 2.0 * .pi { phase -= 2.0 * .pi }
                }
            } else {
                var filter = BiquadFilter(type: layer.filterType, frequency: baseHz, q: layer.filterQ, sampleRate: sampleRate)
                var noiseCursor = deterministic
                    ? ((layerIndex * 7919) % noiseLen)
                    : Int.random(in: 0..<noiseLen)

                for frame in startFrame..<endFrame {
                    let localIdx = frame - startFrame
                    let t = Double(localIdx) / sampleRate
                    if targetHz != nil && (localIdx & 31) == 0 {
                        let p = min(1.0, t / glideSec)
                        let hz = baseHz * exp(logRatio * p)
                        filter.update(type: layer.filterType, frequency: hz, q: layer.filterQ, sampleRate: sampleRate)
                    }
                    let env: Double = t <= attackSec
                        ? layer.peak * (t / attackSec)
                        : layer.peak * exp(-(t - attackSec) / tau)
                    let rawNoise = Double(sharedNoise[noiseCursor])
                    noiseCursor += 1
                    if noiseCursor >= noiseLen { noiseCursor = 0 }
                    let filtered = filter.process(rawNoise)
                    dry[frame] += Float(filtered * env * masterScale)
                }
            }
        }

        let irLen = sharedRoomLeft.count
        let totalFrames = dryFrames + irLen - 1
        let sendGain = Float(roomSend * (recipe.room ?? 1.0))

        var padded = [Float](repeating: 0, count: dryFrames + 2 * (irLen - 1))
        for i in 0..<dryFrames {
            padded[irLen - 1 + i] = dry[i] * sendGain
        }

        var wetLeft = [Float](repeating: 0, count: totalFrames)
        var wetRight = [Float](repeating: 0, count: totalFrames)
        padded.withUnsafeBufferPointer { padBuf in
            sharedRoomLeft.withUnsafeBufferPointer { irL in
                vDSP_conv(
                    padBuf.baseAddress!, 1,
                    irL.baseAddress! + (irLen - 1), -1,
                    &wetLeft, 1,
                    vDSP_Length(totalFrames), vDSP_Length(irLen)
                )
            }
            sharedRoomRight.withUnsafeBufferPointer { irR in
                vDSP_conv(
                    padBuf.baseAddress!, 1,
                    irR.baseAddress! + (irLen - 1), -1,
                    &wetRight, 1,
                    vDSP_Length(totalFrames), vDSP_Length(irLen)
                )
            }
        }

        var subL = BiquadFilter(type: .highpass, frequency: subsonicHz, q: CuelumeBuilders.flatQ, sampleRate: sampleRate)
        var subR = BiquadFilter(type: .highpass, frequency: subsonicHz, q: CuelumeBuilders.flatQ, sampleRate: sampleRate)
        var outL = [Float](repeating: 0, count: totalFrames)
        var outR = [Float](repeating: 0, count: totalFrames)

        for i in 0..<totalFrames {
            let d = i < dryFrames ? Double(dry[i]) : 0.0
            let busL = (d + Double(wetLeft[i])) * outputGain
            let busR = (d + Double(wetRight[i])) * outputGain
            outL[i] = softClip(subL.process(busL))
            outR[i] = softClip(subR.process(busR))
        }

        return (outL, outR)
    }
}

// MARK: - Playback Engine (cuelume/dist/audio/engine.js)

struct CuelumeRecordedEvent: Equatable, Sendable {
    let sound: CuelumeSound
    let part: CuelumePart
    let theme: CuelumeTheme
    let emphasis: CuelumeEmphasis
    let options: CuelumePlayOptions?
}

@MainActor
final class CuelumeEngine {
    static let shared = CuelumeEngine()

    private static let walkGapMs: Double = 1000.0
    private static let typeThrottleMs: Double = 40.0
    private static let poolSize: Int = 10

    private struct HeldPress {
        let recipe: CuelumeRecipe
        let volume: Double
        let emphasis: CuelumeEmphasis
        let shape: CuelumeShape
        let step: Int
        let theme: CuelumeTheme
        let options: CuelumePlayOptions?
    }

    private(set) var isEnabled: Bool = true
    private(set) var globalVolume: Double = 1.0
    private(set) var activeTheme: CuelumeTheme = .default

    var isTestEnvironment: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    private(set) var recordedEvents: [CuelumeRecordedEvent] = []

    private var lastPlayedAtMs: [CuelumeSound: Double] = [:]
    private var lastTypeThrottleMs: Double = -.infinity
    private var walkSteps: [CuelumeSound: Int] = [:]
    private var heldPresses: [String: HeldPress] = [:]
    private var typedKeyCodes: Set<UInt16> = []

    private var audioEngine: AVAudioEngine?
    private var audioFormat: AVAudioFormat?
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayerIndex: Int = 0
    private var activeVoicePlayer: [CuelumeSound: AVAudioPlayerNode] = [:]

    func resetForTesting() {
        isEnabled = true
        globalVolume = 1.0
        activeTheme = .default
        recordedEvents.removeAll()
        lastPlayedAtMs.removeAll()
        lastTypeThrottleMs = -.infinity
        walkSteps.removeAll()
        heldPresses.removeAll()
        typedKeyCodes.removeAll()
    }

    func clearRecordedEvents() {
        recordedEvents.removeAll()
    }

    func setEnabled(_ value: Bool) {
        isEnabled = value
        if !value {
            heldPresses.removeAll()
            typedKeyCodes.removeAll()
            activeVoicePlayer.removeAll()
            for player in players where player.isPlaying {
                player.stop()
            }
        }
    }

    func setTheme(_ theme: CuelumeTheme) {
        activeTheme = theme
    }

    func setVolume(_ value: Double) {
        guard value.isFinite else { return }
        globalVolume = min(1.0, max(0.0, value))
    }

    @discardableResult
    func unlock() -> Bool {
        if isTestEnvironment { return true }
        return ensureAudioGraph()
    }

    func play(_ soundName: String, options: CuelumePlayOptions? = nil) {
        guard let resolved = CuelumeSound.resolve(soundName) else { return }
        play(resolved, options: options)
    }

    func play(_ sound: CuelumeSound = .tap, options: CuelumePlayOptions? = nil) {
        playInContext(sound: sound, options: options, part: .both, gesture: nil)
    }

    func press(_ sound: CuelumeSound = .tap, options: CuelumePlayOptions? = nil, gesture: String? = nil) {
        playInContext(sound: sound, options: options, part: .press, gesture: gesture)
    }

    func release(_ sound: CuelumeSound = .tap, gesture: String? = nil) {
        playInContext(sound: sound, options: nil, part: .release, gesture: gesture)
    }

    func handleTypeKeyDown(
        keyCode: UInt16,
        characters: String?,
        isARepeat: Bool,
        modifierFlags: UInt,
        isSecure: Bool = false,
        canDelete: Bool = true
    ) {
        guard isEnabled, !isSecure else { return }

        let isBackspaceOrDelete = (keyCode == 51 || keyCode == 117)
        let role: CuelumeKeyRole
        if isBackspaceOrDelete {
            guard canDelete else { return }
            role = .delete
        } else {
            if isARepeat { return }
            // NSEvent.ModifierFlags: command = 1<<20, option = 1<<19, control = 1<<18
            let hasCommand = (modifierFlags & (1 << 20)) != 0
            let hasOption = (modifierFlags & (1 << 19)) != 0
            let hasControl = (modifierFlags & (1 << 18)) != 0
            if hasCommand || (hasControl && !hasOption) { return }

            if keyCode == 36 || keyCode == 76 {
                role = .enter
            } else if keyCode == 49 || characters == " " {
                role = .space
            } else if let chars = characters, chars.count == 1, let scalar = chars.unicodeScalars.first, scalar.value >= 0x20 {
                role = .printable
            } else {
                return
            }
        }

        let nowMs = ProcessInfo.processInfo.systemUptime * 1000.0
        guard nowMs - lastTypeThrottleMs >= Self.typeThrottleMs else { return }
        lastTypeThrottleMs = nowMs

        typedKeyCodes.insert(keyCode)
        press(.type, options: CuelumePlayOptions(key: role), gesture: "key-\(keyCode)")
    }

    func handleTypeKeyUp(keyCode: UInt16) {
        guard typedKeyCodes.remove(keyCode) != nil else { return }
        release(.type, gesture: "key-\(keyCode)")
    }

    func synthesizeBuffer(
        sound: CuelumeSound,
        options: CuelumePlayOptions? = nil,
        part: CuelumePart = .both,
        deterministic: Bool = false
    ) -> AVAudioPCMBuffer? {
        let theme = options?.theme ?? activeTheme
        let emphasis = options?.emphasis ?? .normal
        let recipe = CuelumePalettes.recipe(for: sound, theme: theme)
        let optVol = (options?.volume?.isFinite == true) ? min(1.0, max(0.0, options!.volume!)) : 1.0
        let volume = globalVolume * optVol
        guard volume > 0 else { return nil }
        let shape = CuelumeShape.shapeFor(sound: sound, options: options, emphasis: emphasis, sinceLastMs: .infinity)
        return buildPCMBuffer(recipe: recipe, volume: volume, emphasis: emphasis, shape: shape, step: 0, part: part, deterministic: deterministic)
    }

    private func playInContext(
        sound: CuelumeSound,
        options: CuelumePlayOptions?,
        part: CuelumePart,
        gesture: String?
    ) {
        guard isEnabled else { return }
        let holdingKey = gesture.map { "\(sound.rawValue):\($0)" } ?? sound.rawValue
        let played: HeldPress

        if part == .release {
            guard let existing = heldPresses.removeValue(forKey: holdingKey) else { return }
            guard existing.recipe.release != nil else { return }
            played = existing
        } else {
            heldPresses.removeValue(forKey: holdingKey)
            let optVol = (options?.volume?.isFinite == true) ? min(1.0, max(0.0, options!.volume!)) : 1.0
            let volume = globalVolume * optVol
            guard volume > 0 else { return }

            let theme = options?.theme ?? activeTheme
            let recipe = CuelumePalettes.recipe(for: sound, theme: theme)
            let emphasis = options?.emphasis ?? .normal
            let nowMs = ProcessInfo.processInfo.systemUptime * 1000.0
            let since = nowMs - (lastPlayedAtMs[sound] ?? -.infinity)
            lastPlayedAtMs[sound] = nowMs

            let walkLen = recipe.walk?.count ?? 0
            let step = (walkLen > 0 && since < Self.walkGapMs)
                ? ((walkSteps[sound] ?? -1) + 1) % walkLen
                : 0
            walkSteps[sound] = step

            let shape = CuelumeShape.shapeFor(sound: sound, options: options, emphasis: emphasis, sinceLastMs: since)
            played = HeldPress(recipe: recipe, volume: volume, emphasis: emphasis, shape: shape, step: step, theme: theme, options: options)
            if part == .press {
                heldPresses[holdingKey] = played
            }
        }

        recordedEvents.append(
            CuelumeRecordedEvent(
                sound: sound, part: part, theme: played.theme,
                emphasis: played.emphasis, options: played.options
            )
        )
        if recordedEvents.count > 256 {
            recordedEvents.removeFirst(recordedEvents.count - 256)
        }

        guard !isTestEnvironment else { return }
        guard ensureAudioGraph() else { return }
        guard let pcm = buildPCMBuffer(
            recipe: played.recipe,
            volume: played.volume,
            emphasis: played.emphasis,
            shape: played.shape,
            step: played.step,
            part: part,
            deterministic: false
        ) else { return }

        if part != .release, let prev = activeVoicePlayer[sound], prev.isPlaying {
            prev.volume = 0.25
        }

        let player = players[nextPlayerIndex % players.count]
        nextPlayerIndex = (nextPlayerIndex + 1) % players.count
        if player.isPlaying {
            player.stop()
        }
        player.volume = 1.0
        player.scheduleBuffer(pcm, at: nil, options: [], completionHandler: nil)
        player.play()
        if part != .release {
            activeVoicePlayer[sound] = player
        }
    }

    private func buildPCMBuffer(
        recipe: CuelumeRecipe,
        volume: Double,
        emphasis: CuelumeEmphasis,
        shape: CuelumeShape,
        step: Int,
        part: CuelumePart,
        deterministic: Bool
    ) -> AVAudioPCMBuffer? {
        guard let stereo = CuelumeDSP.synthesizeStereo(
            recipe: recipe, volume: volume, emphasis: emphasis,
            shape: shape, step: step, part: part, deterministic: deterministic
        ) else { return nil }

        let format = audioFormat ?? AVAudioFormat(standardFormatWithSampleRate: CuelumeDSP.sampleRate, channels: 2)
        guard let format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(stereo.left.count)),
              let channels = buffer.floatChannelData else { return nil }

        buffer.frameLength = AVAudioFrameCount(stereo.left.count)
        stereo.left.withUnsafeBufferPointer { src in
            channels[0].update(from: src.baseAddress!, count: src.count)
        }
        stereo.right.withUnsafeBufferPointer { src in
            channels[1].update(from: src.baseAddress!, count: src.count)
        }
        return buffer
    }

    private func ensureAudioGraph() -> Bool {
        if let engine = audioEngine {
            if !engine.isRunning {
                try? engine.start()
            }
            return engine.isRunning
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: CuelumeDSP.sampleRate, channels: 2) else {
            return false
        }
        let engine = AVAudioEngine()
        var builtPlayers: [AVAudioPlayerNode] = []
        for _ in 0..<Self.poolSize {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            builtPlayers.append(node)
        }
        engine.prepare()
        do {
            try engine.start()
            self.audioFormat = format
            self.players = builtPlayers
            self.audioEngine = engine
            return true
        } catch {
            return false
        }
    }
}
