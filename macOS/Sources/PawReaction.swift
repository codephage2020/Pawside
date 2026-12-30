import Foundation

/// Short, one-pet cues sampled by the normal 2D renderer. No game / feeding side effects.
struct PawReaction {
    enum Gesture {
        case photo(PhotoActivity), wave, work, think, duck, greet, rest, pounce, custom(PawCustomAction)

        init?(mood: PawMood, holdingPosition: Bool = false) {
            switch mood {
            case .working: self = .work
            case .thinking, .curious: self = .think
            case .alert: self = .wave
            case .error: self = .duck
            // Keep the ears below the pinned controls while the user is
            // reading a task or moving the pointer towards its buttons.
            case .success: self = holdingPosition ? .wave : .photo(.jump)
            case .happy: self = .greet
            case .sleepy: self = .rest
            case .neutral, .ime: return nil
            }
        }

        init?(action: String) {
            switch action {
            case "lick": self = .photo(.lick)
            case "stretch": self = .photo(.stretch)
            case "jump": self = .photo(.jump)
            case "belly": self = .photo(.belly)
            case "snack": self = .photo(.snack)
            case "petting": self = .photo(.petting)
            case "greet": self = .wave
            case "nap": self = .rest
            case "chase": self = .pounce
            default: return nil
            }
        }

        func duration(tempo: Double) -> Double {
            if case .custom(let action) = self { return Double(action.duration) / 1000 }
            return standardDuration * tempo
        }

        private var standardDuration: Double {
            switch self {
            case .photo(let action): return action.duration
            case .work: return 1.85
            case .rest: return 2.7
            case .greet: return 0.95
            default: return 1.4
            }
        }

        func pose(phase: Double, clock: Double, heading: Double = 0) -> Pose {
            // Settle at both ends so that the regular sprite transition can blend in.
            let u = min(1, max(0, phase))
            let amount = min(ease(u / 0.22), ease((1 - u) / 0.24))
            var pose = Pose(t: clock, heading: heading)
            switch self {
            case .custom(let action):
                if !action.beats.isEmpty {
                    pose.customBeat = action.beats[action.index(at: u)]
                    pose.customSheet = action.sheet
                }
            case .photo(let action):
                pose.photoAction = action.rawValue
                pose.photoPhase = u
            case .wave:
                // Two clear, evenly spaced lifts. A brief dip across the halfway
                // cell threshold otherwise produces a one-frame paw flicker.
                pose.tap = amount * (0.73 - 0.27 * cos(4 * .pi * u))
                pose.holdSeatedSide = true
            case .work:
                let beat = sin(u * .pi * 8)
                pose.typing = amount
                pose.pawL = amount * max(0, -beat)
                pose.pawR = amount * max(0, beat)
                pose.keySide = beat < 0 ? -1 : 1
            case .think:
                // One curious glance, then settle back on the same side.
                pose.watch = amount * sin(.pi * u)
                pose.holdSeatedSide = true
            case .duck:
                pose.duck = amount
            case .greet:
                pose.call = amount
                pose.suppressCallBubble = true
            case .rest:
                pose.nap = amount
            case .pounce:
                pose.bat = amount * pow(sin(.pi * u), 2)
            }
            return pose
        }
    }

    let pet: Pet
    let gesture: Gesture
    let start: TimeInterval
    let duration: TimeInterval
    var agentSource: String?

    func phase(at now: TimeInterval) -> Double { (now - start) / duration }
}
