// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookWeb/Sources/NookWeb/SidebarWidth.swift Packages/NookWeb/Checks/SidebarWidthCheck.swift -o /tmp/sw && /tmp/sw

import Foundation

@main
struct SidebarWidthCheck {
    static func main() {
        precondition(SidebarWidth.resolve(proposed: 30) == 0, "below 40 hides")
        precondition(SidebarWidth.resolve(proposed: 80) == 76, "Albor: narrow is the icon strip")
        precondition(SidebarWidth.resolve(proposed: 129) == 76)
        precondition(SidebarWidth.resolve(proposed: 140) == 164)
        precondition(SidebarWidth.resolve(proposed: 600) == 500)
        precondition(SidebarWidth.resolve(proposed: 236) == 224, "snaps within 14 of the default")
        precondition(SidebarWidth.resolve(proposed: 238) == 224)
        precondition(SidebarWidth.resolve(proposed: 210) == 224)
        precondition(SidebarWidth.resolve(proposed: 239) == 239)
        precondition(SidebarWidth.resolve(proposed: 200) == 200)
        precondition(SidebarWidth.snapped(proposed: 236) && !SidebarWidth.snapped(proposed: 239))

        precondition(SpaceSwitcher.itemSize(available: 160, count: 20) == 8, "floor")
        precondition(SpaceSwitcher.itemSize(available: 160, count: 3) == 24, "ceiling")
        precondition(SpaceSwitcher.itemSize(available: 160, count: 8) == 16.5)
        precondition(SpaceSwitcher.itemSize(available: 160, count: 0) == 24, "no spaces")
        precondition(SpaceSwitcher.isCompact(itemSize: 21))
        precondition(!SpaceSwitcher.isCompact(itemSize: 22))

        // Dragging in from the left: snaps at 224 with a haptic, holds, frees at speed.
        var d = SidebarDrag(startingWidth: 300)
        precondition(d.update(raw: 246, velocity: -100, now: 0) == .init(width: 246, haptic: false))
        precondition(d.update(raw: 231, velocity: -100, now: 0.1) == .init(width: 224, haptic: true))
        precondition(d.update(raw: 221, velocity: -20, now: 0.2) == .init(width: 224, haptic: false), "slow stays")
        precondition(d.update(raw: 216, velocity: -60, now: 0.3) == .init(width: 216, haptic: false), "fast frees, inside the debounce")
        precondition(d.update(raw: 222, velocity: 10, now: 0.4).width == 222, "no re-snap until out of the zone")
        precondition(d.update(raw: 190, velocity: -10, now: 0.5).width == 190)
        precondition(d.update(raw: 80, velocity: -10, now: 0.6).width == 76, "compact")
        var e = SidebarDrag(startingWidth: 224)
        precondition(e.update(raw: 228, velocity: 5, now: 0).width == 224, "starts snapped")
        precondition(e.update(raw: 229, velocity: 80, now: 1).width == 229)

        // Eight spaces in the default sidebar's switcher row (about 148 pt) fit without scrolling.
        let size = SpaceSwitcher.itemSize(available: 148, count: 8)
        let gap = SpaceSwitcher.gap(available: 148, count: 8, size: size)
        precondition(size * 8 + gap * 7 <= 148 && gap >= 0)
        precondition(SpaceSwitcher.gap(available: 400, count: 3, size: 24) == SpaceSwitcher.gap, "roomy rows keep the full gap")

        var v = DragVelocity(startTime: 0)
        _ = v.add(dx: 1, time: 0.01)
        _ = v.add(dx: 1, time: 0.02)
        _ = v.add(dx: 1, time: 0.03)
        precondition(abs(v.add(dx: 1, time: 0.04) - 100) < 0.001, "4 dx of 1 over 40 ms")
        precondition(abs(v.add(dx: 3, time: 0.05) - 150) < 0.001, "window drops the oldest sample")
        var w = DragVelocity(startTime: 0); precondition(w.add(dx: 1, time: 0) == 240, "dt floor")
        print("SidebarWidthCheck passed")
    }
}
