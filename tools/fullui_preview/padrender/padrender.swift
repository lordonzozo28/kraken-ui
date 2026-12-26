// padrender: draws Full UI's iOS pad with the app's own touch shader (gfx_metal.m's CLEAR_MSL touch_vs /
// touch_fs, extracted to a .metal source by render.py) over a picture, on this Mac's GPU, as gfx_metal.m's
// draw_touch / touch_quad / label_cell do on the phone (straight alpha blending, the 256x96 label cells
// of the system font's emphasized weight at 64 pt). Preview tooling only; nothing here goes to the phone.
//   padrender <shader.metal> <shapes.json> <in.png> <out.png>
// shapes.json: {"ios": 1, "shapes": [{"x","y","hw","hh" (pixels), "kind" (GFX_TOUCH_*), "sym", "pressed",
// "alpha", "label"}]}
import AppKit
import CoreText
import Foundation
import Metal

let args = CommandLine.arguments
let src = try! String(contentsOfFile: args[1], encoding: .utf8)
let js = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String: Any]
let shapes = js["shapes"] as! [[String: Any]]
let ios = (js["ios"] as? Int ?? 0) != 0
let dev = MTLCreateSystemDefaultDevice()!
let lib = try! dev.makeLibrary(source: src, options: nil)
let pd = MTLRenderPipelineDescriptor()
pd.vertexFunction = lib.makeFunction(name: "touch_vs")
pd.fragmentFunction = lib.makeFunction(name: "touch_fs")
pd.colorAttachments[0].pixelFormat = .rgba8Unorm
pd.colorAttachments[0].isBlendingEnabled = true
pd.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
pd.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
pd.colorAttachments[0].sourceAlphaBlendFactor = .one
pd.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
let pipe = try! dev.makeRenderPipelineState(descriptor: pd)

// the picture
let img = NSImage(contentsOfFile: args[3])!
let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let W = cg.width, H = cg.height
var px = [UInt8](repeating: 0, count: W * H * 4)
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false)
td.usage = [.renderTarget, .shaderRead]
td.storageMode = .shared
let target = dev.makeTexture(descriptor: td)!
target.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: px, bytesPerRow: W * 4)

// the labels' atlas (gfx_metal.m label_cell)
let LW = 256, LH = 96, COLS = 4, ROWS = 10
let ld = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: LW * COLS, height: LH * ROWS, mipmapped: false)
ld.storageMode = .shared
let labels = dev.makeTexture(descriptor: ld)!
var cells: [String: Int] = [:]
func labelCell(_ text: String) -> Int {
    if let i = cells[text] { return i }
    let i = cells.count
    if i >= COLS * ROWS { return -1 }
    var buf = [UInt8](repeating: 0, count: LW * LH)
    let gray = CGColorSpaceCreateDeviceGray()
    let c = CGContext(data: &buf, width: LW, height: LH, bitsPerComponent: 8, bytesPerRow: LW, space: gray,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, 64.0, nil)!
    let attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    let b = CTLineGetImageBounds(line, c)
    let k = min(1.0, min(Double(LW - 16) / max(Double(b.width), 1), Double(LH - 16) / max(Double(b.height), 1)))
    c.translateBy(x: CGFloat(LW) * 0.5, y: CGFloat(LH) * 0.5)
    c.scaleBy(x: CGFloat(k), y: CGFloat(k))
    c.textPosition = CGPoint(x: -b.origin.x - b.width * 0.5, y: -b.origin.y - b.height * 0.5)
    CTLineDraw(line, c)
    labels.replace(region: MTLRegionMake2D((i % COLS) * LW, (i / COLS) * LH, LW, LH), mipmapLevel: 0, withBytes: buf, bytesPerRow: LW)
    cells[text] = i
    return i
}

struct TU {
    var rect: SIMD4<Float>, cell: SIMD4<Float>
    var kind: UInt32, sym: UInt32, pressed: UInt32
    var alpha: Float
    var th0: SIMD4<Float>, th1: SIMD4<Float>, th2: SIMD4<Float>, th3: SIMD4<Float>
}
let sd = MTLSamplerDescriptor()
sd.minFilter = .linear; sd.magFilter = .linear
let samp = dev.makeSamplerState(descriptor: sd)!
let q = dev.makeCommandQueue()!
let cb = q.makeCommandBuffer()!
let rp = MTLRenderPassDescriptor()
rp.colorAttachments[0].texture = target
rp.colorAttachments[0].loadAction = .load
rp.colorAttachments[0].storeAction = .store
let e = cb.makeRenderCommandEncoder(descriptor: rp)!
e.setRenderPipelineState(pipe)
var size = SIMD2<Float>(Float(W), Float(H))
e.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
e.setFragmentTexture(labels, index: 0)
e.setFragmentSamplerState(samp, index: 0)
for s in shapes {
    let x = Float(s["x"] as! Double), y = Float(s["y"] as! Double)
    let hw = Float(s["hw"] as! Double), hh0 = Float(s["hh"] as! Double)
    let kind = s["kind"] as! Int, sym = s["sym"] as? Int ?? 0, pressed = s["pressed"] as? Int ?? 0
    let alpha = Float(s["alpha"] as? Double ?? 1), label = s["label"] as? String ?? ""
    let hh = (kind == 2 || kind == 5) ? hh0 : hw
    var u = TU(rect: SIMD4(x - hw / 0.86, y - hh / 0.86, 2 * hw / 0.86, 2 * hh / 0.86), cell: .zero,
               kind: kind == 2 ? 2 : kind == 3 ? 3 : kind == 4 ? 4 : kind == 5 ? 5 : kind == 0 ? 0 : 1, sym: UInt32(sym),
               pressed: UInt32(ios && sym != 12 && pressed > 0 ? pressed : (pressed != 0 ? 1 : 0)), alpha: alpha,
               th0: SIMD4(0, 0, 0, ios ? 2 : 0), th1: .zero, th2: .zero, th3: .zero)
    if kind == 7 { u.kind = 7; u.rect = SIMD4(x - hw, y - hw, 2 * hw, 2 * hw) }
    if kind == 8 { u.kind = 8; u.rect = SIMD4(x - hw, y - hh0, 2 * hw, 2 * hh0) }
    if !label.isEmpty && sym == 0 && u.kind != 7 && u.kind != 8 {
        let c = labelCell(label)
        if c >= 0 { u.cell = SIMD4(Float(c % COLS) / Float(COLS), Float(c / COLS) / Float(ROWS), 1 / Float(COLS), 1 / Float(ROWS)) }
    }
    e.setVertexBytes(&u, length: MemoryLayout<TU>.stride, index: 0)
    e.setFragmentBytes(&u, length: MemoryLayout<TU>.stride, index: 0)
    e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
}
e.endEncoding()
cb.commit()
cb.waitUntilCompleted()
target.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
let out = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[4]))
