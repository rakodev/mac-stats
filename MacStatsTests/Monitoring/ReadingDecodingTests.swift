import XCTest
@testable import MacStats

final class ReadingDecodingTests: XCTestCase {

    func testMemoryPressureFromKernelLevel() {
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 1), .normal)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 2), .warning)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 4), .critical)
    }

    func testUnexpectedKernelLevelsMapToTheNearestLevel() {
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 0), .normal)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: -1), .normal)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 3), .warning)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 8), .critical)
    }

    func testBatteryStateDescription() {
        func battery(charging: Bool, charged: Bool, pluggedIn: Bool) -> BatteryStatus {
            BatteryStatus(percentage: 80, isCharging: charging, isCharged: charged, isPluggedIn: pluggedIn)
        }

        XCTAssertEqual(battery(charging: true, charged: true, pluggedIn: true).stateDescription, "Charged")
        XCTAssertEqual(battery(charging: true, charged: false, pluggedIn: true).stateDescription, "Charging")
        XCTAssertEqual(battery(charging: false, charged: false, pluggedIn: true).stateDescription, "Plugged In")
        XCTAssertEqual(battery(charging: false, charged: false, pluggedIn: false).stateDescription, "On Battery")
    }

    func testSMCSignedFixedPoint() {
        XCTAssertEqual(SMCTemperatureReader.decodeTemperature(dataType: "sp78", bytes: [0x1B, 0x80]), 27.5)
        XCTAssertEqual(SMCTemperatureReader.decodeTemperature(dataType: "sp78", bytes: [0xFF, 0x00]), -1)
        XCTAssertNil(SMCTemperatureReader.decodeTemperature(dataType: "sp78", bytes: [0x1B]))
    }

    /// Byte orders as an M-series SMC returns them for a battery sensor reading 27.6 °C.
    func testSMCFloatIsLittleEndian() throws {
        let celsius = try XCTUnwrap(SMCTemperatureReader.decodeTemperature(dataType: "flt ", bytes: [200, 204, 220, 65]))
        XCTAssertEqual(celsius, 27.6, accuracy: 0.001)
        XCTAssertEqual(SMCTemperatureReader.decodeTemperature(dataType: "flt ", bytes: [0, 0, 166, 65]), 20.75)
        XCTAssertNil(SMCTemperatureReader.decodeTemperature(dataType: "flt ", bytes: [0, 0, 166]))
    }

    func testSMCUnknownTypeIsNil() {
        XCTAssertNil(SMCTemperatureReader.decodeTemperature(dataType: "ui16", bytes: [0, 27]))
    }
}
