// 웹 조이스틱용 아주 작은 WebSocket (RFC 6455, 짧은 글만)
import Foundation
import Network
import CryptoKit

final class WebSocket {
    let c: NWConnection; var id: String?
    // 화면 함께 보기
    var game = false, sent: [UInt32: Double] = [:], shot: UInt32 = 0, slow = 0.03
    private(set) weak var pipe: StillPipe?
    func watch(_ p: StillPipe?) { guard pipe !== p else { return }; pipe?.leave(self); pipe = p; p?.enter(self) }
    func picture(_ d: Data) { frame(0x2, d) }
    private var buf = Data(), onText: ((String) -> Void)?
    init(_ c: NWConnection) { self.c = c }
    static func answer(_ key: String) -> Data {
        let a = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
        return Data("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(a)\r\n\r\n".utf8)
    }
    func open(_ key: String, _ got: @escaping (String) -> Void) { onText = got; c.send(content: Self.answer(key), completion: .contentProcessed { _ in }); read() }
    func send(_ d: Data) { frame(0x1, d) }
    private func frame(_ op: UInt8, _ d: Data) {
        var h = Data([0x80 | op]); if d.count < 126 { h.append(UInt8(d.count)) } else if d.count > 65535 { h.append(127); for i in stride(from: 56, through: 0, by: -8) { h.append(UInt8(d.count >> i & 255)) } } else { h.append(contentsOf: [126, UInt8(d.count >> 8), UInt8(d.count & 255)]) }
        c.send(content: h + d, completion: .contentProcessed { _ in })
    }
    private func read() {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] d, _, end, err in
            guard let self else { return }
            if let d { self.buf.append(d) }
            if !self.parse() || end || err != nil { self.c.cancel() } else { self.read() }
        }
    }
    /// 잘못된 묶음이거나 닫기면 false
    private func parse() -> Bool {
        while buf.count >= 2 {
            let b = [UInt8](buf.prefix(4)), fin = b[0] & 0x80 != 0, op = b[0] & 15; var n = Int(b[1] & 127), o = 2
            guard fin, b[1] & 0x80 != 0, n < 127 else { return false }
            if n == 126 { guard b.count >= 4 else { return true }; n = Int(b[2]) << 8 | Int(b[3]); o = 4 }
            guard n <= 2048 else { return false }
            guard buf.count >= o + 4 + n else { return true }
            let all = [UInt8](buf.prefix(o + 4 + n)), body = Data((0..<n).map { all[o + 4 + $0] ^ all[o + $0 % 4] })
            buf = Data(buf.dropFirst(o + 4 + n))
            switch op { case 1: onText?(String(decoding: body, as: UTF8.self)); case 8: frame(8, body.prefix(2)); return false; case 9: frame(10, body); case 10: break; default: return false }
        }
        return true
    }
}
