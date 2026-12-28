import Foundation

extension String {
    func regexFirst(_ pattern: String) -> String? {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = r.firstMatch(in: self, range: NSRange(location: 0, length: (self as NSString).length)),
              m.numberOfRanges > 1 else { return nil }
        return (self as NSString).substring(with: m.range(at: 1))
    }
}
