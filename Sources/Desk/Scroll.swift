import Cocoa

/// Mouse wheel only (a trackpad or Magic Mouse sends continuous events and is left alone):
/// reverses the direction and turns each notch into a short eased glide, like Mos.
/// Needs Accessibility: the event tap swallows the wheel's own event and posts pixel steps instead.
final class Scroll: NSObject {
    static let shared = Scroll()
    private override init() { super.init() }

    private let defaults = UserDefaults.standard
    var smooth: Bool {
        get { defaults.object(forKey: "scroll.smooth") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "scroll.smooth") }
    }
    var reverse: Bool {
        get { defaults.object(forKey: "scroll.reverse") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "scroll.reverse") }
    }
    // Mos's values (step 35, speed 3, duration 3.9); `defaults write com.okan.desk scroll.step 50` to tune.
    private var step: Double { defaults.object(forKey: "scroll.step") as? Double ?? 35 }
    private var speed: Double { defaults.object(forKey: "scroll.speed") as? Double ?? 3 }
    private var duration: Double { defaults.object(forKey: "scroll.duration") as? Double ?? 3.9 }

    private var tap: CFMachPort?
    /// Where the glide is headed and how far it has got (px), Mos-style.
    private var target = (y: 0.0, x: 0.0), done = (y: 0.0, x: 0.0)
    /// The wheel event a glide started from: each frame is a copy of it with new deltas,
    /// sent straight to the app it was meant for (so the glide doesn't follow the pointer elsewhere).
    private var template: CGEvent?
    private var pid: pid_t = 0
    private var link: CADisplayLink?
    /// Marks the events we post, so the tap lets them through.
    private let marker: Int64 = 0x4445_534B
    private let deadZone = 1.0

    var running: Bool { tap != nil }

    /// False while Accessibility isn't granted.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        // Where Mos listens: after macOS has applied "natural scrolling" to the deltas, so reversing
        // them gives the classic (Windows) direction. At the plain session tap they come un-flipped.
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgAnnotatedSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                Unmanaged<Scroll>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        defaults.set(Date(), forKey: "scroll.tapStarted")   // for `defaults read com.okan.desk`
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type == .scrollWheel,
              event.getIntegerValueField(.eventSourceUserData) != marker,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              smooth || reverse
        else { return pass }

        let sign = reverse ? -1.0 : 1.0
        if !smooth {
            for f: CGEventField in [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                                    .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
                event.setIntegerValueField(f, value: -event.getIntegerValueField(f))
            }
            for f: CGEventField in [.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2] {
                event.setDoubleValueField(f, value: -event.getDoubleValueField(f))
            }
            return pass
        }

        // Mos's math: the wheel's pixel delta (macOS already speeds it up on a fast spin), at least
        // `step`, times `speed`, added to where the glide is headed.
        let y = usable(event, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventDeltaAxis1)
        let x = usable(event, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventDeltaAxis2)
        let fresh = link == nil
        if fresh {
            target = (0, 0); done = (0, 0)
        }
        // Turning the wheel the other way drops what's left of the glide on that axis.
        if y != 0, (y * sign > 0) != (target.y - done.y > 0), target.y != done.y { target.y = done.y }
        if x != 0, (x * sign > 0) != (target.x - done.x > 0), target.x != done.x { target.x = done.x }
        target.y += y * sign * speed
        target.x += x * sign * speed
        template = event.copy()
        pid = pid_t(event.getIntegerValueField(.eventTargetUnixProcessID))
        if fresh { startLink() }
        return nil
    }

    private func usable(_ e: CGEvent, _ pt: CGEventField, _ fixed: CGEventField, _ line: CGEventField) -> Double {
        var v = e.getDoubleValueField(pt)
        if v == 0 { v = e.getDoubleValueField(fixed) }
        if v == 0 { v = Double(e.getIntegerValueField(line)) }
        guard v != 0 else { return 0 }
        return v > 0 ? max(v, step) : -max(-v, step)
    }

    private func startLink() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let l = screen?.displayLink(target: self, selector: #selector(frame)) else { return }
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopLink() {
        link?.invalidate(); link = nil
        target = (0, 0); done = (0, 0)
    }

    /// One display refresh: cover `trans` of what's left (Mos: 1 - sqrt(duration / 5.2)).
    @objc private func frame() {
        let trans = max(0.02, 1 - (duration / 5.2).squareRoot())
        let step = (y: (target.y - done.y) * trans, x: (target.x - done.x) * trans)
        done.y += step.y; done.x += step.x
        if max(abs(step.y), abs(step.x)) > deadZone / 4, let e = template?.copy() {
            e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
            e.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: step.y)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: step.x)
            e.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: step.y)
            e.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: step.x)
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            if pid > 0 { e.postToPid(pid) } else { e.post(tap: .cgSessionEventTap) }
        }
        if max(abs(target.y - done.y), abs(target.x - done.x)) <= deadZone { stopLink() }
    }
}
