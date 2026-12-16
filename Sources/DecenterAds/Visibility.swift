import UIKit

/// Continuous on-screen time, measured by the clock rather than by counting timer ticks.
/// A gap between ticks (timer stopped, app suspended) restarts it: nobody saw the ad during the gap.
struct VisibleClock {
    static let maxGap: TimeInterval = 0.75

    private var since: Date?
    private var last: Date?

    mutating func reset() {
        since = nil
        last = nil
    }

    /// Call while the view is visible. Returns how long it has been visible without a break.
    mutating func tick(now: Date = Date()) -> TimeInterval {
        if let last = last, now.timeIntervalSince(last) <= Self.maxGap, let since = since {
            self.last = now
            return now.timeIntervalSince(since)
        }
        since = now
        last = now
        return 0
    }
}

extension UIView {
    /// At least 50% of the view is on screen, in an active app.
    @MainActor
    var isHalfVisible: Bool {
        guard let window = window, UIApplication.shared.applicationState == .active,
              !isHidden, alpha > 0.01, bounds.width > 0, bounds.height > 0 else { return false }
        let visible = convert(bounds, to: window).intersection(window.bounds)
        guard !visible.isNull else { return false }
        return (visible.width * visible.height) / (bounds.width * bounds.height) >= 0.5
    }
}
