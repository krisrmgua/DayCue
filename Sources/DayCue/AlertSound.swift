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

    func play(times: Int = 1) {
        let count = max(1, min(10, times))
        guard let prototype = NSSound(named: NSSound.Name(rawValue)) else { return }
        let gap = max(0.05, prototype.duration + 0.05)
        for i in 0..<count {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * gap) {
                NSSound(named: NSSound.Name(self.rawValue))?.play()
            }
        }
    }
}
