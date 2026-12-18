#!/usr/bin/env swift
//
//  generate_assets.swift
//  Generates the bitmap and PDF assets used by the sample publications.
//  Usage: swift Scripts/generate_assets.swift <output-dir>
//

import AppKit
import CoreGraphics
import CoreText
import Foundation
import PDFKit

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/sample_assets")
try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func drawText(_ text: String, in context: CGContext, rect: CGRect, size: CGFloat, color textColor: CGColor, bold: Bool = false, alignment: CTTextAlignment = .center) {
    let fontName = bold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
    let font = CTFontCreateWithName(fontName as CFString, size, nil)
    var align = alignment
    let paragraph = withUnsafeBytes(of: &align) { buffer -> CTParagraphStyle in
        let settings = [CTParagraphStyleSetting(spec: .alignment, valueSize: buffer.count, value: buffer.baseAddress!)]
        return CTParagraphStyleCreate(settings, settings.count)
    }
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor,
        NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
    ]
    let attributed = NSAttributedString(string: text, attributes: attributes)
    let framesetter = CTFramesetterCreateWithAttributedString(attributed)
    let path = CGPath(rect: rect, transform: nil)
    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
    CTFrameDraw(frame, context)
}

func bitmap(width: Int, height: Int, draw: (CGContext) -> Void) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(context)
    let image = context.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
}

// MARK: - EPUB cover

let cover = bitmap(width: 600, height: 900) { ctx in
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color(0x7A1F1F), color(0x2B0B0B)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 900), end: CGPoint(x: 0, y: 0), options: [])
    ctx.setStrokeColor(color(0xE8C873))
    ctx.setLineWidth(4)
    ctx.stroke(CGRect(x: 40, y: 40, width: 520, height: 820))
    ctx.setLineWidth(1.5)
    ctx.stroke(CGRect(x: 55, y: 55, width: 490, height: 790))
    drawText("古文观止", in: ctx, rect: CGRect(x: 60, y: 480, width: 480, height: 160), size: 96, color: color(0xF3E2B3), bold: true)
    drawText("选读", in: ctx, rect: CGRect(x: 60, y: 380, width: 480, height: 90), size: 56, color: color(0xE8C873))
    drawText("ReadiumOC 示例书籍", in: ctx, rect: CGRect(x: 60, y: 120, width: 480, height: 50), size: 26, color: color(0xF3E2B3))
}
try cover.write(to: outputDir.appendingPathComponent("cover.jpg"))

let illustration = bitmap(width: 800, height: 450) { ctx in
    ctx.setFillColor(color(0xF6EEDC))
    ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 450))
    // Mountains
    ctx.setFillColor(color(0x6B8E7A))
    ctx.move(to: CGPoint(x: 0, y: 120)); ctx.addLine(to: CGPoint(x: 220, y: 360)); ctx.addLine(to: CGPoint(x: 420, y: 120)); ctx.fillPath()
    ctx.setFillColor(color(0x4F6F5E))
    ctx.move(to: CGPoint(x: 300, y: 120)); ctx.addLine(to: CGPoint(x: 560, y: 400)); ctx.addLine(to: CGPoint(x: 800, y: 120)); ctx.fillPath()
    // Peach blossoms
    for i in 0..<40 {
        let x = CGFloat((i * 97) % 800), y = CGFloat(40 + (i * 53) % 90)
        ctx.setFillColor(color(0xF29CB1, 0.9))
        ctx.fillEllipse(in: CGRect(x: x, y: y, width: 18, height: 18))
    }
    ctx.setFillColor(color(0x7FA7C9))
    ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 40))
    drawText("桃花源", in: ctx, rect: CGRect(x: 0, y: 380, width: 800, height: 60), size: 40, color: color(0x5A3A2A), bold: true)
}
try illustration.write(to: outputDir.appendingPathComponent("taohuayuan.jpg"))

// MARK: - Fixed-layout pages

let fxlColors: [UInt32] = [0x2E86AB, 0xA23B72, 0xF18F01, 0x3B1F2B]
for (index, hex) in fxlColors.enumerated() {
    let page = bitmap(width: 600, height: 800) { ctx in
        ctx.setFillColor(color(hex))
        ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
        ctx.setFillColor(color(0xFFFFFF, 0.15))
        for i in 0..<8 {
            ctx.fillEllipse(in: CGRect(x: CGFloat(i * 80 - 40), y: CGFloat((i * 137) % 700), width: 160, height: 160))
        }
        drawText("第 \(index + 1) 页", in: ctx, rect: CGRect(x: 0, y: 360, width: 600, height: 100), size: 72, color: color(0xFFFFFF), bold: true)
    }
    try page.write(to: outputDir.appendingPathComponent("fxl_page\(index + 1).jpg"))
}

// MARK: - Comic pages

let comicColors: [UInt32] = [0xFFD166, 0x06D6A0, 0x118AB2, 0xEF476F, 0x8338EC, 0x073B4C]
for (index, hex) in comicColors.enumerated() {
    let page = bitmap(width: 800, height: 1200) { ctx in
        ctx.setFillColor(color(0xFFFFFF))
        ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 1200))
        ctx.setStrokeColor(color(0x111111))
        ctx.setLineWidth(8)
        let panels = [CGRect(x: 30, y: 640, width: 740, height: 530), CGRect(x: 30, y: 30, width: 360, height: 580), CGRect(x: 410, y: 30, width: 360, height: 580)]
        for (p, rect) in panels.enumerated() {
            ctx.setFillColor(color(hex, p == 0 ? 1 : 0.55))
            ctx.fill(rect)
            ctx.stroke(rect)
        }
        drawText("漫画 · 第 \(index + 1) 页", in: ctx, rect: CGRect(x: 30, y: 860, width: 740, height: 100), size: 64, color: color(0x111111), bold: true)
        drawText("ReadiumOC CBZ", in: ctx, rect: CGRect(x: 30, y: 300, width: 360, height: 60), size: 34, color: color(0x111111))
        drawText("\(index + 1)/\(comicColors.count)", in: ctx, rect: CGRect(x: 410, y: 300, width: 360, height: 60), size: 40, color: color(0x111111))
    }
    try page.write(to: outputDir.appendingPathComponent(String(format: "comic_%02d.jpg", index + 1)))
}

// MARK: - PDF

let pdfURL = outputDir.appendingPathComponent("sample.pdf")
let chapters = [
    ("第一章 概述", "ReadiumOC 是 Readium swift-toolkit 的 Objective-C 实现，包含 Shared、Streamer 与 Navigator 三个模块。"),
    ("第二章 解析", "Streamer 模块支持 EPUB 2/3、PDF、CBZ 与 Readium Web Publication 格式，并提供定位与搜索服务。"),
    ("第三章 导航", "Navigator 模块基于 WKWebView 渲染 EPUB，支持分页、滚动、高亮装饰与阅读偏好设置。"),
    ("第四章 PDF", "PDF 导航器基于 PDFKit，支持目录跳转、页码定位与全文搜索。"),
    ("第五章 结语", "感谢使用 ReadiumOC。本 PDF 由脚本自动生成，用于演示与测试。"),
]
var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
let pdfContext = CGContext(pdfURL as CFURL, mediaBox: &mediaBox, [kCGPDFContextTitle as String: "ReadiumOC PDF 示例", kCGPDFContextAuthor as String: "ReadiumOC"] as CFDictionary)!
for (index, chapter) in chapters.enumerated() {
    pdfContext.beginPDFPage(nil)
    pdfContext.setFillColor(color(0xFFFFFF))
    pdfContext.fill(mediaBox)
    pdfContext.setFillColor(color(0x2E86AB))
    pdfContext.fill(CGRect(x: 0, y: 760, width: 595, height: 82))
    drawText(chapter.0, in: pdfContext, rect: CGRect(x: 40, y: 770, width: 515, height: 50), size: 30, color: color(0xFFFFFF), bold: true, alignment: .left)
    let body = Array(repeating: chapter.1, count: 8).joined(separator: "\n\n")
    drawText(body, in: pdfContext, rect: CGRect(x: 50, y: 80, width: 495, height: 650), size: 17, color: color(0x222222), alignment: .left)
    drawText("— \(index + 1) —", in: pdfContext, rect: CGRect(x: 0, y: 30, width: 595, height: 30), size: 14, color: color(0x888888))
    pdfContext.endPDFPage()
}
pdfContext.closePDF()

// Adds an outline with PDFKit.
if let document = PDFDocument(url: pdfURL) {
    let root = PDFOutline()
    for (index, chapter) in chapters.enumerated() {
        guard let page = document.page(at: index) else { continue }
        let item = PDFOutline()
        item.label = chapter.0
        item.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: 842))
        root.insertChild(item, at: root.numberOfChildren)
    }
    document.outlineRoot = root
    document.write(to: pdfURL)
}

print("Assets generated in \(outputDir.path)")
