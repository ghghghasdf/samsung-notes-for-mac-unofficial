import Foundation
#if os(macOS)
import AppKit
#endif
import SwiftUI
#if canImport(FoundationXML)
import FoundationXML
#endif

// A small read-only preview of the cloud's strokeBinary records. The cloud
// envelope was examined directly; sdocx's published format research was also
// consulted for channel/framing interpretation. No upstream code is bundled.
// Advanced pen effects and non-stroke page objects are outside this renderer.
private struct InkBytes {
    let bytes: [UInt8]
    var position = 0
    init(_ data: Data) { bytes = Array(data) }
    mutating func take(_ count: Int) throws -> Data {
        guard count >= 0, position <= bytes.count, count <= bytes.count - position else { throw NotesError.message("Incomplete drawing data.") }
        defer { position += count }
        return Data(bytes[position..<(position + count)])
    }
    mutating func integer(_ count: Int) throws -> UInt64 {
        guard (0...8).contains(count), position <= bytes.count - count else { throw NotesError.message("Incomplete drawing data.") }
        var value: UInt64 = 0
        for i in 0..<count { value |= UInt64(bytes[position+i]) << (i*8) }
        position += count
        return value
    }
    mutating func number(_ count: Int) throws -> Double {
        let bits = try integer(count)
        let result = count == 8 ? Double(bitPattern: bits) : Double(Float(bitPattern: UInt32(bits)))
        guard result.isFinite, abs(result) < 10_000_000 else { throw NotesError.message("Unsupported drawing coordinate.") }
        return result
    }
}

private struct InkFrame {
    let kind: Int
    let properties: [UInt8]
    let fields: [UInt8]
    let fixed: Data
    let flexible: Data
    static func bit(_ bytes: [UInt8], _ index: Int) -> Bool { index / 8 < bytes.count && bytes[index / 8] & (1 << (index % 8)) != 0 }
    /// Base frame field 14 is the original canvas of this specific object.
    /// Earlier variable-size metadata (e.g. shape bundles) is not a fixed length.
    /// Walk the known suffix backwards and reject unknown layouts.
    var ownerSize: CGSize? {
        guard kind == 0, Self.bit(fields,14) else {return nil}
        var end = flexible.count
        for field in 15..<max(15,fields.count*8) where Self.bit(fields,field) {
            switch field {
            case 15: end -= 1
            case 16: end -= 20
            case 17,20,21: end -= 4
            case 18: end -= 16
            default: return nil
            }
        }
        guard end >= 8 else {return nil}
        var dims = InkBytes(flexible.subdata(in: (end-8)..<end))
        guard let w = try? dims.integer(4), let h = try? dims.integer(4),
              (1...100000).contains(w), (1...100000).contains(h) else {return nil}
        return CGSize(width: Int(w), height: Int(h))
    }
    init(_ stream: inout InkBytes) throws {
        let length = Int(try stream.integer(4))
        guard length >= 12, length <= 16_000_000 else { throw NotesError.message("Unsupported drawing frame.") }
        var header = InkBytes(try stream.take(length - 4))
        kind = Int(try header.integer(2))
        let split = Int(try header.integer(4))
        let propertyLength = Int(try header.integer(1))
        properties = Array(try header.take(propertyLength))
        let fieldLength = Int(try header.integer(1))
        fields = Array(try header.take(fieldLength))
        let fixedEnd = split == 0 && fields.allSatisfy({ $0 == 0 }) ? length : split
        guard fixedEnd >= header.position + 4, fixedEnd <= length else { throw NotesError.message("Invalid drawing frame bounds.") }
        fixed = try header.take(fixedEnd - 4 - header.position)
        flexible = try header.take(length - fixedEnd)
    }
}

struct InkStroke {
    let points: [CGPoint]
    let color: UInt32
    let tip: PenTip
    let profile: [PenTip.Sample]
    let ownerSize: CGSize?
    init(_ data: Data, pens: [Int:String] = [:]) throws {
        var stream = InkBytes(data)
        let tag = try stream.integer(4), version = try stream.integer(4), revision = try stream.integer(4)
        // Both v4 revisions have the same framed payload. Check the base
        // and ink frame types, bounds and exact channel sizes below.
        guard tag == 0xffffffff, version == 4, revision == 4000 || revision == 0 else {
            throw NotesError.message("Unsupported cloud stroke version.")
        }
        let base = try InkFrame(&stream)
        ownerSize = base.ownerSize
        let ink = try InkFrame(&stream)
        guard base.kind == 0, ink.kind == 1, InkFrame.bit(base.properties, 3), !InkFrame.bit(ink.properties, 3) else { throw NotesError.message("Unsupported or hidden drawing stroke.") }
        if InkFrame.bit(base.fields, 0) {
            var extra = InkBytes(base.flexible)
            // Stroke samples already include the saved rotation. Validate the
            // metadata but do not transform them a second time.
            _ = try extra.number(4)
        }
        var channel = InkBytes(ink.fixed)
        let count = Int(try channel.integer(2))
        let compressed = InkFrame.bit(ink.properties, 0)
        let stylus = InkFrame.bit(ink.properties, 2)
        let expected = count == 0 ? 0 : compressed ? 16 + (count - 1) * 4 + (stylus ? 4 : 2) * (4 + (count - 1) * 2) : count * (stylus ? 32 : 24)
        guard count > 0, count <= 65535, channel.bytes.count - channel.position == expected + 2 else { throw NotesError.message("Unsupported drawing point channels.") }
        var decoded: [CGPoint] = []
        var x = 0.0, y = 0.0
        for index in 0..<count {
            if compressed && index > 0 {
                let dx = try channel.integer(2), dy = try channel.integer(2)
                x += Double(dx & 0x7fff) / 32 * (dx & 0x8000 == 0 ? 1 : -1)
                y += Double(dy & 0x7fff) / 32 * (dy & 0x8000 == 0 ? 1 : -1)
            } else { x = try channel.number(8); y = try channel.number(8) }
            guard abs(x) < 1_000_000, abs(y) < 1_000_000 else { throw NotesError.message("Drawing lies outside preview bounds.") }
            decoded.append(CGPoint(x: x, y: y))
        }
        points = decoded
        func values(_ c: inout InkBytes) throws -> [Double] {
            var current = try c.number(4)
            var result = [current]
            result.reserveCapacity(count)
            for _ in 1..<count {
                if compressed {
                    let raw = try c.integer(2)
                    current += Double(raw & 0x7fff) / 4096 * (raw & 0x8000 == 0 ? 1 : -1)
                } else { current = try c.number(4) }
                result.append(current)
            }
            return result
        }
        let pressure = try values(&channel)
        var stamp = Int(Int32(bitPattern:UInt32(try channel.integer(4))))
        var times = [stamp]
        times.reserveCapacity(count)
        for _ in 1..<count {
            if compressed { stamp += Int(try channel.integer(2)) }
            else { stamp = Int(Int32(bitPattern:UInt32(try channel.integer(4)))) }
            times.append(stamp)
        }
        let tilt = stylus ? try values(&channel) : []
        if stylus { _ = try channel.take(4 + (count-1) * (compressed ? 2:4)) } // orientation
        let tool = Int(try channel.integer(2))
        var style = InkBytes(ink.flexible)
        func has(_ field:Int) -> Bool { InkFrame.bit(ink.fields,field) }
        var penID = has(0) ? Int(try style.integer(4)) : -1
        if has(1) { _ = try style.integer(4) }
        color = has(2) ? UInt32(try style.integer(4)) : 0xff000000
        let penWidth = has(3) ? try style.number(4) : 1
        guard penWidth >= 0, penWidth <= 1000 else { throw NotesError.message("Unsupported drawing pen size.") }
        // Unknown variable-length extensions must not invalidate the stroke.
        var fixed: Double?, threshold = 0.0
        if !has(5) && !has(6) {
            if has(4) { _ = try? style.integer(1) }
            if has(7), let id = try? style.integer(4) { penID = Int(id) }
            if has(8), let value = try? style.number(4), InkFrame.bit(ink.properties,4) { fixed = value }
            for i in 9...12 where has(i) { _ = try? style.integer(4) }
            if has(13) { threshold = (try? style.number(4)) ?? 0 }
        }
        let brush = PenTip(name:pens[penID] ?? "", upper:InkFrame.bit(ink.properties,6),
                           diameter:penWidth, fixed:fixed, tool:tool, threshold:threshold)
        tip = brush
        if brush.isMarker {
            profile = [] // The saved highlighter size is independent of pressure.
        } else {
            profile = brush.profile(points:decoded,pressure:pressure,tilt:tilt,times:times)
        }
    }
    static func penTable(_ root:XMLElement) -> [Int:String] {
        var pens = [Int:String]()
        for entry in root.first("attributes")?.first("stringIdList")?.elements(forName:"stringId") ?? [] {
            guard let id = Int(entry.attr("id")), let raw = Data(base64Encoded:entry.attr("text")),
                  let text = String(data:raw,encoding:.utf8), let name = text.split(separator:".").last else {continue}
            pens[id] = String(name)
        }
        return pens
    }
}

struct DrawingPage: Identifiable {
    var id: Int
    var width: Double
    var height: Double
    var background: UInt32
    var strokes: [InkStroke]
    var unsupported = 0
    init(id: Int, width: Double, height: Double, background: UInt32, strokes: [InkStroke], unsupported: Int = 0) {
        self.id = id; self.width = width; self.height = height; self.background = background
        self.strokes = strokes; self.unsupported = unsupported
    }
    init?(_ page: XMLElement, index: Int, pens:[Int:String] = [:]) {
        id = index
        width = Double(page.attr("width")) ?? 720
        height = Double(page.attr("height")) ?? 1080
        guard width.isFinite, height.isFinite, width > 0, height > 0, width <= 100_000, height <= 100_000 else { return nil }
        background = UInt32(truncatingIfNeeded: Int64(page.attr("bgColor")) ?? -1)
        strokes = []
        for layer in page.first("layerList")?.elements(forName: "layer") ?? [] where layer.attr("visible").lowercased() != "false" {
            let objects = layer.first("objectList")?.elements(forName: "object") ?? []
            for object in objects {
                guard object.attr("type") == "stroke", let data = Data(base64Encoded: object.value("strokeBinary")), data.count <= 16_000_000,
                      let stroke = try? InkStroke(data,pens:pens) else { unsupported += 1; continue }
                strokes.append(stroke)
            }
        }
        guard !strokes.isEmpty || unsupported > 0 else { return nil }
    }
    func draw(in context: CGContext, paper: Bool = true) {
        if paper {
            context.setFillColor(Self.cgColor(background))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let red = Int((background >> 16) & 255), green = Int((background >> 8) & 255), blue = Int(background & 255)
        let dark = paper && (background >> 24) > 127 && (3*red + 6*green + blue < 1280)
        // Keep the PDF selectable. Only blend the highlighter with the paper
        // and printed content. Handwritten ink is painted above that layer.
        for markers in [true,false] {
            context.saveGState()
            context.setBlendMode(markers ? (dark ? .lighten : .darken) : .normal)
            for stroke in strokes where stroke.tip.isMarker == markers {
                context.saveGState()
                if let size = stroke.ownerSize {
                    let scale = width / size.width
                    context.scaleBy(x:scale, y:scale)
                }
                let color = Self.cgColor(stroke.color)
                context.setFillColor(color)
                if markers {
                    context.setStrokeColor(color)
                    PenPainter.mark(stroke.points,tip:stroke.tip,in:context)
                } else {
                    PenPainter.draw(stroke.profile,in:context)
                }
                context.restoreGState()
            }
            context.restoreGState()
        }
    }
    static func cgColor(_ argb: UInt32) -> CGColor {
        CGColor(red: CGFloat((argb >> 16) & 255) / 255, green: CGFloat((argb >> 8) & 255) / 255, blue: CGFloat(argb & 255) / 255, alpha: CGFloat((argb >> 24) & 255) / 255)
    }
    static func pdf(_ pages: [DrawingPage]) throws -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw NotesError.message("Could not prepare the drawing preview.") }
        for page in pages {
            let box = CGRect(x: 0, y: 0, width: page.width, height: page.height)
            context.beginPDFPage([kCGPDFContextMediaBox as String: withUnsafeBytes(of: box) { Data($0) }] as CFDictionary)
            context.translateBy(x: 0, y: page.height); context.scaleBy(x: 1, y: -1)
            page.draw(in: context); context.endPDFPage()
        }
        context.closePDF(); return data as Data
    }
}

extension XMLElement {
    var bytes: Data { Data(xmlString(options: []).utf8) }
    func first(_ name: String) -> XMLElement? { elements(forName: name).first }
    func value(_ name: String) -> String { first(name)?.stringValue ?? "" }
    func attr(_ name: String) -> String { attribute(forName: name)?.stringValue ?? "" }
}
enum StyledText {
    static let marker = try! NSRegularExpression(pattern: "<\\?.*?\\?>", options: [.dotMatchesLineSeparators])
    static func decode(_ encoded: String) throws -> String {
        if encoded.isEmpty { return "" }
        guard let data = Data(base64Encoded: encoded), let source = String(data: data, encoding: .utf8) else {
            throw NotesError.message("This text uses an unsupported encoding. Its original data has been retained.")
        }
        var output = ""
        var offset = source.startIndex
        for match in marker.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            guard let range = Range(match.range, in: source) else { continue }
            output += try decodeRun(String(source[offset..<range.lowerBound]))
            offset = range.upperBound
        }
        output += try decodeRun(String(source[offset...]))
        return output
    }
    static func decodeRun(_ value: String) throws -> String {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        let compact = value.filter { !$0.isWhitespace }
        guard let data = Data(base64Encoded: compact),
              let text = String(data: data, encoding: .utf8) else {
            throw NotesError.message("This text includes an unsupported span. Export the original document to retain it.")
        }
        return text
    }
}
