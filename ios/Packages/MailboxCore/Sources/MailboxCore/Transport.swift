import Foundation

public enum MailError: Error, LocalizedError, Equatable, Sendable {
    case connectionFailed(String)
    case connectionClosed
    case timeout
    case authenticationFailed(String)
    case commandFailed(String)
    case protocolError(String)
    case tlsUnavailable
    /// The connection dropped after the whole email was handed over: it may have gone out.
    case maybeSent

    /// The mail server refused the email for good (a 5xx reply, e.g. an address that doesn't exist).
    /// Nothing was sent, and trying again unchanged will be refused the same way.
    public var isPermanentRejection: Bool {
        guard case .commandFailed(let why) = self else { return false }
        return why.trimmingCharacters(in: .whitespaces).first == "5"
    }

    public var errorDescription: String? {
        switch self {
        case .connectionFailed: return "Couldn’t reach the mail server. Check your connection and try again."
        case .connectionClosed: return "The mail server closed the connection."
        case .timeout: return "The mail server took too long to answer."
        case .maybeSent: return "Your connection dropped just as the email was handed over, so it may have been sent. Check Sent before sending it again."
        case .authenticationFailed:
            return "That app password wasn’t accepted. Codes are easy to mistype (l and i look alike) — copy it on the provider’s page and paste it here, or make a new one."
        case .commandFailed(let why): return "The mail server said no: \(why)"
        case .protocolError(let why): return "Unexpected reply from the mail server. \(why)"
        case .tlsUnavailable: return "A secure connection couldn’t be set up."
        }
    }
}

/// A byte pipe to a mail server. Implemented with URLSessionStreamTask on Apple
/// platforms and by a scripted fake in tests.
public protocol MailTransport: AnyObject, Sendable {
    func open() async throws
    func startTLS() async throws
    func send(_ data: Data) async throws
    /// Returns some bytes; empty data means the connection ended.
    func receive() async throws -> Data
    func close()
}

/// Buffers a transport into lines and exact-length reads.
public final class LineReader: @unchecked Sendable {
    private let transport: MailTransport
    private var buffer = Data()

    public init(transport: MailTransport) {
        self.transport = transport
    }

    private func fill() async throws {
        let chunk = try await transport.receive()
        if chunk.isEmpty { throw MailError.connectionClosed }
        buffer.append(chunk)
    }

    /// Reads one line including the trailing CRLF (or LF).
    public func readLine() async throws -> Data {
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex...nl]
                buffer = Data(buffer[buffer.index(after: nl)...])
                return Data(line)
            }
            try await fill()
        }
    }

    public func readExactly(_ count: Int) async throws -> Data {
        while buffer.count < count { try await fill() }
        let out = buffer.prefix(count)
        buffer = Data(buffer.dropFirst(count))
        return Data(out)
    }

    /// Drops anything buffered (used right after STARTTLS).
    public func reset() { buffer.removeAll() }
}

#if canImport(Darwin)
/// Real network connection using URLSessionStreamTask, which supports TLS from the
/// start and upgrading a plain connection with STARTTLS.
public final class StreamTaskTransport: NSObject, MailTransport, @unchecked Sendable {
    private let host: String
    private let port: Int
    private let useTLS: Bool
    private let timeout: TimeInterval
    private let lock = NSLock()
    private var _task: URLSessionStreamTask?
    /// Closed for good: a cancelled wait may close the connection from another thread, even before it opens.
    private var closed = false
    private var task: URLSessionStreamTask? {
        lock.lock(); defer { lock.unlock() }
        return _task
    }
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    public init(host: String, port: Int, useTLS: Bool, timeout: TimeInterval = 30) {
        self.host = host
        self.port = port
        self.useTLS = useTLS
        self.timeout = timeout
    }

    public func open() async throws {
        lock.lock()
        guard !closed else { lock.unlock(); throw MailError.connectionClosed }
        let task = session.streamTask(withHostName: host, port: port)
        _task = task
        lock.unlock()
        if useTLS { task.startSecureConnection() }
        task.resume()
    }

    public func startTLS() async throws {
        guard let task else { throw MailError.connectionClosed }
        task.startSecureConnection()
    }

    public func send(_ data: Data) async throws {
        guard let task else { throw MailError.connectionClosed }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            task.write(data, timeout: timeout) { error in
                if let error {
                    let ns = error as NSError
                    if ns.code == NSURLErrorTimedOut || (ns.domain == NSPOSIXErrorDomain && ns.code == Int(ETIMEDOUT)) {
                        cont.resume(throwing: MailError.timeout)
                    } else { cont.resume(throwing: MailError.connectionFailed(error.localizedDescription)) }
                } else { cont.resume() }
            }
        }
    }

    public func receive() async throws -> Data {
        guard let task else { throw MailError.connectionClosed }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            task.readData(ofMinLength: 1, maxLength: 256 * 1024, timeout: timeout) { data, atEOF, error in
                if let error {
                    let ns = error as NSError
                    if ns.code == NSURLErrorTimedOut || (ns.domain == NSPOSIXErrorDomain && ns.code == Int(ETIMEDOUT)) {
                        cont.resume(throwing: MailError.timeout)
                    }
                    else { cont.resume(throwing: MailError.connectionFailed(error.localizedDescription)) }
                } else if let data, !data.isEmpty {
                    cont.resume(returning: data)
                } else if atEOF {
                    cont.resume(returning: Data())
                } else {
                    cont.resume(returning: Data())
                }
            }
        }
    }

    public func close() {
        lock.lock()
        let wasClosed = closed
        closed = true
        let current = _task
        _task = nil
        lock.unlock()
        // Never opened: there is no connection (and no session) to end.
        guard !wasClosed, let current else { return }
        current.closeWrite()
        current.cancel()
        session.invalidateAndCancel()
    }
}
#endif
