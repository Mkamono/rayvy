import Foundation
import IOKit

/// DDC/CI VCP 0x10 on a single external Apple Silicon display.
/// Resolve private IOKit symbols lazily so missing APIs never prevent Rayvy starting.
enum MonitorBrightness {
    enum Request: Equatable {
        case read, set(Int), step(Int)

        func target(current: Int, maximum: Int) -> Int? {
            switch self {
            case .read: return nil
            case .set(let percent): return (percent * maximum + 50) / 100
            case .step(let delta):
                let step = max(1, (abs(delta) * maximum + 50) / 100)
                return min(maximum, max(0, current + (delta > 0 ? step : -step)))
            }
        }
    }

    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static func externalService() -> CFTypeRef? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOAVServiceCreateWithService") else { return nil }
        let create = unsafeBitCast(symbol, to: Create.self)
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == 0 else { return nil }
        defer { IOObjectRelease(iterator) }
        var external: CFTypeRef?
        while true {
            let proxy = IOIteratorNext(iterator)
            if proxy == 0 { return external }
            defer { IOObjectRelease(proxy) }
            let location = IORegistryEntryCreateCFProperty(proxy, "Location" as CFString, nil, 0)?.takeRetainedValue()
            guard location as? String == "External" else { continue }
            guard external == nil else { return nil }
            external = create(nil, proxy)?.takeRetainedValue()
        }
    }

    static func decode(_ bytes: [UInt8]) -> (current: Int, maximum: Int)? {
        guard bytes.count >= 11, bytes.starts(with: [0x6e, 0x88, 2, 0, 0x10]),
              bytes.prefix(11).reduce(0x50, ^) == 0 else { return nil }
        let maximum = Int(bytes[6]) * 256 + Int(bytes[7])
        let current = Int(bytes[8]) * 256 + Int(bytes[9])
        guard maximum > 0, current <= maximum else { return nil }
        return (current, maximum)
    }

    // Run on the serial DDC queue, never on the UI thread.
    static func perform(_ request: Request) -> Int? {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)
        guard let service = externalService(),
              let send = dlsym(handle, "IOAVServiceWriteI2C"),
              let receive = dlsym(handle, "IOAVServiceReadI2C") else { return nil }
        let write = unsafeBitCast(send, to: Transfer.self)
        let read = unsafeBitCast(receive, to: Transfer.self)
        func sendPacket(_ payload: [UInt8]) -> Bool {
            var packet = payload + [payload.reduce(0x6e ^ 0x51, ^)]
            usleep(10000)
            return packet.withUnsafeMutableBytes {
                write(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) == 0
            }
        }
        // Some displays require the same request twice, 10 ms apart.
        func transmit(_ payload: [UInt8]) -> Bool {
            sendPacket(payload) && sendPacket(payload)
        }
        func sample() -> (current: Int, maximum: Int)? {
            for delay in [32000, 33000, 30000, 35000, 32000, 50000, 32000, 31000] {
                guard transmit([0x82, 1, 0x10]) else { continue }
                usleep(useconds_t(delay))
                var reply = [UInt8](repeating: 0, count: 12)
                if read(service, 0x37, 0x51, &reply, 12) == 0, let value = decode(reply) { return value }
            }
            return nil
        }
        guard let (current, maximum) = sample() else { return nil }
        if let target = request.target(current: current, maximum: maximum), target != current {
            guard (0...maximum).contains(target),
                  transmit([0x84, 3, 0x10, UInt8(target >> 8), UInt8(target & 255)]) else { return nil }
            usleep(60000)
            if sample()?.current != target {
                // Retry an absolute value, never apply the relative step twice.
                guard transmit([0x84, 3, 0x10, UInt8(target >> 8), UInt8(target & 255)]) else { return nil }
                usleep(80000)
                guard sample()?.current == target else { return nil }
            }
            return (target * 100 + maximum / 2) / maximum
        }
        return (current * 100 + maximum / 2) / maximum
    }
}

extension MonitorBrightness.Request {
    static func parse(_ query: String) -> Self? {
        let parts = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard let first = parts.first, ["brightness", "bright", "br", "明るさ", "輝度"].contains(String(first)) else { return nil }
        if parts.count == 1 { return .read }
        guard parts.count == 2 else { return nil }
        var number = parts[1]
        if number.last == "%" { number.removeLast() }
        guard number.allSatisfy(\.isNumber), let percent = Int(number), (0...100).contains(percent) else { return nil }
        return .set(percent)
    }
}

@MainActor
final class BrightnessController {
    static let shared = BrightnessController()
    private let queue = DispatchQueue(label: "dev.rayvy.brightness", qos: .userInitiated)
    private var pending: [MonitorBrightness.Request] = []
    private var busy = false
    var onResult: ((MonitorBrightness.Request, Int?) -> Void)?

    func submit(_ request: MonitorBrightness.Request) {
        // Coalesce keyboard repeats while a slow monitor is responding.
        if case .step(let delta) = request, case .step(let previous) = pending.last {
            pending.removeLast()
            let total = min(100, max(-100, previous + delta))
            if total != 0 { pending.append(.step(total)) }
        } else if request != .read || pending.isEmpty {
            pending.append(request)
        }
        runNext()
    }

    private func runNext() {
        guard !busy, !pending.isEmpty else { return }
        busy = true
        let request = pending.removeFirst()
        queue.async {
            let result = MonitorBrightness.perform(request)
            DispatchQueue.main.async {
                self.busy = false
                self.onResult?(request, result)
                self.runNext()
            }
        }
    }
}
