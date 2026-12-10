import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes README screenshots when launched with `--capture-docs`.
enum DocsCapture {
    static var isEnabled: Bool {
        CommandLine.arguments.contains("--capture-docs")
    }

    static var outputDirectory: URL {
        if let idx = CommandLine.arguments.firstIndex(of: "--capture-docs"),
           CommandLine.arguments.indices.contains(idx + 1),
           !CommandLine.arguments[idx + 1].hasPrefix("-") {
            return URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
        }
        // Prefer repo docs/ when running from a checkout; else ~/Desktop/DayCue-screenshots.
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let repoDocs = cwd.appendingPathComponent("docs/screenshots", isDirectory: true)
        if FileManager.default.fileExists(atPath: cwd.appendingPathComponent("Package.swift").path) {
            return repoDocs
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/DayCue-screenshots", isDirectory: true)
    }

    @discardableResult
    static func saveWindow(_ window: NSWindow?, name: String) -> Bool {
        guard let window else {
            print("docs-capture: no window for \(name)")
            return false
        }
        window.orderFrontRegardless()
        window.displayIfNeeded()
        let windowID = CGWindowID(window.windowNumber)
        guard let cgImage = CGWindowListCreateImage(
            .null,
            .optionIncludingWindow,
            windowID,
            [.boundsIgnoreFraming, .bestResolution]
        ) else {
            print("docs-capture: CGWindowListCreateImage failed for \(name)")
            return false
        }
        return writePNG(cgImage, name: name)
    }

    /// Capture a screen rect that covers several windows (popover + tooltip).
    @discardableResult
    static func saveScreenRect(_ rect: NSRect, name: String) -> Bool {
        guard rect.width > 2, rect.height > 2 else { return false }
        // CG prefers bottom-left global coords matching AppKit screen space.
        let cgRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        guard let cgImage = CGWindowListCreateImage(
            cgRect,
            .optionOnScreenBelowWindow,
            kCGNullWindowID,
            [.bestResolution]
        ) else {
            // Fallback: include all on-screen content in the rect.
            guard let fallback = CGWindowListCreateImage(
                cgRect,
                .optionOnScreenOnly,
                kCGNullWindowID,
                [.bestResolution]
            ) else {
                print("docs-capture: screen rect capture failed for \(name)")
                return false
            }
            return writePNG(fallback, name: name)
        }
        return writePNG(cgImage, name: name)
    }

    static func unionFrame(_ windows: [NSWindow?]) -> NSRect? {
        let frames = windows.compactMap { $0?.frame }.filter { $0.width > 1 && $0.height > 1 }
        guard let first = frames.first else { return nil }
        let pad: CGFloat = 12
        let united = frames.dropFirst().reduce(first) { $0.union($1) }
        return united.insetBy(dx: -pad, dy: -pad)
    }

    private static func writePNG(_ image: CGImage, name: String) -> Bool {
        let dir = outputDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            print("docs-capture: mkdir failed \(error)")
            return false
        }
        let url = dir.appendingPathComponent("\(name).png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            print("docs-capture: destination failed for \(name)")
            return false
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            print("docs-capture: finalize failed for \(name)")
            return false
        }
        print("docs-capture: wrote \(url.path)")
        return true
    }
}
