import AppKit
import CoreText
import CoreGraphics
import Observation
import os
import SwiftUI

/// A cat beside the notch that drums along while you type, after the VS Code extension
/// [kitgore/BongoCat](https://github.com/kitgore/BongoCat). Keys come from a listen-only event tap, which needs
/// Input Monitoring; only the fact that a key went down is used, never which key it was.
@Observable
final class BongoCat {
    enum Paw { case left, right }

    /// Typing is under way: two keys came close together, and the last one was recent.
    private(set) var typing = false { didSet { if typing != oldValue { draw() } } }
    /// The paw that's down on the bongo.
    private(set) var paw: Paw = .left { didSet { draw() } }

    /// Two keys this close count as typing; a lone key doesn't wake the cat.
    private static let burst: TimeInterval = 0.6
    /// How long the cat keeps drumming after the last key.
    private static let linger: TimeInterval = 0.7

    private let prefs: Preferences
    @ObservationIgnored private let log = Logger(subsystem: "com.odexion.notchy", category: "bongo")
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var lastKey: Date?
    @ObservationIgnored private var restWork: DispatchWorkItem?
    @ObservationIgnored private var retry: Timer?
    @ObservationIgnored private var item: NSStatusItem?

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    /// Starts or stops listening to match the switch in Settings.
    func pace() {
        if prefs.has(.bongoCat) {
            show()
            listen()
        } else {
            stop()
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
        }
    }

    // MARK: Menu bar

    static let font: NSFont? = {
        guard let url = Resource.url("bongocat", "woff"), let data = try? Data(contentsOf: url),
              let descriptor = (CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor])?.first
        else { return nil }
        return CTFontCreateWithFontDescriptor(descriptor, NSStatusBar.system.thickness - 6, nil) as NSFont
    }()

    private func show() {
        guard item == nil else { return }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item?.button?.toolTip = "Bongo Cat"
        draw()
    }

    /// Each pose is two glyphs from BongoCat's font (MIT, see Resources/BongoCat-LICENSE.txt): the cat's left half
    /// and its right half. b and c have their paws up; d and a put the left or right paw down on the bongo.
    private func draw() {
        guard let button = item?.button, let font = Self.font else { return }
        let pose = !typing ? "bc" : paw == .left ? "dc" : "ba"
        func line(_ pose: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: pose, attributes: [.font: font, .foregroundColor: NSColor.black.cgColor]))
        }
        /// The glyphs' own outlines, from the baseline; the font's line metrics leave room the cat doesn't use.
        func ink(_ pose: String) -> CGRect { CTLineGetBoundsWithOptions(line(pose), .useGlyphPathBounds) }
        // The image is cropped to the cat and the menu bar centers it. The drumming poses add tap marks under the
        // bongo, so the same room is left above the cat: its body stays centered and doesn't jump between poses.
        let body = ink("bc")
        let all = body.union(ink("dc")).union(ink("ba"))
        let below = body.minY - all.minY
        let size = NSSize(width: ceil(all.width), height: ceil(body.height + below * 2))
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.textPosition = CGPoint(x: -all.minX, y: below - body.minY)
            CTLineDraw(line(pose), context)
            return true
        }
        image.isTemplate = true  // Takes the menu bar's own color, light or dark.
        button.image = image
        button.title = ""
    }

    private func listen() {
        guard tap == nil else { return }
        log.notice("listen: access \(CGPreflightListenEventAccess())")
        // Without Input Monitoring a tap is still created but never sees a key, so check first.
        guard CGPreflightListenEventAccess() else { return waitForAccess() }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                           eventsOfInterest: mask, callback: { _, type, event, info in
            if let info {
                let cat = Unmanaged<BongoCat>.fromOpaque(info).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = cat.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    cat.key()
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me) else { return waitForAccess() }
        log.notice("tap created")
        tap = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    /// Asks for Input Monitoring once, then looks again now and then until it's granted.
    private func waitForAccess() {
        guard retry == nil else { return }
        CGRequestListenEventAccess()
        retry = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, prefs.has(.bongoCat), CGPreflightListenEventAccess() else { return }
            retry?.invalidate()
            retry = nil
            listen()
        }
        retry?.tolerance = 1
    }

    private func stop() {
        retry?.invalidate()
        retry = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        restWork?.cancel()
        typing = false
    }

    private func key() {
        let now = Date()
        defer { lastKey = now }
        if !typing {
            guard let last = lastKey, now.timeIntervalSince(last) < Self.burst else { return }
            typing = true
        }
        paw = paw == .left ? .right : .left
        restWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.typing = false }
        restWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger, execute: work)
    }
}
