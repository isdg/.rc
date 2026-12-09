import Foundation
import IOBluetooth

// Private API: IOBluetooth has no public power switch. blueutil relies on
// the same pair.
@_silgen_name("IOBluetoothPreferenceGetControllerPowerState")
func getPower() -> Int32
@_silgen_name("IOBluetoothPreferenceSetControllerPowerState")
func setPower(_ state: Int32)

let usage = "usage: bt [on | off | toggle | connect <device> | "
    + "disconnect <device>]"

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
default:
    fail(usage, 2)
}
