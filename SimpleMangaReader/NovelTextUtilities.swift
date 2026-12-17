import Foundation
import CoreFoundation

enum NovelTextUtilities {
    static let gb18030Encoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0632))
    )
    static let big5Encoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0A03))
    )

    static func decodeText(_ data: Data) throws -> String {
        if data.isEmpty {
            throw NovelBookLoaderError.emptyText
        }
        let bytes = [UInt8](data.prefix(4))
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            if let text = String(data: Data(data.dropFirst(3)), encoding: .utf8), !text.isEmpty {
                return normalizedNewlines(text)
            }
        }
        if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xFE {
            if let text = String(data: data, encoding: .utf16LittleEndian), !text.isEmpty {
                return normalizedNewlines(text)
            }
        }
        if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
            if let text = String(data: data, encoding: .utf16BigEndian), !text.isEmpty {
                return normalizedNewlines(text)
            }
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return normalizedNewlines(text)
        }
        let candidates: [String.Encoding] = [
            gb18030Encoding,
            big5Encoding,
            .utf16LittleEndian,
            .utf16BigEndian,
            .utf16,
            .windowsCP1252,
            .isoLatin1
        ]
        for encoding in candidates {
            if let text = String(data: data, encoding: encoding), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return normalizedNewlines(text)
            }
        }
        throw NovelBookLoaderError.emptyText
    }

    static func normalizedNewlines(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    static func convertChinese(_ text: String, to mode: NovelConversionMode) -> String {
        guard mode != .none, !text.isEmpty else { return text }
        let transform: String
        switch mode {
        case .none:
            return text
        case .simplified:
            transform = "Traditional-Simplified"
        case .traditional:
            transform = "Simplified-Traditional"
        }
        guard let mutable = text.mutableCopy() as? NSMutableString else { return text }
        CFStringTransform(mutable, nil, transform as CFString, false)
        return mutable as String
    }

    static func isValidRegex(_ pattern: String) -> Bool {
        guard !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return (try? NSRegularExpression(pattern: pattern, options: [])) != nil
    }

    static func applyReplacementRules(_ text: String, rules: [NovelReplacementRule]) -> String {
        guard !text.isEmpty else { return text }
        var result = text
        for rule in rules where rule.enabled && !rule.pattern.isEmpty {
            if rule.isRegex {
                guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: []) else { continue }
                let range = NSRange(location: 0, length: (result as NSString).length)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: rule.replacement)
            } else {
                result = result.replacingOccurrences(of: rule.pattern, with: rule.replacement)
            }
        }
        return result
    }

    static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func stripHTMLTags(_ html: String) -> String {
        let withoutTags = replaceRegex(html, pattern: "(?is)<[^>]+>", with: " ")
        let decoded = decodeHTMLEntities(withoutTags)
        return decoded
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func htmlToPlainText(_ html: String) -> String {
        var text = replaceRegex(html, pattern: "(?is)<(script|style|head|noscript)\\b[^>]*>.*?</\\1\\s*>", with: " ")
        text = replaceRegex(text, pattern: "(?i)<br\\s*/?>", with: "\n")
        text = replaceRegex(
            text,
            pattern: "(?i)</(p|div|h[1-6]|li|tr|section|article|blockquote|pre|table|ul|ol)\\s*>",
            with: "\n"
        )
        text = replaceRegex(text, pattern: "(?is)<[^>]+>", with: "")
        text = decodeHTMLEntities(text)
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        let lines = text
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func convertHTMLText(_ html: String, mode: NovelConversionMode) -> String {
        guard mode != .none, !html.isEmpty else { return html }
        guard let regex = try? NSRegularExpression(pattern: "(<[^>]+>)", options: []) else { return html }
        let ns = html as NSString
        let matches = regex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return convertChinese(html, to: mode)
        }
        var result = ""
        var cursor = 0
        for match in matches {
            let start = match.range.location
            if start > cursor {
                let segment = ns.substring(with: NSRange(location: cursor, length: start - cursor))
                result += convertChinese(segment, to: mode)
            }
            result += ns.substring(with: match.range)
            cursor = start + match.range.length
        }
        if cursor < ns.length {
            let tail = ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
            result += convertChinese(tail, to: mode)
        }
        return result
    }

    static func decodeHTMLEntities(_ input: String) -> String {
        var result = input
        if let regex = try? NSRegularExpression(pattern: "&#[xX]([0-9A-Fa-f]+);|&#([0-9]+);", options: []) {
            let ns = result as NSString
            let matches = regex.matches(in: result, options: [], range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                var scalarValue: UInt32?
                if match.range(at: 1).location != NSNotFound {
                    let hex = ns.substring(with: match.range(at: 1))
                    scalarValue = UInt32(hex, radix: 16)
                } else if match.range(at: 2).location != NSNotFound {
                    let dec = ns.substring(with: match.range(at: 2))
                    scalarValue = UInt32(dec, radix: 10)
                }
                guard let value = scalarValue, let scalar = UnicodeScalar(value) else { continue }
                result = (result as NSString).replacingCharacters(in: match.range, with: String(Character(scalar)))
            }
        }
        let named: [(String, String)] = [
            ("&nbsp;", " "),
            ("&ensp;", " "),
            ("&emsp;", " "),
            ("&thinsp;", " "),
            ("&ldquo;", "“"),
            ("&rdquo;", "”"),
            ("&lsquo;", "‘"),
            ("&rsquo;", "’"),
            ("&hellip;", "…"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&middot;", "·"),
            ("&bull;", "•"),
            ("&copy;", "©"),
            ("&reg;", "®"),
            ("&trade;", "™"),
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&shy;", ""),
            ("&amp;", "&")
        ]
        for (entity, replacement) in named {
            if result.contains(entity) {
                result = result.replacingOccurrences(of: entity, with: replacement)
            }
        }
        return result
    }

    static func replaceRegex(_ input: String, pattern: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return input }
        let range = NSRange(location: 0, length: (input as NSString).length)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: replacement)
    }
}