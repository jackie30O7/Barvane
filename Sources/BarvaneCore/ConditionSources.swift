import CoreGraphics
import IOKit.ps

/// The state of this Mac that `ShowConditions` needs.
package enum MacState {
    /// A display other than the built-in one, also one that mirrors it.
    package static var hasExternalDisplay: Bool {
        var displays = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    package static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return source as String == kIOPSBatteryPowerValue
    }
}

/// Calls back when the Mac changes between the power adapter and the battery.
@MainActor
package final class PowerWatch {
    private let onChange: @MainActor () -> Void
    private var source: CFRunLoopSource?

    package init(onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }

    package func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        // The source is on the main run loop, and `stop` removes it before self can go.
        source =
            IOPSCreateLimitedPowerNotification(
                { context in
                    guard let context else { return }
                    let watch = Unmanaged<PowerWatch>.fromOpaque(context).takeUnretainedValue()
                    MainActor.assumeIsolated { watch.onChange() }
                }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    package func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
    }
}
