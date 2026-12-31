import ESCL
import Foundation
import Testing

@testable import ds720d_agent

@Test func entryDescribesAScannerOnlyDevice() {
    let id = UUID()
    let entry = SettingsEntry(
        scanner: ScannerDescription(
            name: "Test DS-1", serialNumber: "1", maxArea: ScanArea(x: 0, y: 0, width: 1, height: 1),
            maxDuplexHeight: 1, resolutions: [300], id: id))
    #expect(entry.queueName == "Test_DS_1")
    #expect(entry.definition.contains("*APScannerOnly: True\n*APScannerUUID: \"\(id.uuidString)\"\n"))
}
