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
        AlertSoundPlayer.shared.play(named: rawValue, times: max(1, min(10, times)))
    }
}

/// Keeps `NSSound` alive until each play finishes, then queues the next repeat.
/// Fire-and-forget `NSSound(named:)?.play()` drops the object under ARC so later
/// repeats often never audibly complete (e.g. 3× sounding like 2×).
private final class AlertSoundPlayer: NSObject, NSSoundDelegate {
    static let shared = AlertSoundPlayer()

    private var remaining = 0
    private var soundName = ""
    private var current: NSSound?

    func play(named name: String, times: Int) {
        remaining = times
        soundName = name
        current?.stop()
        current = nil
        playNext()
    }

    private func playNext() {
        guard remaining > 0 else {
            current = nil
            return
        }
        remaining -= 1
        guard let sound = NSSound(named: NSSound.Name(soundName)) else {
            current = nil
            return
        }
        sound.delegate = self
        current = sound
        if !sound.play() {
            // play() can fail if a previous instance is still settling — retry shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.remaining += 1
                self?.playNext()
            }
        }
    }

    func sound(_ sound: NSSound, didFinishPlaying successfully: Bool) {
        guard sound === current else { return }
        // Small gap so system sounds don’t clip into each other.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.playNext()
        }
    }
}
