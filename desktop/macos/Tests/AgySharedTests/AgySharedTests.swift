import Foundation
import XCTest
@testable import AgyShared

final class AgySharedTests: XCTestCase {
    private let testSecret = Data("agypager-phase1-shared-secret-key".utf8)

    func testPromptSigningAndVerification() throws {
        let now = Date(timeIntervalSince1970: 1_785_067_200)
        var envelope = SignedControlEnvelope(
            messageId: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            sentAt: Int64(now.timeIntervalSince1970 * 1_000),
            deviceId: "phone-fixture-01",
            sequence: 1,
            nonce: "nonce-fixture-001",
            payload: ControlPayload(
                taskID: "new",
                action: .prompt,
                value: "Run all unit tests and summarize failures",
                cwd: "/Users/dev/Projects/AgyPager",
                model: "flash"
            )
        )
        envelope.signature = try ControlSigner.sign(envelope, secret: testSecret)

        XCTAssertTrue(try ControlSigner.verify(envelope, secret: testSecret))

        var guardState = ReplayGuard()
        try guardState.validate(envelope, secret: testSecret, now: now)
    }

    func testReplayGuardRejectsReplayedSequenceAndNonce() throws {
        let now = Date(timeIntervalSince1970: 1_785_067_200)
        var envelope = SignedControlEnvelope(
            sentAt: Int64(now.timeIntervalSince1970 * 1_000),
            deviceId: "phone-1",
            sequence: 5,
            nonce: "unique-nonce-1",
            payload: ControlPayload(taskID: "conv-1", action: .approve)
        )
        envelope.signature = try ControlSigner.sign(envelope, secret: testSecret)

        var guardState = ReplayGuard()
        try guardState.validate(envelope, secret: testSecret, now: now)

        XCTAssertThrowsError(try guardState.validate(envelope, secret: testSecret, now: now)) { error in
            XCTAssertEqual(error as? ProtocolError, .replayed)
        }
    }

    func testReplayGuardRejectsExpiredAndBadSignature() throws {
        let now = Date(timeIntervalSince1970: 1_785_067_200)
        var expired = SignedControlEnvelope(
            sentAt: Int64((now.timeIntervalSince1970 - 120) * 1_000),
            deviceId: "phone-1",
            sequence: 1,
            nonce: "nonce-expired",
            payload: ControlPayload(taskID: "conv-1", action: .deny)
        )
        expired.signature = try ControlSigner.sign(expired, secret: testSecret)

        var guardState = ReplayGuard()
        XCTAssertThrowsError(try guardState.validate(expired, secret: testSecret, now: now)) { error in
            XCTAssertEqual(error as? ProtocolError, .expired)
        }

        var tampered = SignedControlEnvelope(
            sentAt: Int64(now.timeIntervalSince1970 * 1_000),
            deviceId: "phone-1",
            sequence: 2,
            nonce: "nonce-tampered",
            payload: ControlPayload(taskID: "conv-1", action: .approve),
            signature: "invalid"
        )
        XCTAssertThrowsError(try guardState.validate(tampered, secret: testSecret, now: now)) { error in
            XCTAssertEqual(error as? ProtocolError, .invalidSignature)
        }
        tampered.signature = ""
        XCTAssertFalse(try ControlSigner.verify(tampered, secret: testSecret))
    }

    func testStateSnapshotSanitizesStepsAndRoundTripsFixture() throws {
        let snapshot = StateSnapshotPayload(
            tasks: [
                TaskSnapshot(
                    id: "conv-fixture-01",
                    source: .antigravityCLI,
                    projectName: "AgyPager",
                    title: "Implement Phase 1 protocol",
                    userPrompt: "Create the shared protocol fixtures",
                    latestStep: "  line1\nline2  ",
                    lastAssistantMessage: "Creating canonical JSON fixtures for Phase 1.",
                    lifecycle: .running,
                    activity: .editing,
                    startedAt: Date(timeIntervalSince1970: 1_785_067.140),
                    updatedAt: Date(timeIntervalSince1970: 1_785_067.200),
                    capabilities: [.prompt, .interrupt]
                )
            ]
        )
        XCTAssertEqual(snapshot.tasks.first?.latestStep, "line1 line2")

        let data = try ProtocolCodec.encode(
            MessageEnvelope(
                messageId: UUID(uuidString: "5de0ee90-56c1-4383-81a6-ef0f741932a0")!,
                type: "state.snapshot",
                sentAt: 1_785_067_200_000,
                payload: snapshot
            )
        )
        let decoded = try ProtocolCodec.decode(MessageEnvelope<StateSnapshotPayload>.self, from: data)
        XCTAssertEqual(decoded.payload.tasks.first?.id, "conv-fixture-01")
        XCTAssertEqual(decoded.payload.tasks.first?.source, .antigravityCLI)
    }

    func testCrossPlatformCanonicalSigningVector() throws {
        // Known vector shared with .NET and TypeScript tests:
        // secret = "agypager-phase1-shared-secret-key"
        let envelope = SignedControlEnvelope(
            messageId: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            sentAt: 1_785_067_200_000,
            deviceId: "phone-fixture-01",
            sequence: 1,
            nonce: "nonce-fixture-001",
            payload: ControlPayload(
                taskID: "new",
                action: .prompt,
                value: "Run tests",
                cwd: "/Users/dev/Projects/AgyPager",
                model: "flash"
            )
        )
        let signingString = String(data: try ControlSigner.signingData(for: envelope), encoding: .utf8)
        XCTAssertEqual(
            signingString,
            "1\n11111111-2222-3333-4444-555555555555\n1785067200000\nphone-fixture-01\n1\nnonce-fixture-001\ncontrol.request\n{\"action\":\"prompt\",\"cwd\":\"/Users/dev/Projects/AgyPager\",\"model\":\"flash\",\"taskID\":\"new\",\"value\":\"Run tests\"}"
        )
    }
}
