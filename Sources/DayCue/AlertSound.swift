import AppKit

enum AlertSound: String, CaseIterable, Identifiable {
    case ping = "Ping"
    case glass = "Glass"
    case pop = "Pop"
    case hero = "Hero"
    case submarine = "Submarine"
    case funk = "Funk"

    var id: String { rawValue }

    var title: String { rawValue }

    func play() {
        NSSound(named: NSSound.Name(rawValue))?.play()
    }
}
