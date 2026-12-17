import Foundation
import Darwin

/// Display local Wi-Fi addresses for networks where Bonjour browsing is unavailable.
nonisolated enum LocalAddresses {
    static var wifi: [String] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else { return [] }
        defer { freeifaddrs(interfaces) }
        var result: [String] = []
        var pointer = interfaces
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            let info = current.pointee
            guard let address = info.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: info.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result.append(String(cString: host))
            }
        }
        return result.sorted()
    }
}
