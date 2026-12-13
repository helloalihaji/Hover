import Foundation

enum CuelumeSound: String, CaseIterable, Codable, Sendable {
    case tap
    case type
    case select
    case toggle
    case open
    case close
    case navigate
    case success
    case warning
    case error
    case loading
    case ready
    case attention
    case count

    static func resolve(_ name: String) -> CuelumeSound? {
        if let exact = CuelumeSound(rawValue: name) {
            return exact
        }
        switch name {
        case "chime", "sparkle": return .success
        case "droplet": return .close
        case "bloom": return .open
        case "whisper", "tick", "scan": return .select
        case "press", "release", "pulse": return .tap
        case "page", "arrival": return .navigate
        default: return nil
        }
    }
}

enum CuelumeTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case `default` = "default"
    case mech = "mech"
    case bubble = "bubble"
    case press = "press"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .default: return "Default"
        case .mech: return "Mech"
        case .bubble: return "Bubble"
        case .press: return "Press"
        }
    }

    var subtitle: String {
        switch self {
        case .default: return "Glass, wood, air & soft felt mallets"
        case .mech: return "Dry, precision-machined switches & detents"
        case .bubble: return "Playful water drops, corks & rising bloops"
        case .press: return "Deep tactile switch with key-up release & C–E–A walk"
        }
    }
}

enum CuelumeEmphasis: String, Codable, Sendable {
    case subtle
    case normal
    case strong

    var rank: Int {
        switch self {
        case .subtle: return 0
        case .normal: return 1
        case .strong: return 2
        }
    }
}

enum CuelumeDirection: String, Codable, Sendable {
    case forward
    case back

    var sign: Double {
        self == .forward ? 1.0 : -1.0
    }
}

enum CuelumeKeyRole: String, Codable, Sendable {
    case printable
    case space
    case delete
    case enter
}

enum CuelumeInputMethod: String, Codable, Sendable {
    case mouse
    case touch
    case pen
    case keyboard
}

enum CuelumePart: String, Sendable {
    case both
    case press
    case release
}

struct CuelumePlayOptions: Equatable, Sendable {
    var volume: Double? = nil
    var emphasis: CuelumeEmphasis? = nil
    var direction: CuelumeDirection? = nil
    var key: CuelumeKeyRole? = nil
    var input: CuelumeInputMethod? = nil
    var theme: CuelumeTheme? = nil
    var duration: Double? = nil

    init(
        volume: Double? = nil,
        emphasis: CuelumeEmphasis? = nil,
        direction: CuelumeDirection? = nil,
        key: CuelumeKeyRole? = nil,
        input: CuelumeInputMethod? = nil,
        theme: CuelumeTheme? = nil,
        duration: Double? = nil
    ) {
        self.volume = volume
        self.emphasis = emphasis
        self.direction = direction
        self.key = key
        self.input = input
        self.theme = theme
        self.duration = duration
    }
}

enum CuelumeFilterType: Sendable {
    case lowpass
    case highpass
    case bandpass
}

struct CuelumeLayer: Sendable {
    enum Kind: Sendable {
        case tone
        case noise
    }

    var kind: Kind
    var from: CuelumeEmphasis? = nil
    var frequency: Double = 440
    var filterType: CuelumeFilterType = .bandpass
    var filterFrequency: Double = 1000
    var filterQ: Double? = nil
    var glideTo: Double? = nil
    var glideTime: Double? = nil
    var attack: Double
    var decay: Double
    var peak: Double
    var offset: Double = 0
    var note: Bool = false
    var stretch: Bool = false
}

struct CuelumeVary: Sendable {
    let pitch: Double
    let level: Double
}

struct CuelumeRecipe: Sendable {
    var masterGain: Double
    var layers: [CuelumeLayer]
    var release: [CuelumeLayer]? = nil
    var walk: [Double]? = nil
    var vary: CuelumeVary? = nil
    var room: Double? = nil
}

// MARK: - Physical Material Builders (cuelume/dist/sounds/layers.js)

enum CuelumeBuilders {
    static let landed: Double = 2.0
    static let flatQ: Double = -3.0
    static let barModes: [(Double, Double)] = [(1.0, 1.0), (2.76, 0.3), (5.4, 0.1)]
    static let malletModes: [(Double, Double)] = [(1.0, 1.0), (3.99, 0.2)]
    private static let notePartials: [(Double, Double, Double)] = [
        (1.0, 1.0, 1.0),
        (2.0, 0.9, 0.5),
        (3.0, 1.0, 0.04),
        (4.0, 0.73, 0.056)
    ]

    static func tone(
        _ frequency: Double,
        attack: Double,
        decay: Double,
        peak: Double,
        glideTo: Double? = nil,
        glideTime: Double? = nil,
        from: CuelumeEmphasis? = nil,
        stretch: Bool = false
    ) -> CuelumeLayer {
        CuelumeLayer(
            kind: .tone, from: from, frequency: frequency,
            glideTo: glideTo, glideTime: glideTime,
            attack: attack, decay: decay, peak: peak, stretch: stretch
        )
    }

    static func noise(
        _ filterType: CuelumeFilterType,
        freq: Double,
        q: Double? = nil,
        attack: Double,
        decay: Double,
        peak: Double,
        glideTo: Double? = nil,
        glideTime: Double? = nil,
        from: CuelumeEmphasis? = nil,
        stretch: Bool = false
    ) -> CuelumeLayer {
        CuelumeLayer(
            kind: .noise, from: from, filterType: filterType,
            filterFrequency: freq, filterQ: q,
            glideTo: glideTo, glideTime: glideTime,
            attack: attack, decay: decay, peak: peak, stretch: stretch
        )
    }

    static func knock(_ frequency: Double, _ decay: Double, _ peak: Double, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        CuelumeLayer(
            kind: .tone, from: from, frequency: frequency * 1.6,
            glideTo: frequency, glideTime: 0.018,
            attack: 0.001, decay: decay, peak: peak
        )
    }

    static func struck(
        _ frequency: Double,
        _ decay: Double,
        _ peak: Double,
        _ material: [(Double, Double)],
        from: CuelumeEmphasis? = nil
    ) -> [CuelumeLayer] {
        material
            .filter { frequency * $0.0 <= 5000.0 }
            .enumerated()
            .map { index, pair in
                let (ratio, level) = pair
                let layerFrom: CuelumeEmphasis? = index == 0 ? from : (from ?? .normal)
                return CuelumeLayer(
                    kind: .tone, from: layerFrom, frequency: frequency * ratio,
                    attack: 0.003,
                    decay: max(0.028, decay / pow(ratio, 0.75)),
                    peak: peak * level
                )
            }
    }

    static func contact(_ hardness: Double, _ peak: Double, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        noise(.lowpass, freq: hardness, q: flatQ, attack: 0.001, decay: 0.0035, peak: peak, from: from)
    }

    static func ring(_ frequency: Double, _ peak: Double, filterQ: Double = 8.0, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        noise(.bandpass, freq: frequency, q: filterQ, attack: 0.001, decay: 0.0055, peak: peak, from: from)
    }

    static func click(_ frequency: Double, _ peak: Double, from: CuelumeEmphasis? = nil) -> [CuelumeLayer] {
        [
            ring(frequency, peak, filterQ: 8.0, from: from),
            ring(frequency * 0.675, peak * 0.5, filterQ: 2.0, from: from)
        ]
    }

    static func air(_ fromHz: Double, _ toHz: Double, _ decay: Double, _ peak: Double, filterQ: Double = 1.5, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        noise(.bandpass, freq: fromHz, q: filterQ, attack: 0.008, decay: decay, peak: peak, glideTo: toHz, glideTime: decay, from: from)
    }

    static func thud(_ frequency: Double, _ decay: Double, _ peak: Double, attack: Double = 0.001, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        noise(.lowpass, freq: frequency, q: 0.7, attack: attack, decay: decay, peak: peak, from: from)
    }

    static func note(_ frequency: Double, _ decay: Double, _ peak: Double, from: CuelumeEmphasis? = nil) -> [CuelumeLayer] {
        let attack = min(0.11, decay / 2.0)
        return notePartials.enumerated().map { idx, tuple in
            let (multiple, length, level) = tuple
            let layerFrom: CuelumeEmphasis? = idx < 2 ? from : (from ?? .normal)
            return CuelumeLayer(
                kind: .tone, from: layerFrom, frequency: frequency * multiple * 1.09,
                glideTo: frequency * multiple, glideTime: 0.015,
                attack: attack, decay: decay * length, peak: peak * level, note: true
            )
        }
    }

    static func slide(_ fromHz: Double, _ toHz: Double, _ time: Double, _ decay: Double, _ peak: Double, attack: Double = 0.002, from: CuelumeEmphasis? = nil, stretch: Bool = false) -> CuelumeLayer {
        tone(fromHz, attack: attack, decay: decay, peak: peak, glideTo: toHz, glideTime: time, from: from, stretch: stretch)
    }

    static func bloop(_ frequency: Double, _ decay: Double, _ peak: Double, attack: Double = 0.002, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        slide(frequency, frequency * 1.5, 0.04, decay, peak, attack: attack, from: from)
    }

    static func drip(_ frequency: Double, _ decay: Double, _ peak: Double, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        slide(frequency, frequency * 1.5, 0.012, decay, peak, attack: 0.001, from: from)
    }

    static func pop(_ filterFrequency: Double, _ peak: Double, from: CuelumeEmphasis? = nil) -> CuelumeLayer {
        noise(.lowpass, freq: filterFrequency, q: 0.9, attack: 0.001, decay: 0.0032, peak: peak, from: from)
    }
}

enum CuelumePalettes {
    private typealias B = CuelumeBuilders

    static func recipe(for sound: CuelumeSound, theme: CuelumeTheme) -> CuelumeRecipe {
        let table: [CuelumeSound: CuelumeRecipe]
        switch theme {
        case .default: table = defaultRecipes
        case .mech: table = mechRecipes
        case .bubble: table = bubbleRecipes
        case .press: table = pressRecipes
        }
        return table[sound] ?? defaultRecipes[.tap]!
    }

    // MARK: - Default Theme (cuelume/dist/sounds/recipes.js)

    static let defaultRecipes: [CuelumeSound: CuelumeRecipe] = [
        .tap: CuelumeRecipe(
            masterGain: 0.39,
            layers: [
                B.noise(.bandpass, freq: 4500, q: 1.2, attack: 0.001, decay: 0.00242, peak: 0.03, from: .normal),
                B.tone(1174.66, attack: 0.001, decay: 0.18, peak: 0.0135),
                B.tone(1180, attack: 0.001, decay: 0.164, peak: 0.008),
                B.tone(3242, attack: 0.001, decay: 0.0827, peak: 0.0055),
                B.knock(300, 0.0261, 0.02, from: .normal),
                B.tone(587.33, attack: 0.002, decay: 0.246, peak: 0.009, from: .strong),
                B.knock(150, 0.0489, 0.014, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.012, level: 0.12)
        ),
        .type: CuelumeRecipe(
            masterGain: 0.375,
            layers: [
                B.noise(.bandpass, freq: 3900, q: 0.8, attack: 0.001, decay: 0.00517, peak: 0.08),
                B.noise(.bandpass, freq: 1550, q: 3.5, attack: 0.001, decay: 0.0144, peak: 0.22, from: .normal),
                B.noise(.bandpass, freq: 310, q: 2.5, attack: 0.002, decay: 0.0254, peak: 0.35),
                B.noise(.bandpass, freq: 140, q: 2.0, attack: 0.002, decay: 0.037, peak: 0.45, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.07, level: 0.2)
        ),
        .select: CuelumeRecipe(
            masterGain: 0.306,
            layers: [
                B.noise(.bandpass, freq: 2800, q: 2.2, attack: 0.001, decay: 0.00749, peak: 0.16, from: .normal),
                B.knock(415, 0.0194, 0.03),
                B.knock(208, 0.0313, 0.025, from: .strong)
            ]
        ),
        .toggle: CuelumeRecipe(
            masterGain: 0.24,
            layers: [
                B.noise(.bandpass, freq: 1830, q: 1.6, attack: 0.001, decay: 0.0156, peak: 0.12),
                B.knock(330, 0.0339, 0.045),
                B.noise(.bandpass, freq: 3150, q: 1.6, attack: 0.001, decay: 0.0124, peak: 0.08, from: .normal),
                B.knock(165, 0.0375, 0.025, from: .strong)
            ]
        ),
        .open: CuelumeRecipe(
            masterGain: 0.335,
            layers: [
                B.noise(.bandpass, freq: 600, q: 1.4, attack: 0.05, decay: 0.0558, peak: 0.168, glideTo: 1500, glideTime: 0.1),
                B.tone(659.25, attack: 0.05, decay: 0.165, peak: 0.015),
                B.tone(1318.51, attack: 0.05, decay: 0.0883, peak: 0.005, from: .normal),
                B.noise(.lowpass, freq: 250, q: 0.7, attack: 0.04, decay: 0.0779, peak: 0.12, from: .strong)
            ]
        ),
        .close: CuelumeRecipe(
            masterGain: 0.258,
            layers: [
                B.noise(.bandpass, freq: 1400, q: 1.4, attack: 0.02, decay: 0.054, peak: 0.216, glideTo: 540, glideTime: 0.07),
                B.tone(261.63, attack: 0.003, decay: 0.104, peak: 0.02),
                B.noise(.bandpass, freq: 350, q: 2.0, attack: 0.001, decay: 0.0273, peak: 0.2, from: .normal),
                B.noise(.bandpass, freq: 165, q: 2.0, attack: 0.001, decay: 0.0345, peak: 0.3, from: .strong)
            ]
        ),
        .success: CuelumeRecipe(
            masterGain: 0.566,
            layers: [B.contact(1500, 0.04)]
                + B.struck(523.25, 0.333, 0.022, B.malletModes)
                + B.struck(783.99, 0.391, 0.02, B.malletModes)
                + B.struck(1318.51, 0.335, 0.014, B.malletModes)
                + B.struck(261.63, 0.469, 0.02, B.malletModes, from: .strong),
            room: B.landed
        ),
        .error: CuelumeRecipe(
            masterGain: 0.501,
            layers: [B.contact(900, 0.05)]
                + B.struck(293.66, 0.138, 0.04, B.malletModes)
                + B.struck(698.46, 0.106, 0.018, B.malletModes)
                + [B.noise(.bandpass, freq: 250, q: 1.5, attack: 0.001, decay: 0.0273, peak: 0.2, from: .strong)]
        ),
        .navigate: CuelumeRecipe(
            masterGain: 0.322,
            layers: [
                B.noise(.bandpass, freq: 400, q: 1.2, attack: 0.12, decay: 0.111, peak: 0.18, glideTo: 1100, glideTime: 0.21),
                B.noise(.lowpass, freq: 540, q: 0.7, attack: 0.09, decay: 0.109, peak: 0.045, from: .normal),
                B.noise(.lowpass, freq: 230, q: 0.7, attack: 0.1, decay: 0.144, peak: 0.1, from: .strong)
            ]
        ),
        .warning: CuelumeRecipe(
            masterGain: 0.437,
            layers: [B.contact(1200, 0.04)]
                + B.struck(440, 0.163, 0.038, B.malletModes)
                + B.struck(659.25, 0.145, 0.03, B.malletModes)
                + B.struck(220, 0.261, 0.02, B.malletModes, from: .strong)
        ),
        .loading: CuelumeRecipe(
            masterGain: 0.106,
            layers: [
                B.tone(196, attack: 0.35, decay: 0.969, peak: 0.03),
                B.tone(392, attack: 0.35, decay: 0.9, peak: 0.01),
                B.noise(.lowpass, freq: 500, q: 0.7, attack: 0.35, decay: 0.844, peak: 0.006, from: .normal),
                B.tone(98, attack: 0.35, decay: 1.04, peak: 0.02, from: .strong)
            ]
        ),
        .ready: CuelumeRecipe(
            masterGain: 0.467,
            layers: [B.contact(1500, 0.02)]
                + B.struck(392, 0.497, 0.026, B.barModes)
                + [B.tone(393.2, attack: 0.003, decay: 0.462, peak: 0.012)]
                + B.struck(196, 0.612, 0.016, B.barModes, from: .strong),
            room: B.landed
        ),
        .attention: CuelumeRecipe(
            masterGain: 0.551,
            layers: [B.contact(2500, 0.02)]
                + B.struck(880, 0.599, 0.018, B.barModes)
                + [B.tone(882, attack: 0.003, decay: 0.57, peak: 0.01)]
                + B.struck(1318.51, 0.559, 0.014, B.barModes)
                + B.struck(440, 0.649, 0.012, B.barModes, from: .strong)
        ),
        .count: CuelumeRecipe(
            masterGain: 0.336,
            layers: [
                B.noise(.bandpass, freq: 700, q: 1.2, attack: 0.15, decay: 0.611, peak: 0.05, glideTo: 1400, glideTime: 0.6, stretch: true),
                B.tone(1046.5, attack: 0.15, decay: 0.721, peak: 0.012, stretch: true),
                B.noise(.bandpass, freq: 2000, q: 2.0, attack: 0.15, decay: 0.652, peak: 0.02, glideTo: 3200, glideTime: 0.6, from: .normal, stretch: true),
                B.tone(261.63, attack: 0.15, decay: 0.758, peak: 0.015, from: .strong, stretch: true)
            ],
            vary: CuelumeVary(pitch: 0.02, level: 0.12)
        )
    ]

    // MARK: - Mech Theme (cuelume/dist/sounds/mech.js)

    static let mechRecipes: [CuelumeSound: CuelumeRecipe] = [
        .tap: CuelumeRecipe(
            masterGain: 0.964,
            layers: [
                B.noise(.bandpass, freq: 2650, q: 1.5, attack: 0.001, decay: 0.00413, peak: 0.08),
                B.knock(455, 0.0156, 0.02),
                B.noise(.bandpass, freq: 4600, q: 2.0, attack: 0.001, decay: 0.00222, peak: 0.05, from: .normal),
                B.noise(.bandpass, freq: 215, q: 2.0, attack: 0.001, decay: 0.0216, peak: 0.3, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.02, level: 0.1)
        ),
        .type: CuelumeRecipe(
            masterGain: 0.484,
            layers: [
                B.noise(.bandpass, freq: 3000, q: 1.2, attack: 0.001, decay: 0.003, peak: 0.1),
                B.noise(.bandpass, freq: 2150, q: 5.0, attack: 0.001, decay: 0.00737, peak: 0.18, from: .normal),
                B.noise(.bandpass, freq: 750, q: 3.0, attack: 0.001, decay: 0.00898, peak: 0.22),
                B.noise(.bandpass, freq: 330, q: 2.5, attack: 0.001, decay: 0.0173, peak: 0.3, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.05, level: 0.15)
        ),
        .select: CuelumeRecipe(
            masterGain: 0.295,
            layers: [
                B.noise(.bandpass, freq: 3650, q: 3.0, attack: 0.001, decay: 0.00273, peak: 0.2, from: .normal),
                B.noise(.bandpass, freq: 1500, q: 8.0, attack: 0.001, decay: 0.00762, peak: 0.35),
                B.tone(1480, attack: 0.001, decay: 0.0433, peak: 0.012),
                B.knock(250, 0.0188, 0.025, from: .strong)
            ]
        ),
        .toggle: CuelumeRecipe(
            masterGain: 0.293,
            layers: [
                B.noise(.bandpass, freq: 1650, q: 2.0, attack: 0.001, decay: 0.00381, peak: 0.14),
                B.knock(330, 0.0288, 0.04),
                B.noise(.bandpass, freq: 2650, q: 3.0, attack: 0.001, decay: 0.00553, peak: 0.18, from: .normal),
                B.noise(.bandpass, freq: 250, q: 2.0, attack: 0.001, decay: 0.0259, peak: 0.3, from: .strong)
            ]
        ),
        .open: CuelumeRecipe(
            masterGain: 0.869,
            layers: [
                B.noise(.bandpass, freq: 2150, q: 3.0, attack: 0.001, decay: 0.00375, peak: 0.16),
                B.noise(.bandpass, freq: 1160, q: 2.0, attack: 0.02, decay: 0.031, peak: 0.08, glideTo: 2150, glideTime: 0.05),
                B.noise(.bandpass, freq: 1330, q: 5.0, attack: 0.001, decay: 0.00763, peak: 0.14, from: .normal),
                B.noise(.bandpass, freq: 290, q: 2.0, attack: 0.001, decay: 0.0265, peak: 0.25, from: .strong)
            ]
        ),
        .close: CuelumeRecipe(
            masterGain: 0.96,
            layers: [
                B.noise(.bandpass, freq: 2150, q: 2.0, attack: 0.015, decay: 0.0288, peak: 0.04, glideTo: 1080, glideTime: 0.04),
                B.noise(.bandpass, freq: 1000, q: 4.0, attack: 0.001, decay: 0.00898, peak: 0.22),
                B.noise(.bandpass, freq: 3300, q: 2.0, attack: 0.001, decay: 0.003, peak: 0.1, from: .normal),
                B.noise(.bandpass, freq: 180, q: 2.0, attack: 0.001, decay: 0.0302, peak: 0.3, from: .strong)
            ]
        ),
        .success: CuelumeRecipe(
            masterGain: 0.662,
            layers: [B.contact(2200, 0.05)]
                + B.struck(698.46, 0.121, 0.03, B.barModes)
                + B.struck(1046.5, 0.149, 0.026, B.barModes)
                + B.struck(1760, 0.106, 0.018, B.barModes)
                + [B.noise(.bandpass, freq: 4150, q: 2.0, attack: 0.001, decay: 0.00324, peak: 0.06, from: .strong)]
        ),
        .error: CuelumeRecipe(
            masterGain: 0.59,
            layers: [B.noise(.bandpass, freq: 430, q: 4.0, attack: 0.001, decay: 0.0173, peak: 0.3)]
                + B.struck(293.66, 0.0678, 0.045, B.barModes)
                + B.struck(698.46, 0.0522, 0.02, B.barModes)
                + [
                    B.noise(.bandpass, freq: 1830, q: 3.0, attack: 0.001, decay: 0.006, peak: 0.1, from: .normal),
                    B.noise(.bandpass, freq: 150, q: 2.0, attack: 0.001, decay: 0.0345, peak: 0.3, from: .strong)
                ]
        ),
        .navigate: CuelumeRecipe(
            masterGain: 0.804,
            layers: [
                B.noise(.bandpass, freq: 750, q: 1.8, attack: 0.05, decay: 0.096, peak: 0.1, glideTo: 1400, glideTime: 0.13),
                B.noise(.bandpass, freq: 2500, q: 4.0, attack: 0.001, decay: 0.003, peak: 0.1, from: .normal),
                B.noise(.bandpass, freq: 250, q: 1.5, attack: 0.04, decay: 0.109, peak: 0.12, from: .strong)
            ]
        ),
        .warning: CuelumeRecipe(
            masterGain: 0.484,
            layers: [B.contact(2000, 0.05)]
                + B.struck(587.33, 0.0922, 0.04, B.barModes)
                + B.struck(880, 0.0969, 0.03, B.barModes)
                + [B.noise(.bandpass, freq: 300, q: 2.0, attack: 0.001, decay: 0.0265, peak: 0.25, from: .strong)]
        ),
        .loading: CuelumeRecipe(
            masterGain: 0.223,
            layers: [
                B.noise(.bandpass, freq: 500, q: 1.0, attack: 0.35, decay: 0.848, peak: 0.03),
                B.tone(233.08, attack: 0.35, decay: 0.965, peak: 0.015),
                B.noise(.bandpass, freq: 1000, q: 2.0, attack: 0.35, decay: 0.883, peak: 0.005, from: .normal),
                B.noise(.lowpass, freq: 250, q: 0.7, attack: 0.35, decay: 0.807, peak: 0.04, from: .strong)
            ]
        ),
        .ready: CuelumeRecipe(
            masterGain: 0.546,
            layers: [B.contact(2000, 0.05)]
                + B.struck(523.25, 0.178, 0.05, B.barModes)
                + B.struck(261.63, 0.242, 0.03, B.barModes, from: .strong)
        ),
        .attention: CuelumeRecipe(
            masterGain: 0.481,
            layers: [B.contact(2500, 0.04)]
                + B.struck(880, 0.231, 0.04, B.barModes)
                + B.struck(1318.51, 0.242, 0.03, B.barModes)
                + [B.noise(.bandpass, freq: 300, q: 2.0, attack: 0.001, decay: 0.0265, peak: 0.25, from: .strong)]
        ),
        .count: CuelumeRecipe(
            masterGain: 0.654,
            layers: [
                B.noise(.bandpass, freq: 500, q: 2.0, attack: 0.1, decay: 0.648, peak: 0.06, glideTo: 900, glideTime: 0.6, stretch: true),
                B.noise(.bandpass, freq: 1900, q: 4.0, attack: 0.1, decay: 0.606, peak: 0.03, glideTo: 3300, glideTime: 0.6, from: .normal, stretch: true),
                B.noise(.bandpass, freq: 220, q: 2.0, attack: 0.1, decay: 0.5, peak: 0.1, from: .strong, stretch: true)
            ],
            vary: CuelumeVary(pitch: 0.03, level: 0.1)
        )
    ]

    // MARK: - Bubble Theme (cuelume/dist/sounds/bubble.js)

    private static let bubbleLively = CuelumeVary(pitch: 0.06, level: 0.1)
    private static let steadyVary = CuelumeVary(pitch: 0.0, level: 0.08)

    static let bubbleRecipes: [CuelumeSound: CuelumeRecipe] = [
        .tap: CuelumeRecipe(
            masterGain: 0.411,
            layers: [
                B.knock(300, 0.0216, 0.06),
                B.bloop(600, 0.0489, 0.014, attack: 0.012),
                B.knock(600, 0.0165, 0.015, from: .normal),
                B.knock(150, 0.0389, 0.05, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.08, level: 0.1)
        ),
        .type: CuelumeRecipe(
            masterGain: 0.383,
            layers: [
                B.knock(415, 0.0151, 0.06),
                B.pop(2500, 0.03, from: .normal),
                B.knock(208, 0.0278, 0.05, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.1, level: 0.2)
        ),
        .select: CuelumeRecipe(
            masterGain: 0.214,
            layers: [
                B.drip(700, 0.0278, 0.05),
                B.pop(3000, 0.075, from: .normal),
                B.bloop(350, 0.0606, 0.03, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.03, level: 0.1)
        ),
        .toggle: CuelumeRecipe(
            masterGain: 0.175,
            layers: [
                B.noise(.lowpass, freq: 900, q: 0.9, attack: 0.001, decay: 0.00779, peak: 0.12),
                B.slide(330, 660, 0.06, 0.0791, 0.045, attack: 0.003),
                B.slide(990, 1485, 0.02, 0.045, 0.01, attack: 0.03, from: .normal),
                B.slide(165, 330, 0.06, 0.0969, 0.03, from: .strong)
            ],
            vary: CuelumeVary(pitch: 0.04, level: 0.1)
        ),
        .open: CuelumeRecipe(
            masterGain: 0.221,
            layers: [
                B.slide(220, 520, 0.14, 0.0692, 0.04, attack: 0.1),
                B.slide(330, 780, 0.14, 0.0866, 0.012, attack: 0.1, from: .normal),
                B.slide(110, 260, 0.14, 0.0969, 0.03, attack: 0.1, from: .strong)
            ],
            vary: bubbleLively
        ),
        .close: CuelumeRecipe(
            masterGain: 0.357,
            layers: [
                B.slide(700, 220, 0.07, 0.0905, 0.045, attack: 0.004),
                B.pop(1200, 0.06, from: .normal),
                B.slide(350, 110, 0.07, 0.121, 0.03, attack: 0.004, from: .strong)
            ],
            vary: bubbleLively
        ),
        .success: CuelumeRecipe(
            masterGain: 0.52,
            layers: [
                B.slide(523.25, 783.99, 0.08, 0.323, 0.04, attack: 0.003),
                B.slide(1046.5, 1567.98, 0.08, 0.12, 0.01, attack: 0.003, from: .normal),
                B.slide(261.63, 392, 0.08, 0.391, 0.02, attack: 0.003, from: .strong)
            ],
            vary: steadyVary,
            room: B.landed
        ),
        .error: CuelumeRecipe(
            masterGain: 0.387,
            layers: [
                B.slide(349.23, 261.63, 0.14, 0.226, 0.045, attack: 0.004),
                B.pop(900, 0.12, from: .normal),
                B.knock(147, 0.0556, 0.05, from: .strong)
            ],
            vary: steadyVary
        ),
        .navigate: CuelumeRecipe(
            masterGain: 0.554,
            layers: [
                B.slide(300, 1500, 0.09, 0.0943, 0.035, attack: 0.01),
                B.noise(.bandpass, freq: 1500, q: 1.0, attack: 0.02, decay: 0.0778, peak: 0.05, glideTo: 3000, glideTime: 0.09, from: .normal),
                B.slide(150, 600, 0.1, 0.125, 0.025, attack: 0.01, from: .strong)
            ],
            vary: bubbleLively
        ),
        .warning: CuelumeRecipe(
            masterGain: 0.436,
            layers: [
                B.slide(500, 440, 0.05, 0.181, 0.045),
                B.pop(1800, 0.09, from: .normal),
                B.tone(220, attack: 0.003, decay: 0.225, peak: 0.025, from: .strong)
            ],
            vary: steadyVary
        ),
        .loading: CuelumeRecipe(
            masterGain: 0.194,
            layers: [
                B.noise(.lowpass, freq: 900, q: 0.7, attack: 0.35, decay: 0.727, peak: 0.03),
                B.slide(400, 600, 0.35, 0.953, 0.016, attack: 0.35),
                B.noise(.bandpass, freq: 1800, q: 1.5, attack: 0.35, decay: 0.749, peak: 0.004, from: .normal),
                B.noise(.lowpass, freq: 400, q: 0.7, attack: 0.35, decay: 0.807, peak: 0.04, from: .strong)
            ],
            vary: steadyVary
        ),
        .ready: CuelumeRecipe(
            masterGain: 0.532,
            layers: [
                B.slide(1400, 700, 0.012, 0.0242, 0.03, attack: 0.001),
                B.slide(392, 587.33, 0.06, 0.288, 0.04, attack: 0.012),
                B.pop(2000, 0.03, from: .normal),
                B.slide(196, 294, 0.08, 0.391, 0.02, attack: 0.012, from: .strong)
            ],
            vary: steadyVary,
            room: B.landed
        ),
        .attention: CuelumeRecipe(
            masterGain: 0.666,
            layers: [
                B.slide(659.25, 880, 0.14, 0.295, 0.035, attack: 0.003),
                B.pop(2200, 0.12, from: .normal),
                B.bloop(329.63, 0.261, 0.02, from: .strong)
            ],
            vary: steadyVary
        ),
        .count: CuelumeRecipe(
            masterGain: 0.267,
            layers: [
                B.noise(.lowpass, freq: 900, q: 0.7, attack: 0.15, decay: 0.634, peak: 0.04, glideTo: 1800, glideTime: 0.6, stretch: true),
                B.slide(587.33, 880, 0.6, 0.717, 0.02, attack: 0.15, stretch: true),
                B.pop(1600, 0.05, from: .normal),
                B.slide(293.66, 440, 0.6, 0.717, 0.02, attack: 0.15, from: .strong, stretch: true)
            ],
            vary: bubbleLively
        )
    ]

    // MARK: - Press Theme (cuelume/dist/sounds/press.js)

    private static let pressWalk: [Double] = [0, 4, 9]

    static let pressRecipes: [CuelumeSound: CuelumeRecipe] = [
        .tap: CuelumeRecipe(
            masterGain: 0.0431,
            layers: B.click(4000, 0.53) + B.note(65.41, 1.36, 0.12) + [B.thud(200, 0.0472, 0.15, from: .strong)],
            release: B.click(4800, 0.28, from: .normal),
            walk: pressWalk,
            vary: steadyVary
        ),
        .type: CuelumeRecipe(
            masterGain: 0.297,
            layers: B.click(4200, 0.25) + [B.knock(305, 0.0288, 0.04), B.knock(150, 0.0424, 0.03, from: .strong)],
            release: [B.ring(4100, 0.08, from: .normal), B.ring(1000, 0.06, filterQ: 2.0, from: .normal), B.knock(414, 0.0216, 0.012, from: .normal)],
            vary: CuelumeVary(pitch: 0.08, level: 0.15)
        ),
        .select: CuelumeRecipe(
            masterGain: 0.442,
            layers: B.click(4800, 0.12) + [B.knock(700, 0.0196, 0.02), B.knock(350, 0.0326, 0.02, from: .strong)],
            release: [B.ring(4800, 0.03, from: .normal)],
            vary: CuelumeVary(pitch: 0.02, level: 0.1)
        ),
        .toggle: CuelumeRecipe(
            masterGain: 0.0571,
            layers: B.click(4000, 0.245) + [B.knock(330, 0.0389, 0.05)] + B.note(82.41, 0.324, 0.06) + [B.knock(165, 0.05, 0.05, from: .strong)],
            release: B.click(4800, 0.1, from: .normal),
            vary: steadyVary
        ),
        .open: CuelumeRecipe(
            masterGain: 0.0857,
            layers: B.click(4800, 0.15) + [B.knock(440, 0.0363, 0.03), B.air(1600, 3200, 0.035, 0.1)] + B.note(110, 0.827, 0.08) + [B.thud(260, 0.039, 0.12, from: .strong)],
            release: [B.ring(4800, 0.05, from: .normal)],
            walk: pressWalk,
            vary: steadyVary
        ),
        .close: CuelumeRecipe(
            masterGain: 0.099,
            layers: B.click(3200, 0.204) + [B.knock(130.81, 0.0432, 0.06), B.air(1800, 700, 0.04, 0.1, from: .normal)] + B.note(65.41, 0.258, 0.08) + [B.thud(180, 0.0364, 0.2, from: .strong)],
            vary: steadyVary
        ),
        .success: CuelumeRecipe(
            masterGain: 0.102,
            layers: B.note(261.63, 1.47, 0.072) + B.note(392, 1.51, 0.06) + B.note(659.25, 1.36, 0.045) + B.note(130.815, 1.64, 0.036, from: .strong),
            room: B.landed
        ),
        .error: CuelumeRecipe(
            masterGain: 0.0708,
            layers: B.note(110, 0.487, 0.12) + B.note(523.25, 0.461, 0.04) + [B.thud(200, 0.0545, 0.2, attack: 0.01), B.thud(120, 0.0727, 0.2, from: .strong)]
        ),
        .navigate: CuelumeRecipe(
            masterGain: 0.837,
            layers: B.click(4800, 0.15) + [B.air(600, 1400, 0.0877, 0.12, filterQ: 1.0), B.knock(587.33, 0.0207, 0.015, from: .normal), B.thud(300, 0.0487, 0.12, from: .strong)],
            vary: steadyVary
        ),
        .warning: CuelumeRecipe(
            masterGain: 0.0716,
            layers: B.note(220, 0.905, 0.096) + B.note(329.63, 0.84, 0.072) + B.note(110, 1.01, 0.048, from: .strong)
        ),
        .loading: CuelumeRecipe(
            masterGain: 0.0661,
            layers: [
                B.tone(196, attack: 0.35, decay: 0.889, peak: 0.05),
                B.tone(392, attack: 0.35, decay: 0.9, peak: 0.01, from: .normal),
                B.tone(98, attack: 0.35, decay: 0.969, peak: 0.03, from: .strong)
            ]
        ),
        .ready: CuelumeRecipe(
            masterGain: 0.0983,
            layers: B.note(196, 1.78, 0.108) + B.note(98, 1.98, 0.054, from: .strong),
            room: B.landed
        ),
        .attention: CuelumeRecipe(
            masterGain: 0.125,
            layers: B.note(440, 2.34, 0.067) + B.note(659.25, 2.24, 0.048) + B.note(880, 1.89, 0.024) + B.note(220, 2.61, 0.034, from: .strong)
        ),
        .count: CuelumeRecipe(
            masterGain: 0.362,
            layers: [
                B.noise(.bandpass, freq: 900, q: 2.0, attack: 0.15, decay: 0.568, peak: 0.08, glideTo: 1800, glideTime: 0.6, stretch: true),
                B.noise(.lowpass, freq: 200, q: 0.7, attack: 0.15, decay: 0.594, peak: 0.06, glideTo: 500, glideTime: 0.6, stretch: true),
                B.noise(.bandpass, freq: 2600, q: 4.0, attack: 0.15, decay: 0.587, peak: 0.02, glideTo: 3600, glideTime: 0.6, from: .normal, stretch: true),
                B.noise(.lowpass, freq: 150, q: 0.7, attack: 0.15, decay: 0.568, peak: 0.08, glideTo: 300, glideTime: 0.6, from: .strong, stretch: true)
            ],
            vary: CuelumeVary(pitch: 0.02, level: 0.1)
        )
    ]
}
