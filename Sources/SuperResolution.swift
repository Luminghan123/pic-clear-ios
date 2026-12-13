import Foundation
import CoreML
import UIKit

enum SRError: LocalizedError {
    case modelNotFound
    case badImage
    case inference(String)
    var errorDescription: String? {
        switch self {
        case .modelNotFound: return "内置 AI 模型未找到"
        case .badImage: return "图片读取失败"
        case .inference(let s): return "推理失败：\(s)"
        }
    }
}

final class SuperResolution {
    private var model: MLModel?
    private let tile = 256
    private let scale = 4
    private let ov = 16

    func load() throws {
        guard let url = Bundle.main.url(forResource: "RealESRGAN", withExtension: "mlmodelc") else {
            throw SRError.modelNotFound
        }
        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: cfg)
    }

    func process(image: UIImage, progress: @escaping (Double) -> Void) throws -> UIImage {
        guard let model = model else { throw SRError.modelNotFound }

        // 限制输入边长，避免 4x 输出过大导致内存溢出
        let maxSide = 800
        var w = Int(image.size.width * image.scale)
        var h = Int(image.size.height * image.scale)
        if w <= 0 || h <= 0 { w = Int(image.size.width); h = Int(image.size.height) }
        if max(w, h) > maxSide {
            let r = CGFloat(maxSide) / CGFloat(max(w, h))
            w = Int(CGFloat(w) * r)
            h = Int(CGFloat(h) * r)
        }
        if w < 1 { w = 1 }
        if h < 1 { h = 1 }

        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw SRError.badImage
        }
        ctx.draw(image.cgImage!, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { throw SRError.badImage }
        let src = data.bindMemory(to: UInt8.self, capacity: w * h * 4)

        let outW = w * scale
        let outH = h * scale
        let tileOut = tile * scale
        var acc = [Float](repeating: 0, count: outW * outH * 3)
        var wsum = [Float](repeating: 0, count: outW * outH)

        guard let inputName = model.modelDescription.inputDescriptionsByName.keys.first else {
            throw SRError.inference("模型无输入描述")
        }
        guard let outputName = model.modelDescription.outputDescriptionsByName.keys.first else {
            throw SRError.inference("模型无输出描述")
        }

        let step = tile - ov
        let nx = max(1, Int(ceil(Double(w) / Double(step))))
        let ny = max(1, Int(ceil(Double(h) / Double(step))))
        var count = 0

        for ty in 0..<ny {
            for tx in 0..<nx {
                let ix0 = tx * step
                let iy0 = ty * step

                guard let input = try? MLMultiArray(shape: [1, 3, tile, tile] as [NSNumber],
                                                    dataType: .float32) else {
                    throw SRError.inference("无法分配输入张量")
                }
                let ip = input.dataPointer.bindMemory(to: Float.self, capacity: input.count)
                let is = input.strides.map { $0.intValue } // 紧凑 NCHW: [3*tile*tile, tile*tile, tile, 1]
                for j in 0..<tile {
                    for i in 0..<tile {
                        let sx = min(ix0 + i, w - 1)
                        let sy = min(iy0 + j, h - 1)
                        let si = (sy * w + sx) * 4
                        let base = is[2] * j + is[3] * i
                        ip[is[1] * 0 + base] = Float(src[si]) / 255
                        ip[is[1] * 1 + base] = Float(src[si + 1]) / 255
                        ip[is[1] * 2 + base] = Float(src[si + 2]) / 255
                    }
                }

                let provider = try MLDictionaryFeatureProvider(dictionary: [
                    inputName: MLFeatureValue(multiArray: input)
                ])
                let out = try model.prediction(from: provider)
                guard let arr = out.featureValue(for: outputName)?.multiArrayValue else {
                    throw SRError.inference("模型输出不是张量（可能格式不同）")
                }
                guard arr.count >= 3 * tileOut * tileOut else {
                    throw SRError.inference("模型输出尺寸异常：\(arr.count)")
                }
                let op = arr.dataPointer.bindMemory(to: Float.self, capacity: arr.count)
                let os = arr.strides.map { $0.intValue }
                let shape = arr.shape.map { $0.intValue }
                // 判定通道所在轴：NCHW(shape[1]==3) 或 NHWC(shape[3]==3)
                let nchw = shape.count == 4 && shape[1] == 3
                if !nchw && !(shape.count == 4 && shape[3] == 3) {
                    throw SRError.inference("模型输出布局未知：\(shape)")
                }

                let leftEdge = ix0 == 0
                let topEdge = iy0 == 0
                let rightEdge = ix0 + tile >= w
                let bottomEdge = iy0 + tile >= h
                let ox0 = ix0 * scale
                let oy0 = iy0 * scale

                for j in 0..<tileOut {
                    let oy = oy0 + j
                    if oy >= outH { continue }
                    let tj = j / scale
                    var wy: Float = 1
                    if !topEdge { wy = min(wy, Float(tj) / Float(ov)) }
                    if !bottomEdge { wy = min(wy, Float(tile - 1 - tj) / Float(ov)) }
                    wy = max(0, min(1, wy))
                    for i in 0..<tileOut {
                        let ox = ox0 + i
                        if ox >= outW { continue }
                        let ti = i / scale
                        var wx: Float = 1
                        if !leftEdge { wx = min(wx, Float(ti) / Float(ov)) }
                        if !rightEdge { wx = min(wx, Float(tile - 1 - ti) / Float(ov)) }
                        wx = max(0, min(1, wx))
                        let wt = wx * wy
                        if wt <= 0 { continue }

                        let oi = oy * outW + ox
                        for c in 0..<3 {
                            let flat: Int
                            if nchw {
                                flat = os[1] * c + os[2] * j + os[3] * i
                            } else {
                                flat = os[1] * j + os[2] * i + os[3] * c
                            }
                            acc[oi * 3 + c] += op[flat] * wt
                        }
                        wsum[oi] += wt
                    }
                }

                count += 1
                DispatchQueue.main.async { progress(Double(count) / Double(nx * ny)) }
            }
        }

        guard let octx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8,
                                   bytesPerRow: outW * 4, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw SRError.badImage
        }
        guard let od = octx.data else { throw SRError.badImage }
        let dst = od.bindMemory(to: UInt8.self, capacity: outW * outH * 4)
        for idx in 0..<(outW * outH) {
            let wt = wsum[idx]
            let base = idx * 4
            if wt > 0 {
                dst[base] = UInt8(max(0, min(255, acc[idx * 3] / wt * 255)))
                dst[base + 1] = UInt8(max(0, min(255, acc[idx * 3 + 1] / wt * 255)))
                dst[base + 2] = UInt8(max(0, min(255, acc[idx * 3 + 2] / wt * 255)))
            } else {
                dst[base] = 0
                dst[base + 1] = 0
                dst[base + 2] = 0
            }
            dst[base + 3] = 255
        }
        guard let cgout = octx.makeImage() else { throw SRError.badImage }
        return UIImage(cgImage: cgout)
    }
}
