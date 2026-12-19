import Foundation
import Darwin

/// Download / upload throughput in bytes per second.
public struct NetworkSpeed: Sendable, Equatable {
    public var download: Double
    public var upload: Double

    public init(download: Double, upload: Double) {
        self.download = download
        self.upload = upload
    }
}

/// Network throughput from the interfaces' byte counters: one `sysctl` (NET_RT_IFLIST2) per sample, no subprocesses.
///
/// Only Ethernet-type (Wi-Fi, Ethernet, Thunderbolt, AirDrop, USB tethering) and cellular interfaces count.
/// Loopback is local traffic, and VPN tunnels (utun / ipsec) and bridges carry packets that are also counted
/// on the physical interface underneath, so including them would double the numbers.
public final class NetworkMonitorService: @unchecked Sendable {
    private static let countedTypes: Set<UInt8> = [0x06 /* IFT_ETHER */, 0xff /* IFT_CELLULAR */]

    private struct Counters {
        var received: UInt64
        var sent: UInt64
    }

    private var previous: [UInt16: Counters] = [:]
    private var previousNanos: UInt64?
    private var buffer: [UInt8] = []

    public init() {}

    /// Bytes per second since the previous call; nil on the first call or if the counters can't be read.
    public func sample() -> NetworkSpeed? {
        // CLOCK_MONOTONIC keeps running while the Mac sleeps, so traffic during sleep (Power Nap) is spread
        // over the real time that passed rather than showing up as a spike right after waking.
        let now = clock_gettime_nsec_np(CLOCK_MONOTONIC)
        guard let current = readCounters() else {
            previous = [:]
            previousNanos = nil
            return nil
        }
        defer {
            previous = current
            previousNanos = now
        }
        guard let then = previousNanos, now > then else { return nil }

        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (index, counters) in current {
            guard let old = previous[index] else { continue }
            received &+= Self.delta(counters.received, since: old.received)
            sent &+= Self.delta(counters.sent, since: old.sent)
        }
        let seconds = Double(now - then) / 1_000_000_000
        return NetworkSpeed(download: Double(received) / seconds, upload: Double(sent) / seconds)
    }

    /// Bytes counted between two readings of one counter. The kernel gives non-root apps 32-bit counters
    /// (in `UInt64` fields) that wrap around at 4 GiB; a counter that drops by more than a plausible wrap
    /// means the interface was reset, which counts as nothing.
    static func delta(_ new: UInt64, since old: UInt64) -> UInt64 {
        if new >= old { return new - old }
        let wrapSize: UInt64 = 1 << 32
        guard old < wrapSize else { return 0 }
        let wrapped = wrapSize - old + new
        return wrapped < wrapSize / 2 ? wrapped : 0
    }

    /// Byte counters per interface index for the interfaces that count.
    private func readCounters() -> [UInt16: Counters]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        // Room for an interface appearing between the two calls.
        length += 1024
        if buffer.count < length { buffer = [UInt8](repeating: 0, count: length) }
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }

        var result: [UInt16: Counters] = [:]
        buffer.withUnsafeBytes { raw in
            let headerSize = MemoryLayout<if_msghdr>.size
            var offset = 0
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if Self.countedTypes.contains(info.ifm_data.ifi_type) {
                        result[info.ifm_index] = Counters(received: info.ifm_data.ifi_ibytes,
                                                          sent: info.ifm_data.ifi_obytes)
                    }
                }
                offset += messageLength
            }
        }
        return result
    }
}
