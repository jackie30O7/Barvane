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

    /// The share of the charge below which `ShowRule.Condition.lowBattery` holds.
    package static let lowBattery = 0.2

    package static var isLowBattery: Bool {
        guard isOnBattery, let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return false }
        return list.contains { source in
            guard let power = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                power[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let now = power[kIOPSCurrentCapacityKey] as? Double, let full = power[kIOPSMaxCapacityKey] as? Double,
                full > 0
            else { return false }
            return now / full <= lowBattery
        }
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
    private var followsCharge = false

    package init(onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }

    /// - Parameter charge: also call back as the charge changes, about once a minute.
    package func start(charge: Bool = false) {
        guard source == nil || charge != followsCharge else { return }
        stop()
        followsCharge = charge
        let context = Unmanaged.passUnretained(self).toOpaque()
        // The source is on the main run loop, and `stop` removes it before self can go.
        let changed: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let watch = Unmanaged<PowerWatch>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watch.onChange() }
        }
        source =
            (charge
            ? IOPSNotificationCreateRunLoopSource(changed, context)
            : IOPSCreateLimitedPowerNotification(changed, context))?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    package func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
    }
}
