import Foundation
import Testing
@testable import Inkdeck

@Suite struct BoundedCommandTests {
    @Test func returnsOutputAndStatus() throws {
        let result = try BoundedCommand.run(
            URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "printf hello"],
            timeout: 5,
            maximumOutput: 100
        )
        #expect(String(decoding: result.data, as: UTF8.self) == "hello")
        #expect(result.status == 0)

        let failed = try BoundedCommand.run(
            URL(fileURLWithPath: "/usr/bin/false"),
            arguments: [],
            timeout: 5,
            maximumOutput: 100
        )
        #expect(failed.status == 1)
        #expect(failed.data.isEmpty)
    }

    @Test func rejectsOutputOverLimit() throws {
        #expect(throws: BoundedCommand.Failure.outputTooLarge) {
            try BoundedCommand.run(
                URL(fileURLWithPath: "/usr/bin/head"),
                arguments: ["-c", "100000", "/dev/zero"],
                timeout: 5,
                maximumOutput: 100
            )
        }
    }

    @Test func killsCommandAtDeadline() throws {
        let start = Date()
        #expect(throws: BoundedCommand.Failure.timedOut) {
            try BoundedCommand.run(
                URL(fileURLWithPath: "/bin/sleep"),
                arguments: ["5"],
                timeout: 0.4,
                maximumOutput: 100
            )
        }
        #expect(Date().timeIntervalSince(start) < 3)
    }
}
