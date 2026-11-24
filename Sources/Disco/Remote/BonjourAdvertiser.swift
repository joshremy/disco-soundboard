import Foundation
import dnssd

/// Announces Disco's remote on the local network as "_disco-remote._tcp", so the Disco
/// Companion module can list this Mac without anyone typing an address. Kept separate from
/// the HTTP listener: if announcing fails (e.g. Local Network access is off), the remote
/// itself keeps working and the address can still be typed in.
@MainActor
final class BonjourAdvertiser {
    static let serviceType = "_disco-remote._tcp"
    private var service: DNSServiceRef?
    private var port: UInt16?

    /// Starts (or moves) the announcement. The name is the Mac's name, as in Finder's sidebar.
    func start(port: UInt16) {
        guard port != self.port || service == nil else { return }
        stop()
        var txt = TXTRecordRef()
        TXTRecordCreate(&txt, 0, nil)
        defer { TXTRecordDeallocate(&txt) }
        for (key, value) in [("app", "disco"), ("api", "/api"), ("remote", "/")] {
            value.withCString { pointer in
                _ = TXTRecordSetValue(&txt, key, UInt8(strlen(pointer)), pointer)
            }
        }
        var ref: DNSServiceRef?
        // No callback: registration happens in the system's mDNSResponder; errors are only
        // logged there, and the remote works with or without the announcement.
        let result = DNSServiceRegister(&ref, 0, 0, nil, Self.serviceType, nil, nil, port.bigEndian,
                                        TXTRecordGetLength(&txt), TXTRecordGetBytesPtr(&txt), nil, nil)
        if result == kDNSServiceErr_NoError, let ref {
            service = ref
            self.port = port
        }
    }

    func stop() {
        if let service { DNSServiceRefDeallocate(service) }
        service = nil
        port = nil
    }
}
