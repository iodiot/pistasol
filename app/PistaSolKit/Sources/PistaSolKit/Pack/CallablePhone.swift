/// What to dial of a club's phone, which may be several in a row ("+34917388100;+34917388121"): the first.
public func callablePhone(_ text: String) -> String? {
    let first = text.split(whereSeparator: { ";,/|".contains($0) }).first.map(String.init) ?? ""
    let digits = first.filter { "+0123456789".contains($0) }
    return digits.contains(where: \.isNumber) ? digits : nil
}
