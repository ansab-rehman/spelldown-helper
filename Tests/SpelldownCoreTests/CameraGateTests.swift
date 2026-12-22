import SpelldownCore
import Testing

@Suite struct CameraGateTests {
    @Test func startsOn() throws {
        let gate = CameraGate()
        #expect(gate.isOn)
        #expect(gate.isCurrent(try #require(gate.ticket())))
    }

    @Test func stoppingVoidsFramesAlreadyInFlight() throws {
        let gate = CameraGate()
        let ticket = try #require(gate.ticket())
        gate.stop()
        #expect(!gate.isOn)
        #expect(!gate.isCurrent(ticket))
        #expect(gate.ticket() == nil)
    }

    @Test func oldFramesStayVoidAfterRestart() throws {
        let gate = CameraGate()
        let old = try #require(gate.ticket())
        gate.stop()
        gate.start()
        #expect(!gate.isCurrent(old))
        #expect(gate.isCurrent(try #require(gate.ticket())))
    }

    @Test func repeatedClicksEndInTheLastState() {
        let gate = CameraGate()
        for _ in 0..<5 {
            gate.stop()
            gate.stop()
            gate.start()
            gate.start()
        }
        #expect(gate.isOn)
        gate.stop()
        #expect(!gate.isOn)
    }
}
