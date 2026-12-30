// A name for this Mac that phones can keep, such as propre-3f9a.local. Its number on the Wi-Fi can change, and macOS sometimes
// changes the name of the Mac itself, so an icon on a phone would stop working. The name is made once, by server.pl, and only
// given out here when a phone is or gets connected. Without it everything still works with the number.
import Foundation
import dnssd

final class PhoneName {
    private let log: (String) -> Void
    private var name = ""
    private var connection: DNSServiceRef?
    private var told: [String] = []      // the addresses that the name points to now
    private var timer: Timer?
    private var waitUntil = Date.distantPast

    init(log: @escaping (String) -> Void) { self.log = log }

    func keep(_ wanted: String) {
        guard wanted != name, wanted.range(of: "^propre-[0-9a-f]{4}\\.local$", options: .regularExpression) != nil else { return }
        name = wanted
        told = []
        waitUntil = .distantPast
        update()
        guard timer == nil else { return }
        let every = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.update() }   // another Wi-Fi, or a new number
        RunLoop.main.add(every, forMode: .common)
        timer = every
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        forget()
    }

    private func forget() {
        if let connection = connection { DNSServiceRefDeallocate(connection) }
        connection = nil
        told = []
    }

    private func update() {
        let now = PhoneName.addresses()
        guard Date() >= waitUntil, now.map(\.text) != told else { return }
        forget()
        guard !now.isEmpty else { return }
        var made: DNSServiceRef?
        guard DNSServiceCreateConnection(&made) == kDNSServiceErr_NoError, let ref = made else { return failed(0) }
        connection = ref
        DNSServiceSetDispatchQueue(ref, .main)
        for a in now {
            var record: DNSRecordRef?, ip = a.ip
            let error = DNSServiceRegisterRecord(ref, &record, DNSServiceFlags(kDNSServiceFlagsUnique), a.index, name,
                                                 UInt16(kDNSServiceType_A), UInt16(kDNSServiceClass_IN), 4, &ip, 120, { _, _, _, error, context in
                guard error != kDNSServiceErr_NoError, let context = context else { return }
                Unmanaged<PhoneName>.fromOpaque(context).takeUnretainedValue().failed(error)
            }, Unmanaged.passUnretained(self).toOpaque())
            if error != kDNSServiceErr_NoError { return failed(error) }
        }
        told = now.map(\.text)
        log("Phones can find this Mac as \(name)")
    }

    private func failed(_ error: DNSServiceErrorType) {
        log("The name for phones could not be used (\(error)). Phones use the number of this Mac.")
        waitUntil = Date().addingTimeInterval(60)
        DispatchQueue.main.async { self.forget() }   // not inside its own answer
    }

    private static func addresses() -> [(index: UInt32, ip: in_addr, text: String)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: [(index: UInt32, ip: in_addr, text: String)] = []
        for item in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let one = item?.pointee, let address = one.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(bitPattern: one.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0, flags & IFF_MULTICAST != 0 else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            let text = String(cString: inet_ntoa(ip))
            if !text.hasPrefix("169.254.") { found.append((if_nametoindex(one.ifa_name), ip, "\(String(cString: one.ifa_name)) \(text)")) }
        }
        return found.sorted { $0.text < $1.text }
    }
}
