import XCTest
@testable import qBitManager

final class SearchClientTests: XCTestCase {
    private class MockURLProtocol: URLProtocol {
        static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data?))?

        override class func canInit(with request: URLRequest) -> Bool {
            true
        }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest {
            request
        }

        override func startLoading() {
            guard let handler = MockURLProtocol.requestHandler else {
                XCTFail("Mock request handler not configured.")
                return
            }

            do {
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if let data = data {
                    client?.urlProtocol(self, didLoad: data)
                }
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private var mockSession: URLSession!
    private let baseURL = "http://localhost:8080"

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        mockSession = URLSession(configuration: configuration)
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        mockSession = nil
        super.tearDown()
    }

    private func bodyString(from request: URLRequest) -> String? {
        if let body = request.httpBody {
            return String(data: body, encoding: .utf8)
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }

        var data = Data()
        let bufferSize = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return String(data: data, encoding: .utf8)
    }

    func testGetSearchStart_WithPluginsTrue_SendsEnabledParam() async throws {
        var capturedRequest: URLRequest?
        let responseData = #"{"id":42}"#.data(using: .utf8)!

        MockURLProtocol.requestHandler = { request in
            capturedRequest = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, responseData)
        }

        let networkClient = NetworkClient(baseURL: baseURL, basicAuth: nil, session: mockSession)
        let client = qBittorrentClient(networkClient: networkClient)

        let result = try await client.getSearchStart(pattern: "ubuntu", category: "all", plugins: true)

        XCTAssertEqual(result.id, 42)
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/api/v2/search/start")
        let body = try XCTUnwrap(bodyString(from: request))
        let components = Set(body.split(separator: "&").map(String.init))
        XCTAssertTrue(components.contains("pattern=ubuntu"))
        XCTAssertTrue(components.contains("category=all"))
        XCTAssertTrue(components.contains("plugins=enabled"))
    }

    func testGetSearchStart_WithPluginsFalse_SendsAllParam() async throws {
        var capturedRequest: URLRequest?
        let responseData = #"{"id":99}"#.data(using: .utf8)!

        MockURLProtocol.requestHandler = { request in
            capturedRequest = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, responseData)
        }

        let networkClient = NetworkClient(baseURL: baseURL, basicAuth: nil, session: mockSession)
        let client = qBittorrentClient(networkClient: networkClient)

        let result = try await client.getSearchStart(pattern: "debian", category: "movies", plugins: false)

        XCTAssertEqual(result.id, 99)
        let request = try XCTUnwrap(capturedRequest)
        let body = try XCTUnwrap(bodyString(from: request))
        let components = Set(body.split(separator: "&").map(String.init))
        XCTAssertTrue(components.contains("pattern=debian"))
        XCTAssertTrue(components.contains("category=movies"))
        XCTAssertTrue(components.contains("plugins=all"))
    }
}
