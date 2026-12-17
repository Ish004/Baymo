import Foundation
import Testing
@testable import ECG

struct ECGCSVParserTests {
    private func parse(_ text: String) throws -> ECGRecording {
        try ECGCSVParser.parse(text, name: "test.csv", device: .vest, startDate: Date(timeIntervalSince1970: 0))
    }

    @Test func readsLeadColumnsAndSettings() throws {
        let r = try parse("# sampleRate=500\n# device=RCBE vest v1\nI,II,V1\n0.1,0.2,0.3\n0.4,0.5,0.6\n")
        #expect(r.storedLeads == [.i, .ii, .v1])
        #expect(r.channel(.ii)?.waveform.samples == [0.2, 0.5])
        #expect(r.channel(.i)?.waveform.sampleRate == 500)
        #expect(r.deviceModel == "RCBE vest v1")
        #expect(r.device == .vest)
    }

    @Test func usesTheFileNameWhenNoDeviceIsGiven() throws {
        #expect(try parse("# sampleRate=500\nI\n0.1\n").deviceModel == "test.csv")
    }

    @Test func convertsMicrovolts() throws {
        let r = try parse("# sampleRate=500\n# units=uV\nII\n1000\n-500\n")
        #expect(r.channel(.ii)?.waveform.samples == [1, -0.5])
    }

    @Test func derivesTheSampleRateFromATimeColumn() throws {
        let r = try parse("time,II\n0,0.1\n0.004,0.2\n0.008,0.3\n")
        #expect(abs((r.channel(.ii)?.waveform.sampleRate ?? 0) - 250) < 0.001)
        #expect(r.storedLeads == [.ii])
    }

    @Test func turnsElectrodeColumnsIntoLeads() throws {
        let r = try parse("# sampleRate=500\nRA,LA,LL,V1,RL\n0,1,2,3,9\n")
        #expect(r.channel(.i)?.waveform.samples == [1])
        #expect(r.channel(.ii)?.waveform.samples == [2])
        #expect(r.channel(.v1)?.waveform.samples == [2])
        #expect(r.storedLeads == [.i, .ii, .v1])
    }

    @Test func readsPhysioNetExports() throws {
        var lines = ["'Elapsed time','MLII','V5'", "'hh:mm:ss.mmm','mV','uV'"]
        for index in 0...360 {
            lines.append(String(format: "'0:%06.3f',%.3f,%.1f", Double(index) / 360, 0.5, 250.0))
        }
        let r = try parse(lines.joined(separator: "\n"))
        #expect(r.storedLeads == [.ii, .v5])
        #expect(abs((r.channel(.ii)?.waveform.sampleRate ?? 0) - 360) < 0.01)
        #expect(r.channel(.v5)?.waveform.samples.first == 0.25)
    }

    @Test func acceptsLeadNameVariants() throws {
        let r = try parse("# sampleRate=500\nLead I,aVF,v2\n1,2,3\n")
        #expect(r.storedLeads == [.i, .aVF, .v2])
    }

    @Test func toleratesExcelAndWindowsFiles() throws {
        let r = try parse("\u{FEFF}# sampleRate=500\r\nI;II;\r\n0,1;0,2;\r\n")
        #expect(r.storedLeads == [.i, .ii])
        #expect(r.channel(.ii)?.waveform.samples == [0.2])
    }

    @Test func rejectsFilesItCannotRead() {
        #expect(throws: ECGFileError.empty) { try parse("") }
        #expect(throws: ECGFileError.empty) { try parse("# sampleRate=500\nI,II\n") }
        #expect(throws: ECGFileError.noKnownColumns) { try parse("# sampleRate=500\nfoo,bar\n1,2\n") }
        #expect(throws: ECGFileError.noSampleRate) { try parse("I,II\n1,2\n") }
        #expect(throws: ECGFileError.unevenRow(line: 4)) { try parse("# sampleRate=500\nI,II\n1,2\n3\n") }
        #expect(throws: ECGFileError.notANumber(line: 3)) { try parse("# sampleRate=500\nI\nabc\n") }
        #expect(throws: ECGFileError.notANumber(line: 3)) { try parse("# sampleRate=500\nI\nnan\n") }
        #expect(throws: ECGFileError.notANumber(line: 3)) { try parse("# sampleRate=500\nI\ninf\n") }
        #expect(throws: ECGFileError.noSampleRate) { try parse("# sampleRate=inf\nI\n0.1\n") }
    }
}
