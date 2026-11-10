import Cocoa

/// Mouse wheel only (a trackpad or Magic Mouse sends continuous events and is left alone):
/// reverses the direction and turns each notch into a short eased glide, like Mos.
/// Needs Accessibility: the event tap swallows the wheel's own event and posts pixel steps instead.
final class Scroll {
    static let shared = Scroll()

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
    private var restY = 0.0, restX = 0.0
    private var flags: CGEventFlags = []
    private var timer: Timer?
    /// Marks the events we post, so the tap lets them through.
    private let marker: Int64 = 0x4445_534B

    var running: Bool { tap != nil }

    /// False while Accessibility isn't granted.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                Unmanaged<Scroll>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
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

        let y = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
        let x = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
        // A notch is `step` px; macOS already grows the line count on a fast spin, `speed` scales it.
        let px = step * speed / 2
        // Turning the other way drops what's left of the glide.
        if y != 0, restY != 0, (y * sign > 0) != (restY > 0) { restY = 0 }
        if x != 0, restX != 0, (x * sign > 0) != (restX > 0) { restX = 0 }
        restY += y * sign * px
        restX += x * sign * px
        flags = event.flags
        glide()
        return nil
    }

    private func glide() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.frame() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func frame() {
        // Each frame covers a share of what's left: a longer duration, a longer tail.
        let share = min(0.5, 1.0 / (duration * 3))
        let dy = take(&restY, share), dx = take(&restX, share)
        if dy == 0 && dx == 0 {
            timer?.invalidate(); timer = nil
            return
        }
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                              wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        e.setIntegerValueField(.eventSourceUserData, value: marker)
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.flags = flags
        e.post(tap: .cgSessionEventTap)
    }

    /// Whole pixels to move now (at least one while any is left), taken out of `rest`.
    private func take(_ rest: inout Double, _ share: Double) -> Int32 {
        guard abs(rest) >= 1 else { rest = 0; return 0 }
        var n = (rest * share).rounded(.towardZero)
        if n == 0 { n = rest > 0 ? 1 : -1 }
        rest -= n
        return Int32(n)
    }
}
