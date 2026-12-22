import Foundation
import IOBluetooth

// Private API: IOBluetooth has no public power switch. blueutil relies on
// the same pair.
@_silgen_name("IOBluetoothPreferenceGetControllerPowerState")
func getPower() -> Int32
@_silgen_name("IOBluetoothPreferenceSetControllerPowerState")
func setPower(_ state: Int32)

let usage = "usage: bt [on | off | toggle | connect <device> | "
    + "disconnect <device> | scan [seconds]]"

func fail(_ message: String, _ code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("bt: \(message)\n".utf8))
    exit(code)
}

// Power and connection changes land a moment after the call returns.
func wait(_ done: () -> Bool) -> Bool {
    for _ in 0..<50 {
        if done() { return true }
        usleep(100_000)
    }
    return done()
}

func paired() -> [IOBluetoothDevice] {
    IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
}

func line(_ d: IOBluetoothDevice) -> String {
    let state = d.isConnected() ? "on " : "off"
    return "\(state) \(d.addressString ?? "?") \(d.name ?? "?")"
}

func device(_ query: String) -> IOBluetoothDevice {
    let devices = paired()
    let hits = resolve(
        query, names: devices.map { $0.name ?? "" },
        addresses: devices.map { $0.addressString ?? "" })
    switch hits.count {
    case 1:
        return devices[hits[0]]
    case 0:
        fail("no paired device matches \(query)")
    default:
        let list = hits.map { "  " + line(devices[$0]) }
        fail("\(query) matches several devices:\n"
            + list.joined(separator: "\n"))
    }
}

func power(_ on: Bool) {
    setPower(on ? 1 : 0)
    if !wait({ (getPower() == 1) == on }) {
        fail("power did not turn \(on ? "on" : "off")")
    }
}

final class Inquiry: NSObject, IOBluetoothDeviceInquiryDelegate {
    func deviceInquiryDeviceFound(
        _ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!
    ) {
        // Asking the device anything here, isConnected() too, stalls the
        // inquiry: one device in 50 s instead of six.
        print(device.addressString ?? "?", device.name ?? "?")
    }
}

// The inquiry ignores inquiryLength and may never report completion
// (macOS 26), so a timer ends it; an unstopped one blocks the next.
func inquire(_ seconds: Int) -> IOReturn {
    let delegate = Inquiry()
    let inquiry = IOBluetoothDeviceInquiry(delegate: delegate)!
    inquiry.updateNewDeviceNames = false
    let started = inquiry.start()
    if started != kIOReturnSuccess { return started }
    let end = Date(timeIntervalSinceNow: Double(seconds))
    while Date() < end {
        if !RunLoop.current.run(mode: .default, before: end) {
            usleep(100_000)
        }
    }
    inquiry.stop()
    return withExtendedLifetime(delegate) { started }
}

// Discoverable classic devices in range; Bluetooth LE ones never answer.
func scan(_ seconds: Int) {
    // The framework logs the inquiry's init and dealloc to stderr.
    let stderr = dup(2)
    dup2(open("/dev/null", O_WRONLY), 2)
    let started = inquire(seconds)
    dup2(stderr, 2)
    if started != kIOReturnSuccess { fail("could not start a scan") }
}

let args = Array(CommandLine.arguments.dropFirst())
let query = args.dropFirst().joined(separator: " ")

switch (args.first, args.count) {
case (nil, _):
    print("power", getPower() == 1 ? "on" : "off")
    paired().forEach { print(line($0)) }
case ("on", 1):
    power(true)
case ("off", 1):
    power(false)
case ("toggle", 1):
    power(getPower() != 1)
case ("connect", 2...):
    guard getPower() == 1 else { fail("bluetooth is off") }
    let d = device(query)
    if d.isConnected() { break }
    if d.openConnection() != kIOReturnSuccess
        || !wait({ d.isConnected() })
    {
        fail("could not connect \(d.name ?? query)")
    }
case ("disconnect", 2...):
    let d = device(query)
    if !d.isConnected() { break }
    d.closeConnection()
    if !wait({ !d.isConnected() }) {
        fail("could not disconnect \(d.name ?? query)")
    }
case ("scan", 1...2):
    guard let seconds = Int(args.count == 2 ? args[1] : "10"),
        (1...60).contains(seconds)
    else { fail(usage, 2) }
    guard getPower() == 1 else { fail("bluetooth is off") }
    scan(seconds)
default:
    fail(usage, 2)
}
