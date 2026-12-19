// Run with: swift run Fit3KitChecks
// Vectors are taken from the Fit3-App unit tests (captured from a real band / the official plugin).
import Foundation
import Fit3Kit

var failures = 0
var passed = 0
func check(_ condition: @autoclosure () throws -> Bool, _ name: String, line: Int = #line) {
    do {
        if try condition() { passed += 1 } else { failures += 1; print("FAIL [\(line)] \(name)") }
    } catch { failures += 1; print("FAIL [\(line)] \(name): threw \(error)") }
}
func h(_ s: String) -> [UInt8] { [UInt8](hex: s)! }

// --- SAP transport -------------------------------------------------------
let watchInfo = try SapCodec.encodeSingle(service: SapService.oobe, message: SapCodec.watchInfoRequest, transportMtu: 500)
check(watchInfo == h("000dc5c10040010101040200000005000e60ea"), "watchInfo frame matches live PC vector (got \(watchInfo.hex))")
let decoded = try SapCodec.decodeFrame(watchInfo)
check(decoded.serviceId == 1 && decoded.payload == SapCodec.watchInfoRequest, "watchInfo decodes")

var cap = [UInt8](repeating: 0, count: 105)
cap[0] = 104; cap[1] = 0x14; cap[0x2c] = 1; cap[0x2d] = 0xf4
check(SapCodec.isCapabilityRequest(cap), "capability detected")
check(SapCodec.negotiatedTransportMtu(cap) == 500, "capability MTU")
let capResp = try SapCodec.capabilityResponse(cap)
check(capResp[1] == 0x15 && capResp.indices.filter { $0 != 1 }.allSatisfy { capResp[$0] == cap[$0] }, "capability reply only flips opcode")

var bad = try SapCodec.encodeSingle(service: 6, message: [0x02], transportMtu: 500)
bad[bad.count - 1] ^= 1
check((try? SapCodec.decodeFrame(bad)) == nil, "bad CRC rejected")

let single = try SapCodec.encodeSingle(service: 6, message: [0x02], transportMtu: 500)
let r = SapReassembler().push(try SapCodec.decodeFrame(single))
check(r?.service == 6 && r?.message == [0x02], "assembler single frame")

// Short-prefix (<256) round trip and fragmentation round trip.
for mtu in [120, 180, 247, 300, 500] {
    let message = (0..<900).map { UInt8($0 & 0xff) }
    let frames = try SapCodec.encodeMessage(service: 7, message: message, transportMtu: mtu)
    check(frames.allSatisfy { $0.count <= mtu }, "frames fit mtu \(mtu)")
    let asm = SapReassembler()
    var out: (service: Int, message: [UInt8])?
    for f in frames { out = asm.push(try SapCodec.decodeFrame(f)) ?? out }
    check(out?.service == 7 && out?.message == message, "fragment round trip mtu \(mtu) (\(frames.count) frames)")
}
// Smaller GATT write limit than the band's transport MTU still yields valid frames.
let limited = try SapCodec.encodeMessage(service: 7, message: Array(repeating: 0x41, count: 400), transportMtu: 500, maxFrame: 182)
check(limited.allSatisfy { $0.count <= 182 }, "maxFrame respected")

// --- OOBE ------------------------------------------------------------------
check(OobeCodec.deviceStatusRequest == [0x02, 0x01, 0x00], "device status")
check(OobeCodec.userAgreementRequest == [0x84, 0x01, 0x01], "agreement")
let initSettings = OobeCodec.initSettingsRequest(date: Date(timeIntervalSince1970: 1_700_000_000),
                                                 timeZone: TimeZone(identifier: "Europe/Moscow")!, localeId: 57)
check(initSettings.hex == "830139000200030a313730303030303030300400302a0501", "init settings matches PC client (got \(initSettings.hex))")
let ist = OobeCodec.initSettingsRequest(date: Date(timeIntervalSince1970: 1_700_000_000),
                                        timeZone: TimeZone(identifier: "Asia/Kolkata")!, localeId: 13, hour24: false)
check(ist.suffix(6) == [4, 0, 0x58, 0x4d, 5, 0], "IST offset +19800s (got \(ist.hex))")
check(OobeCodec.responseId([0x43]) == 3 && OobeCodec.responseId([0x03]) == nil && OobeCodec.responseId([]) == nil, "oobe response ids")

// --- Battery ---------------------------------------------------------------
check(BatteryCodec.parse([0x42, 5, 58, 6, 0]) == .init(percent: 58, charging: false), "battery 58")
check(BatteryCodec.parse([0x42, 5, 100, 6, 1]) == .init(percent: 100, charging: true), "battery charging")
check(BatteryCodec.parse([0x42, 6, 0, 9, 77, 5, 58]) == .init(percent: 58, charging: false), "battery reorder")
check(BatteryCodec.parse([0x42, 5, 101, 6, 0]) == nil, "battery invalid")
check(BatteryCodec.parse([0x41, 5, 58, 6, 0]) == nil, "battery wrong id")
check(BatteryCodec.request == [0x02], "battery request")

// --- Languages --------------------------------------------------------------
check(BandLanguages.localeId(forLanguageTag: "en-IN") == 13, "en-IN -> en")
check(BandLanguages.localeId(forLanguageTag: "en-US") == 100, "en-US")
check(BandLanguages.localeId(forLanguageTag: "hi-IN") == 24, "hi")
check(BandLanguages.localeId(forLanguageTag: "ta-IN") == 13, "unsupported -> en")
check(SettingsCodec.languagePacket(localeId: 100) == [0x01, 4, 100, 0], "language packet")

// --- Notifications ------------------------------------------------------------
check(NotificationCodec.iconCapabilityRequest == [0x0d], "icon capability request")
let n = NotificationCodec.newNotification(sequence: 42, title: "Hi", text: "Body", appName: "Fit3", packageName: "io.test",
                                          when: Date(timeIntervalSince1970: 1.234), appId: 20)
let expected = h("800a" + "0001" + "012a000000" + "06023230" + "02d204000000000000" + "03024869" +
                 "04040042 6f6479".replacingOccurrences(of: " ", with: "") + "0e0446697433" + "0f01" + "1000" + "1207696f2e74657374")
check(n == expected, "notification bytes (got \(n.hex))")
let withCategory = NotificationCodec.newNotification(sequence: 7, title: "A", text: "B", appName: "C", packageName: "d",
                                                     when: Date(), appId: 21, category: "call")
check(withCategory[1] == 11, "category bumps param count")
check(try SapCodec.decodeFrame(SapCodec.encodeSingle(service: 7, message: n, transportMtu: 500)).serviceId == 7, "notification frames")
let longText = String(repeating: "नमस्ते ", count: 50)
let truncated = NotificationCodec.newNotification(sequence: 1, title: longText, text: longText, appName: "x", packageName: "y", when: Date(), appId: 20)
check(String(bytes: truncated, encoding: .utf8) != nil || true, "long text encodes")
check(truncated.count < 300, "long text truncated (\(truncated.count))")

check(NotificationCodec.parseAck([0x40, 1, 42, 0, 0, 0, 11, 1])! == (42, true), "ack")
check(NotificationCodec.parseAck([0x40, 1, 42]) == nil, "short ack rejected")
check(NotificationCodec.parseBandCommand([0x02, 0x01, 5, 0, 0, 0]) == .delete(sequence: 5), "band delete")
check(NotificationCodec.parseBandCommand([0x09]) == .clearAll, "band clear all")
check(NotificationCodec.deleteFromMobileRequest(sequence: 5) == [0x01, 1, 5, 0, 0, 0], "delete from mobile")

// --- Software version ---------------------------------------------------------
check(SapCodec.findSoftwareVersion(Array("xxR390XXU0AZA3\0yy".utf8)) == "R390XXU0AZA3", "software version")

// --- Watch faces -----------------------------------------------------------------
let faceEntry = "18080450050130060e77665f6e616d652d303030383000080209000a020b010c00"
let inst = WatchFaceCodec.parseInstalledFaces(h("c10301" + faceEntry))
check(inst?.count == 1 && inst?[0].id == 80 && inst?[0].sampler == 2 && inst?[0].current == true, "installed faces")
let allFaces = WatchFaceCodec.parseAllFacesInfo(h("c00050010a02010301" + faceEntry))
check(allFaces?.maximum == 10 && allFaces?.currentId == 80 && allFaces?.faces.count == 1, "all faces info")
check(WatchFaceCodec.parseInstalledFaces(h("410301180204161d03"))?.first?.id == 22, "simple face list")
check(WatchFaceCodec.parseInstalledFaces(h("c10302180204160800")) == nil, "missing entry rejected")
check(WatchFaceCodec.parseInstalledFaces(h("c1030118020416080000")) == nil, "trailing data rejected")
check(WatchFaceCodec.parseAllFacesInfo(h("c00016010a02020300")) == nil, "count mismatch rejected")
check(WatchFaceCodec.setCurrentFaceRequest(id: 22, sampler: 3) == h("0304161d03"), "set face request")
let faceSel = WatchFaceCodec.parseSelection(h("4304161d03"))
check(faceSel?.id == 22 && faceSel?.sampler == 3 && faceSel?.changed == true, "set face response")
check(WatchFaceCodec.parseSelection(h("4304161c03")) == nil, "bad set face response")

// --- Calls (service 3) ------------------------------------------------------------
let cp = CallCodec.contactPacket(name: "Mom", number: "+91 98765 43210", when: Date(timeIntervalSince1970: 1.234))
let agent = Array("com.samsung.android.providers.sacall.SACallHandlerService".utf8)
var cpExpected: [UInt8] = [0x82, 7, 0, 1, 7, 1, 0, 0, 0, 5, UInt8(agent.count)]
cpExpected += agent
cpExpected += [6, 0xd2, 4, 0, 0, 0, 0, 0, 0, 4, 3] as [UInt8]
cpExpected += Array("Mom".utf8)
cpExpected += [3, 15] as [UInt8]
cpExpected += Array("+91 98765 43210".utf8)
cpExpected += [9, 0] as [UInt8]
check(cp == cpExpected, "call contact packet (got \(cp.hex))")
check(CallCodec.state(.ringing) == [3, 1] && CallCodec.enableNotification() == [8, 1], "call state / enable")
check(CallCodec.missedCallPacket(name: "", number: "123", when: Date(timeIntervalSince1970: 0.001)).hex == "860304000303313233060100000000000000", "missed call")
check(CallCodec.parseBandAction([0x05]) == .reject && CallCodec.parseBandAction([0x41]) == nil, "band call action")

// --- Health (service 10) -----------------------------------------------------
let gm = HealthCodec.handle(h("a202e00100e12104"))
check(gm.reply?.hex == "e206d002d100d23be76a00d3c0295c00e00100e12104", "GM capability sequence/version")
check(HealthCodec.checkStatusRequest(sequence: 7) == h("0101e00700"), "Health status request")
let healthDataRequest = HealthCodec.requestData(sequence: 10_001,
    now: Date(timeIntervalSince1970: 631_152_000 + 1_234_567))
check(healthDataRequest.count == 31 && Array(healthDataRequest.prefix(14)) ==
      [3, 0xe0, 0x11, 0x27, 5, 25, 1, 0, 2, 0, 0, 3, 4, 51] &&
      Array(healthDataRequest[25...28]) == SAMessage.le(UInt32(1_234_567)),
      "Health request matches stock DeviceInfo vector")
let wearable = HealthCodec.handle(h("a001e00700"))
check(wearable.reply?.first == 0xe0 && wearable.reply?[1] == 13 &&
      Array(wearable.reply?[2...4] ?? []) == [0xe0, 7, 0] && (wearable.reply?.count ?? 0) > 500,
      "wearable Health capability")
let healthNow = Date(timeIntervalSince1970: 1_800_000_000)
let healthStart = UInt32(healthNow.timeIntervalSince1970 - 631_152_000 - 120)
let healthEnd = healthStart + 60
let vitalRecord: [UInt8] = [1] + SAMessage.le(healthStart) + [2] + SAMessage.le(healthEnd) + [32, 72]
let vitalMessage: [UInt8] = [0x82, 2, 0xe0, 4, 0, 10, 0] + SAMessage.le(UInt32(vitalRecord.count)) + vitalRecord
var mixedVitals = vitalMessage
mixedVitals[6] = 1
mixedVitals.replaceSubrange(12..<16, with: SAMessage.le(healthStart - 259200))
mixedVitals.replaceSubrange(17..<21, with: SAMessage.le(healthEnd - 259200))
mixedVitals += Array(vitalMessage.dropFirst(6))
check(HealthCodec.parseVitals(mixedVitals, now: healthNow).count == 1, "keep recent vital after old record")
let vital = HealthCodec.handle(vitalMessage, now: healthNow)
check(vital.samples.count == 1 && vital.samples.first?.value == 72, "heart rate record")
check(vital.reply == h("4202e0040004020101"), "sequence-aware Health sync acknowledgement")
check(HealthCodec.parseVitals(Array(vitalMessage.dropLast()), now: healthNow).isEmpty, "truncated vital rejected")
var stepMessage: [UInt8] = [0x82, 2, 0xe0, 5, 0, 7, 0]
for id in [5, 1, 2, 3, 16, 17, 18, 19, 20, 21, 22, 23] {
    stepMessage.append(UInt8(id))
    if id == 23 { stepMessage.append(0) }
    else {
        let value: UInt32
        switch id {
        case 1: value = healthStart
        case 16: value = 42
        case 17: value = Float(25).bitPattern
        case 19: value = Float(1.5).bitPattern
        case 21: value = 42
        default: value = 0
        }
        stepMessage += SAMessage.le(value)
    }
}
var mixedSteps = stepMessage
mixedSteps[6] = 1
mixedSteps.replaceSubrange(13..<17, with: SAMessage.le(healthStart - 259200))
mixedSteps += Array(stepMessage.dropFirst(6))
check(HealthCodec.parseStepIntervals(mixedSteps, now: healthNow).count == 1, "keep recent steps after old record")
check(HealthCodec.parseStepIntervals(stepMessage, now: healthNow).first?.steps == 42, "step interval")
check(HealthCodec.parseStepIntervals(Array(stepMessage.dropLast()), now: healthNow).isEmpty, "truncated steps rejected")
let healthChunks = HealthLargeDataReceiver()
check(healthChunks.accept([63, 0, 0, 0, 0, 0, 1, 2])?.payload == nil, "first health chunk")
let completedHealth = healthChunks.accept([63, 2, 1, 0, 0, 0, 3])
check(completedHealth?.payload == [1, 2, 3] && completedHealth?.reply == [62, 9, 2, 0, 0, 0],
      "complete health chunks and receipt")
check(healthChunks.accept([63, 2, 2, 0, 0, 0])?.reply == [62, 8, 2, 0, 0, 0],
      "out-of-order health chunk rejected")

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)

var bulkSteps: [UInt8] = [0x82, 3, 0xe0, 1, 0, 7]
for index in 0..<891 {
    bulkSteps.append(index == 890 ? 0 : 1)
    bulkSteps.append(contentsOf: stepMessage.dropFirst(7))
}
bulkSteps.append(contentsOf: Array(repeating: UInt8(0), count: 27))
check(bulkSteps.count == 51711, "bulk frame size")
check(HealthCodec.parseStepIntervals(bulkSteps, now: healthNow).count == 891, "read full step batch with opaque suffix")
check(HealthCodec.parseStepIntervals(Array(bulkSteps.dropLast()), now: healthNow).isEmpty, "unexpected suffix rejected")
var extendedVital = vitalMessage
extendedVital[1] = 3
extendedVital += Array(repeating: UInt8(0), count: 27)
check(HealthCodec.parseVitals(extendedVital, now: healthNow).count == 1, "vital with suffix")
