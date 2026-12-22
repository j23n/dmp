import CoreGraphics
import CoreText
import Foundation
import Letters

/// Draws a complaint as a PDF in A4: the letter, the course of events, then every mail in full.
enum ComplaintPDF {
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin: CGFloat = 56

    static func data(for complaint: Complaint) -> Data? {
        let result = NSMutableData()
        var box = page
        guard let consumer = CGDataConsumer(data: result as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }

        let letter = NSMutableAttributedString()
        letter.append(text(complaint.title + "\n\n", size: 16, bold: true))
        letter.append(text(complaint.body + "\n\n", size: 11))
        letter.append(text(complaint.timelineTitle + "\n", size: 13, bold: true))
        for entry in complaint.timeline { letter.append(text("\(entry.date): \(entry.text)\n", size: 11)) }
        draw(letter, in: context)

        for exhibit in complaint.exhibits {
            let sheet = NSMutableAttributedString()
            sheet.append(text(exhibit.title + "\n\n", size: 13, bold: true))
            sheet.append(text(exhibit.text, size: 10))
            draw(sheet, in: context)
        }
        context.closePDF()
        return result as Data
    }

    private static func text(_ string: String, size: CGFloat, bold: Bool = false) -> NSAttributedString {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        return NSAttributedString(string: string, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ])
    }

    /// Fills as many pages as the text needs.
    private static func draw(_ text: NSAttributedString, in context: CGContext) {
        let setter = CTFramesetterCreateWithAttributedString(text)
        let path = CGPath(rect: page.insetBy(dx: margin, dy: margin), transform: nil)
        var start = 0
        while start < text.length {
            context.beginPDFPage(nil)
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), path, nil)
            CTFrameDraw(frame, context)
            context.endPDFPage()
            let drawn = CTFrameGetVisibleStringRange(frame).length
            guard drawn > 0 else { return }
            start += drawn
        }
    }
}
