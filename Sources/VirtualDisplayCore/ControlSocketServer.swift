import Foundation
import Darwin

/// Lightweight Unix Domain Socket JSON-RPC server for `vdctl` CLI automation.
public final class ControlSocketServer: @unchecked Sendable {
    public typealias Handler = @Sendable (ControlRequest) async -> ControlResponse

    private let socketPath: String
    private let handler: Handler
    private var serverFD: Int32 = -1
    private var running = false
    private let acceptQueue = DispatchQueue(label: "com.local.virtualdisplaystudio.ipc", qos: .utility)

    public init(socketPath: String = ConfigStore.shared.socketPath, handler: @escaping Handler) {
        self.socketPath = socketPath
        self.handler = handler
    }

    public func start() {
        guard !running else { return }
        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            close(fd)
            return
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            rawBuf.initializeMemory(as: UInt8.self, repeating: 0)
            for (idx, b) in pathBytes.enumerated() {
                rawBuf[idx] = b
            }
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            return
        }
        chmod(socketPath, 0o600)

        guard listen(fd, 8) == 0 else {
            close(fd)
            unlink(socketPath)
            return
        }

        self.serverFD = fd
        self.running = true

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    public func stop() {
        running = false
        if serverFD >= 0 {
            close(serverFD)
            serverFD = -1
        }
        unlink(socketPath)
    }

    private func acceptLoop() {
        while running && serverFD >= 0 {
            var clientAddr = sockaddr_un()
            var len = socklen_t(MemoryLayout<sockaddr_un>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr -> Int32 in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(serverFD, sa, &len)
                }
            }
            if clientFD < 0 {
                if !running { break }
                continue
            }
            handleClient(fd: clientFD)
        }
    }

    private func handleClient(fd: Int32) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
            if buffer.contains(0x0A) { break }
            if buffer.count > 65536 { break }
        }

        let request: ControlRequest
        do {
            request = try JSONDecoder().decode(ControlRequest.self, from: buffer)
        } catch {
            send(response: ControlResponse(ok: false, message: "无效请求 JSON: \(error.localizedDescription)"), to: fd)
            close(fd)
            return
        }

        let sem = DispatchSemaphore(value: 0)
        var reply = ControlResponse(ok: false, message: "未响应")
        Task {
            reply = await self.handler(request)
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 15.0)
        send(response: reply, to: fd)
        close(fd)
    }

    private func send(response: ControlResponse, to fd: Int32) {
        guard var data = try? JSONEncoder().encode(response) else { return }
        data.append(0x0A)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var total = 0
            while total < data.count {
                let written = write(fd, base.advanced(by: total), data.count - total)
                if written <= 0 { break }
                total += written
            }
        }
    }
}

/// Client used by `vdctl` to communicate with the running `VirtualDisplayStudio` app.
public enum ControlSocketClient {
    public static func send(_ request: ControlRequest, socketPath: String = ConfigStore.shared.socketPath) -> ControlResponse? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            rawBuf.initializeMemory(as: UInt8.self, repeating: 0)
            for (idx, b) in pathBytes.enumerated() {
                rawBuf[idx] = b
            }
        }

        let conn = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard conn == 0 else { return nil }

        guard var payload = try? JSONEncoder().encode(request) else { return nil }
        payload.append(0x0A)
        payload.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var total = 0
            while total < payload.count {
                let n = write(fd, base.advanced(by: total), payload.count - total)
                if n <= 0 { break }
                total += n
            }
        }
        shutdown(fd, SHUT_WR)

        var responseData = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 { break }
            responseData.append(contentsOf: chunk[0..<n])
        }
        return try? JSONDecoder().decode(ControlResponse.self, from: responseData)
    }
}
