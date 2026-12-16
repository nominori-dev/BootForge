import DiskArbitration
import Foundation

/// Calls `onChange` on the main queue whenever any disk appears or disappears,
/// so the drive list stays current without polling. Events are bursty; callers should debounce.
public final class DiskWatcher {
    private let session: DASession
    private let onChange: () -> Void

    public init?(onChange: @escaping () -> Void) {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return nil }
        self.session = session
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, Self.callback, context)
        DARegisterDiskDisappearedCallback(session, nil, Self.callback, context)
        DASessionSetDispatchQueue(session, .main)
    }

    deinit {
        DASessionSetDispatchQueue(session, nil)
        let callback = unsafeBitCast(Self.callback, to: UnsafeMutableRawPointer.self)
        DAUnregisterCallback(session, callback, Unmanaged.passUnretained(self).toOpaque())
    }

    private static let callback: DADiskAppearedCallback = { _, context in
        guard let context else { return }
        Unmanaged<DiskWatcher>.fromOpaque(context).takeUnretainedValue().onChange()
    }
}
