// Desenha o ícone do app (1024×1024) e gera Resources/AppIcon.icns.
// Rodar: swift scripts/icone.swift
import AppKit

let tam: CGFloat = 1024
func cor(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Desenha em 1024×1024 pixels exatos (sem o 2× da tela Retina).
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(tam), pixelsHigh: Int(tam), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Fundo: quadrado arredondado do macOS (824 px, margem de 100) com sombra.
let caixa = CGRect(x: 100, y: 100, width: 824, height: 824)
let forma = CGPath(roundedRect: caixa, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: cor(0x000000, 0.45).cgColor)
ctx.addPath(forma); ctx.setFillColor(cor(0x15111C).cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(forma); ctx.clip()
let fundo = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [cor(0x2A2033).cgColor, cor(0x130F18).cgColor] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(fundo, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// brilho suave das duas cores
for (hex, p) in [(UInt32(0xD97757), CGPoint(x: 260, y: 820)), (UInt32(0x10A37F), CGPoint(x: 800, y: 220))] {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [cor(hex, 0.28).cgColor, cor(hex, 0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: 520, options: [])
}
// borda clara em cima
ctx.addPath(forma); ctx.setStrokeColor(cor(0xFFFFFF, 0.10).cgColor); ctx.setLineWidth(4); ctx.strokePath()
ctx.restoreGState()

// Dois anéis de uso: fora o Claude (terracota), dentro o ChatGPT (verde).
let centro = CGPoint(x: 512, y: 512)
func anel(raio: CGFloat, largura: CGFloat, fracao: CGFloat, hex: UInt32, hex2: UInt32) {
    // trilho
    ctx.setLineCap(.round)
    ctx.setLineWidth(largura)
    ctx.setStrokeColor(cor(0xFFFFFF, 0.07).cgColor)
    ctx.addArc(center: centro, radius: raio, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    // arco com degradê (começa no topo, sentido horário)
    let inicio = CGFloat.pi / 2, fim = inicio - fracao * .pi * 2
    let arco = CGMutablePath()
    arco.addArc(center: centro, radius: raio, startAngle: inicio, endAngle: fim, clockwise: true)
    let traco = arco.copy(strokingWithWidth: largura, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 40, color: cor(hex, 0.55).cgColor)
    ctx.addPath(traco); ctx.setFillColor(cor(hex).cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(traco); ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [cor(hex2).cgColor, cor(hex).cgColor] as CFArray, locations: [0, 1])!
    // o degradê passa das pontas arredondadas, para não sobrar faixa sem cor
    ctx.drawLinearGradient(g, start: CGPoint(x: centro.x, y: centro.y + raio + largura), end: CGPoint(x: centro.x, y: centro.y - raio - largura),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}
anel(raio: 268, largura: 74, fracao: 0.72, hex: 0xD97757, hex2: 0xF0A07F)
anel(raio: 168, largura: 74, fracao: 0.45, hex: 0x10A37F, hex2: 0x4FD1A5)

// Ponto no centro.
ctx.setFillColor(cor(0xFFFFFF, 0.92).cgColor)
ctx.fillEllipse(in: CGRect(x: centro.x - 34, y: centro.y - 34, width: 68, height: 68))

NSGraphicsContext.restoreGraphicsState()

// Salva PNG e gera o .icns.
let raiz = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let png = raiz.appendingPathComponent("docs/icone.png")
try! rep.representation(using: .png, properties: [:])!.write(to: png)
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    for (escala, sufixo) in [(1, ""), (2, "@2x")] {
        let px = s * escala
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        p.arguments = ["-z", "\(px)", "\(px)", png.path, "--out", set.appendingPathComponent("icon_\(s)x\(s)\(sufixo).png").path]
        p.standardOutput = FileHandle.nullDevice
        try! p.run(); p.waitUntilExit()
    }
}
let i = Process()
i.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
i.arguments = ["-c", "icns", set.path, "-o", raiz.appendingPathComponent("Resources/AppIcon.icns").path]
try! i.run(); i.waitUntilExit()
print("ok: docs/icone.png e Resources/AppIcon.icns")
