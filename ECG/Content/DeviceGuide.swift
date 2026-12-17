import Foundation

struct GuideStep: Identifiable {
    let id = UUID()
    let symbol: String
    let title: String
    let detail: String
}

/// Step-by-step instructions for putting on each device.
enum DeviceGuide {
    /// Placeholder steps until RCBE confirms how the vest is put on.
    static func vestSteps(childName: String, position: RecordingPosition) -> [GuideStep] {
        [
            positionStep(childName: childName, position: position),
            GuideStep(
                symbol: "tshirt",
                title: String(localized: "Take off \(childName)'s top"),
                detail: String(localized: "The electrodes need to touch bare skin.")
            ),
            GuideStep(
                symbol: "tshirt.fill",
                title: String(localized: "Put the vest on and fasten it"),
                detail: String(localized: "Electrodes facing the skin. Snug but comfortable: one finger fits under the strap.")
            ),
            GuideStep(
                symbol: "hand.point.up.left.fill",
                title: String(localized: "Press each electrode against the skin"),
                detail: String(localized: "Gently press electrodes 1 to 5 so they all touch the skin.")
            ),
            GuideStep(
                symbol: "power.circle.fill",
                title: String(localized: "Switch the vest on"),
                detail: String(localized: "Keep the phone close by. The app finds the vest by itself.")
            ),
        ]
    }

    /// Based on Apple's instructions: https://support.apple.com/en-us/120278
    static func watchSteps(childName: String, position: RecordingPosition) -> [GuideStep] {
        [
            positionStep(childName: childName, position: position),
            GuideStep(
                symbol: "applewatch",
                title: String(localized: "Put the watch on \(childName)'s wrist"),
                detail: String(localized: "Use the wrist set in the Watch app, usually the left. Fasten the band snugly so the back of the watch touches the skin.")
            ),
            GuideStep(
                symbol: "hand.raised.fill",
                title: String(localized: "Rest \(childName)'s arms"),
                detail: String(localized: "On the bed or in the lap. Keep the wrist dry and stay away from electronics that are plugged in.")
            ),
            GuideStep(
                symbol: "heart.text.square.fill",
                title: String(localized: "Open the ECG app on the watch"),
                detail: String(localized: "Press the Digital Crown, then find and tap the ECG app.")
            ),
            GuideStep(
                symbol: "hand.point.up.left.fill",
                title: String(localized: "Hold a finger on the Digital Crown"),
                detail: String(localized: "Use a finger from \(childName)'s other hand. Just touch it, don't press. Keep still for 30 seconds.")
            ),
            GuideStep(
                symbol: "checkmark.circle.fill",
                title: String(localized: "Wait for the watch to finish"),
                detail: String(localized: "The watch shows its own message when it's done. Then come back to this phone.")
            ),
        ]
    }

    private static func positionStep(childName: String, position: RecordingPosition) -> GuideStep {
        GuideStep(
            symbol: position.symbol,
            title: position.instruction(childName: childName),
            detail: String(localized: "Calm and not crying. A favourite toy or a quiet story can help.")
        )
    }
}
