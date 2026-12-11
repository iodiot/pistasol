import Foundation

/// A link that opens a new email with all of this in it. Everything but letters and digits is encoded: a link may hold
/// a bare "?" further on, as `URLComponents` writes it, but Gmail drops what comes after it.
public func mailLink(to address: String, subject: String, body: String) -> URL? {
    let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
    let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
    return URL(string: "mailto:\(address)?subject=\(encoded(subject))&body=\(encoded(lines))")
}
