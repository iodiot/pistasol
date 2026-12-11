import Foundation

/// A link that opens a new email with all of this in it. Everything but letters and digits is encoded: a link may hold
/// a bare "?" further on, as `URLComponents` writes it, but Gmail drops what comes after it.
public func mailLink(to address: String, subject: String, body: String) -> URL? {
    let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
    let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
    return URL(string: "mailto:\(address)?subject=\(encoded(subject))&body=\(encoded(lines))")
}

/// What to dial of a club's phone, which may be several in a row ("+34917388100;+34917388121"): the first.
public func callablePhone(_ text: String) -> String? {
    let first = text.split(whereSeparator: { ";,/|".contains($0) }).first.map(String.init) ?? ""
    let digits = first.filter { "+0123456789".contains($0) }
    return digits.contains(where: \.isNumber) ? digits : nil
}
