import XCTest
import UniformTypeIdentifiers
@testable import HermesMobile

@MainActor final class BotArtifactTests: XCTestCase {
    private let address = URL(string: "https://bot.example")!
    private func context(connectionID: UUID = UUID()) -> BotArtifactContext {
        BotArtifactContext(connectionID: connectionID, profile: "inbox-triage", sessionID: "compression-tip", generation: 1)
    }

    func testCardImageRoutesPublicURLsAndHostPathsSeparately() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let remote = TranscriptMediaReference(rawReference: "https://bot.example/photo?id=7")
        let host = TranscriptMediaReference(rawReference: "/workspace/avatar.png")
        let context = NativeCardImageContext(namespace: "server-a/session-1") { reference in
            XCTAssertEqual(reference, host)
            return png
        }
        let configuration = APIClient.sharedPublicMediaSession.configuration
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCredentialStorage)
        configuration.protocolClasses = [BotArtifactHTTPFixture.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel(); BotArtifactHTTPFixture.handler = nil }
        BotArtifactHTTPFixture.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, remote.rawReference)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "image/*")
            for name in ["Authorization", "Cookie", "CF-Access-Client-Secret", "X-Hermes-Session-Token"] {
                XCTAssertNil(request.value(forHTTPHeaderField: name))
            }
            return (200, [:], png)
        }
        let fromPublic = await context.data(for: remote, publicSession: session)
        let fromHost = await context.data(for: host, publicSession: session)
        XCTAssertEqual(fromPublic, png)
        XCTAssertEqual(fromHost, png)
        XCTAssertNotEqual(context.cacheKey(for: remote), TranscriptMediaImageCacheKey(namespace: context.namespace, reference: remote).cacheKey)
        let other = NativeCardImageContext(namespace: "server-a/session-2")
        XCTAssertNotEqual(context.cacheKey(for: host), other.cacheKey(for: host))
        let beforeReconnect = NativeCardImageContext(namespace: context.namespace, loadKey: 1)
        let afterReconnect = NativeCardImageContext(namespace: context.namespace, loadKey: 2)
        XCTAssertNotEqual(beforeReconnect.cacheKey(for: host), afterReconnect.cacheKey(for: host))
        XCTAssertEqual(beforeReconnect.cacheKey(for: remote), afterReconnect.cacheKey(for: remote))
        let withoutHost = await other.data(for: host, publicSession: session)
        XCTAssertNil(withoutHost)
        BotArtifactHTTPFixture.handler = { _ in (404, [:], Data()) }
        let missing = await context.data(for: remote, publicSession: session)
        XCTAssertNil(missing)
        for raw in ["file:///tmp/a.png", "http://example.com/a.png", "https://me:pw@example.com/a.png"] {
            XCTAssertNil(PublicCardImageRequest.make(try XCTUnwrap(URL(string: raw))))
        }
    }

    func testRoomCardImagesOnlyReadFromTheMatchingLocalMemberProfile() throws {
        let room = try XCTUnwrap(BotGroupRoom(.object(["room_id": .string("test-room"), "members": .array([
            .object(["member_id": .string("m1"), "profile": .string("writer")])
        ])])))
        func event(profile: String, connection: BotJSON = .null, kind: String = "message.member") throws -> BotRoomEvent {
            try XCTUnwrap(BotRoomEvent(.object(["seq": .number(1), "kind": .string(kind),
                "actor": .object(["kind": .string("member"), "id": .string("m1"),
                                  "profile": .string(profile), "connection_id": connection])])))
        }
        XCTAssertEqual(try event(profile: "writer").localImageProfile(in: room), "writer")
        XCTAssertNil(try event(profile: "writer", connection: .string("peer")).localImageProfile(in: room))
        XCTAssertNil(try event(profile: "another").localImageProfile(in: room))
        XCTAssertNil(try event(profile: "writer", kind: "message.user").localImageProfile(in: room))
        let request = try HermesREST.downloadArtifact(path: "/workspace/a.png", profile: "writer", sessionID: nil).request(base: address)
        let parts = try XCTUnwrap(URLComponents(url: XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.queryItems, [.init(name: "path", value: "/workspace/a.png"), .init(name: "profile", value: "writer")])
    }

    func testDownloadURLBindsProfileAndDurableSessionAndDoesNotResolveOnPhone() throws {
        let scope = context()
        let url = try XCTUnwrap(HermesREST.downloadArtifact(path: "../files/a & b.pdf", profile: scope.profile,
                                                            sessionID: scope.sessionID).request(base: address).url)
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(url.host, address.host)
        XCTAssertEqual(url.path, "/api/fs/download")
        let query = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(query, ["path": "../files/a & b.pdf", "profile": scope.profile, "session_id": "compression-tip"])
        XCTAssertEqual(try BotArtifactReference.path("file:///server/a%20b.pdf", address: address), "/server/a b.pdf")
        XCTAssertEqual(try BotArtifactReference.path("~/result.pdf", address: address), "~/result.pdf")
    }

    func testReferencesCannotSelectAnotherHostOrOverrideSession() throws {
        for path in ["https://other.example/a.pdf", "//other.example/a.pdf", "data:text/plain;base64,YQ==", "file://other/server/a.pdf", ""] {
            XCTAssertThrowsError(try BotArtifactReference.path(path, address: address))
        }
        let url = try XCTUnwrap(HermesREST.downloadArtifact(
            path: "https://bot.example/api/fs/download?path=a.pdf&profile=other&session_id=other&token=secret",
            profile: "inbox-triage", sessionID: "compression-tip").request(base: address).url)
        XCTAssertFalse(url.absoluteString.contains("secret"))
        XCTAssertFalse(url.absoluteString.contains("other"))
    }

    func testHTTPDownloadPreservesRawPDFAndRejectsErrorsAndOversize() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BotArtifactHTTPFixture.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel(); BotArtifactHTTPFixture.handler = nil }
        let request = try HermesREST.downloadArtifact(path: "report.pdf", profile: "inbox-triage", sessionID: "compression-tip")
            .request(base: address)
        let url = request.url
        let pdf = Data("%PDF-fixture".utf8)
        BotArtifactHTTPFixture.handler = { request in
            XCTAssertEqual(request.url, url)
            return (200, ["Content-Type": "application/pdf"], pdf)
        }
        let bytes = try await BotArtifactDownload.data(session: session, request: request)
        XCTAssertEqual(bytes, pdf)
        for status in [401, 403, 404, 302] {
            BotArtifactHTTPFixture.handler = { _ in (status, [:], Data()) }
            do { _ = try await BotArtifactDownload.data(session: session, request: request); XCTFail("Expected rejection") }
            catch { XCTAssertFalse(error is CancellationError) }
        }
        BotArtifactHTTPFixture.handler = { _ in (200, ["Content-Length": "\(BotArtifactBuffer.maximumBytes + 1)"], Data()) }
        do { _ = try await BotArtifactDownload.data(session: session, request: request); XCTFail("Expected size rejection") }
        catch { XCTAssertTrue(error is BotArtifactFailure) }
    }

    func testCancellingDownloadStopsItsHTTPTask() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BotArtifactHTTPFixture.self]
        let session = URLSession(configuration: configuration)
        let started = expectation(description: "HTTP request started")
        let stopped = expectation(description: "HTTP request cancelled")
        BotArtifactHTTPFixture.startHook = { fixture in
            let response = HTTPURLResponse(url: fixture.request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
            fixture.client?.urlProtocol(fixture, didReceive: response, cacheStoragePolicy: .notAllowed)
            started.fulfill()
        }
        BotArtifactHTTPFixture.stopHook = { stopped.fulfill() }
        defer {
            session.invalidateAndCancel()
            BotArtifactHTTPFixture.startHook = nil
            BotArtifactHTTPFixture.stopHook = nil
        }
        let request = URLRequest(url: address.appendingPathComponent("api/fs/download"))
        let task = Task { try await BotArtifactDownload.data(session: session, request: request) }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled download returned bytes") }
        catch {  }
        await fulfillment(of: [stopped], timeout: 2)
    }

    func testPreviewExportReusesTheOneDownloadUnderItsSanitizedFilename() async throws {
        let model = BotArtifactPreviewModel()
        let pdf = Data("%PDF-fixture".utf8)
        var downloads = 0
        await model.load(name: "Quarter One.pdf") { downloads += 1; return pdf }
        let export = try XCTUnwrap(model.export)
        XCTAssertEqual(downloads, 1)
        XCTAssertEqual(export.data, pdf)
        XCTAssertEqual(export.filename, "Quarter One.pdf")
        XCTAssertEqual(export.contentType, .pdf)
        XCTAssertEqual(model.fileURL?.lastPathComponent, "Quarter One.pdf")

        await model.load(name: "README") { Data("notes".utf8) }
        XCTAssertEqual(model.export?.filename, "README")
        XCTAssertEqual(model.export?.contentType, .data)
        await model.load(name: "..") { Data("dots".utf8) }
        XCTAssertEqual(model.export?.filename, "File")
        XCTAssertEqual(model.export?.contentType, .data)
    }

    func testPreviewHasNothingToExportAfterAFailedOrOversizedDownload() async throws {
        let model = BotArtifactPreviewModel()
        await model.load(name: "report.pdf") { Data("%PDF-fixture".utf8) }
        XCTAssertEqual(model.export?.filename, "report.pdf")
        await model.load(name: "report.pdf") { throw BotArtifactFailure.tooLarge }
        XCTAssertNil(model.export)
        XCTAssertNil(model.fileURL)
        XCTAssertEqual(model.errorMessage, BotArtifactFailure.tooLarge.localizedDescription)
        await model.load(name: "report.pdf") { throw URLError(.notConnectedToInternet) }
        XCTAssertNil(model.export)
        XCTAssertEqual(model.errorMessage, URLError(.notConnectedToInternet).localizedDescription)
    }

    func testPreviewCleanupAndLateDownloadCannotRecreateDismissedPreview() async throws {
        let model = BotArtifactPreviewModel()
        await model.load(name: "report.pdf") { Data("%PDF-fixture".utf8) }
        let url = try XCTUnwrap(model.fileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(model.export?.filename, "report.pdf")
        model.cleanup()
        XCTAssertNil(model.export)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
        let started = expectation(description: "download started")
        var finish: CheckedContinuation<Data, Never>?
        let pending = Task {
            await model.load(name: "late.pdf") {
                await withCheckedContinuation { continuation in finish = continuation; started.fulfill() }
            }
        }
        await fulfillment(of: [started], timeout: 2)
        model.cleanup()
        finish?.resume(returning: Data("late".utf8))
        await pending.value
        XCTAssertNil(model.fileURL)
        XCTAssertNil(model.export)
        XCTAssertNil(model.errorMessage)
    }

}

final class BotArtifactHTTPFixture: URLProtocol {
    static var startHook: ((BotArtifactHTTPFixture) -> Void)?
    static var stopHook: (() -> Void)?
    static var handler: ((URLRequest) -> (Int, [String: String], Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if let hook = Self.startHook { hook(self); return }
        guard let handler = Self.handler else { return }
        let (status, headers, data) = handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { Self.stopHook?() }
}
