import Foundation
import CoreGraphics
import CoreVideo
import Vision

private func screamMakeCGImage(_ pixels: UnsafePointer<UInt8>, _ len: Int, _ w: Int, _ h: Int) -> CGImage? {
    let need = w * h * 4
    if w <= 0 || h <= 0 || len < need {
        return nil
    }
    let copied = Data(bytes: pixels, count: need)
    guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
          let provider = CGDataProvider(data: copied as CFData) else {
        return nil
    }
    let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    return CGImage(
        width: w,
        height: h,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: w * 4,
        space: cs,
        bitmapInfo: bitmapInfo,
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    )
}

private func screamClampUnit(_ v: Double) -> Double {
    if v < 0.0 { return 0.0 }
    if v > 1.0 { return 1.0 }
    return v
}

private func screamReadMaskSample(_ base: UnsafeRawPointer, _ fmt: OSType, _ bpr: Int, _ mx: Int, _ my: Int) -> Float {
    let row = base.advanced(by: my * bpr)
    if fmt == kCVPixelFormatType_OneComponent16Half {
        let bits = row.assumingMemoryBound(to: UInt16.self)[mx]
        return Float(Float16(bitPattern: bits))
    }
    if fmt == kCVPixelFormatType_OneComponent32Float {
        return row.assumingMemoryBound(to: Float.self)[mx]
    }
    return Float(row.assumingMemoryBound(to: UInt8.self)[mx]) / 255.0
}

private struct ScreamMaskStats {
    var any: Bool = false
    var fgCount: Int = 0
    var softCount: Int = 0
}

private func screamCopyMaskToAlpha(_ pb: CVPixelBuffer, _ dstW: Int, _ dstH: Int, _ out: UnsafeMutablePointer<UInt8>) -> ScreamMaskStats {
    var stats = ScreamMaskStats()
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(pb) else {
        return stats
    }
    let mw = CVPixelBufferGetWidth(pb)
    let mh = CVPixelBufferGetHeight(pb)
    let bpr = CVPixelBufferGetBytesPerRow(pb)
    let fmt = CVPixelBufferGetPixelFormatType(pb)
    if mw <= 0 || mh <= 0 {
        return stats
    }
    if fmt != kCVPixelFormatType_OneComponent16Half
        && fmt != kCVPixelFormatType_OneComponent32Float
        && fmt != kCVPixelFormatType_OneComponent8 {
        return stats
    }
    if mw == dstW && mh == dstH {
        for y in 0..<dstH {
            let rowDst = out.advanced(by: y * dstW)
            for x in 0..<dstW {
                var v = screamReadMaskSample(base, fmt, bpr, x, y)
                if v < 0.0 || v.isNaN { v = 0.0 }
                if v > 1.0 { v = 1.0 }
                var a = Int(v * 255.0 + 0.5)
                if a < 2 { a = 0 }
                if a > 255 { a = 255 }
                rowDst[x] = UInt8(a)
                if a > 0 { stats.any = true }
                if a >= 128 { stats.fgCount += 1 }
                if a >= 2 && a < 250 { stats.softCount += 1 }
            }
        }
        return stats
    }
    let sx = Double(mw) / Double(dstW)
    let sy = Double(mh) / Double(dstH)
    for y in 0..<dstH {
        let fy = (Double(y) + 0.5) * sy - 0.5
        let y0 = max(0, min(mh - 1, Int(floor(fy))))
        let y1 = min(mh - 1, y0 + 1)
        let wy = Float(max(0.0, min(1.0, fy - Double(y0))))
        let rowDst = out.advanced(by: y * dstW)
        for x in 0..<dstW {
            let fx = (Double(x) + 0.5) * sx - 0.5
            let x0 = max(0, min(mw - 1, Int(floor(fx))))
            let x1 = min(mw - 1, x0 + 1)
            let wx = Float(max(0.0, min(1.0, fx - Double(x0))))
            let v00 = screamReadMaskSample(base, fmt, bpr, x0, y0)
            let v10 = screamReadMaskSample(base, fmt, bpr, x1, y0)
            let v01 = screamReadMaskSample(base, fmt, bpr, x0, y1)
            let v11 = screamReadMaskSample(base, fmt, bpr, x1, y1)
            let top = v00 + (v10 - v00) * wx
            let bot = v01 + (v11 - v01) * wx
            var v = top + (bot - top) * wy
            if v < 0.0 || v.isNaN { v = 0.0 }
            if v > 1.0 { v = 1.0 }
            var a = Int(v * 255.0 + 0.5)
            if a < 2 { a = 0 }
            if a > 255 { a = 255 }
            rowDst[x] = UInt8(a)
            if a > 0 { stats.any = true }
            if a >= 128 { stats.fgCount += 1 }
            if a >= 2 && a < 250 { stats.softCount += 1 }
        }
    }
    return stats
}

@available(macOS 27.0, *)
private func screamPerformBox(
    _ handler: ImageRequestHandler,
    _ rect: NormalizedRect,
    _ w: Int,
    _ h: Int,
    _ out: UnsafeMutablePointer<UInt8>
) async throws -> ScreamMaskStats? {
    let req = GenerateIterativeSegmentationRequest(seedBox: rect)
    req.qualityLevel = .balanced
    if await req.assetStatus != .ready {
        try await req.downloadAssets()
    }
    guard let obs = try await handler.perform(req) else {
        return nil
    }
    var stats = ScreamMaskStats()
    obs.pixelBuffer.withUnsafeBuffer { cvpb in
        stats = screamCopyMaskToAlpha(cvpb, w, h, out)
    }
    return stats
}

@available(macOS 27.0, *)
private func screamUnionSalientBox(_ obs: SaliencyImageObservation?) -> NormalizedRect? {
    guard let objects = obs?.salientObjects, !objects.isEmpty else {
        return nil
    }
    var minX = 1.0
    var minY = 1.0
    var maxX = 0.0
    var maxY = 0.0
    for obj in objects {
        let r = obj.boundingBox.cgRect
        minX = min(minX, Double(r.minX))
        minY = min(minY, Double(r.minY))
        maxX = max(maxX, Double(r.maxX))
        maxY = max(maxY, Double(r.maxY))
    }
    let rw = maxX - minX
    let rh = maxY - minY
    let area = rw * rh
    if rw < 0.04 || rh < 0.04 || area < 0.015 || area > 0.80 {
        return nil
    }
    return NormalizedRect(
        x: screamClampUnit(minX),
        y: screamClampUnit(minY),
        width: min(1.0 - screamClampUnit(minX), rw),
        height: min(1.0 - screamClampUnit(minY), rh)
    )
}

private func screamAutoMaskSane(_ stats: ScreamMaskStats, _ total: Int) -> Bool {
    if !stats.any || total <= 0 {
        return false
    }
    let fgFrac = Double(stats.fgCount) / Double(total)
    let softFrac = Double(stats.softCount) / Double(total)
    return fgFrac >= 0.005 && fgFrac <= 0.82 && softFrac <= 0.22
}

@_cdecl("scream_iterseg_box_mask_rgba")
public func scream_iterseg_box_mask_rgba(
    _ pixels: UnsafePointer<UInt8>?,
    _ pixelsLen: Int,
    _ w: UInt32,
    _ h: UInt32,
    _ bx0: Double,
    _ by0: Double,
    _ bx1: Double,
    _ by1: Double,
    _ outAlpha: UnsafeMutablePointer<UInt8>?,
    _ outLen: Int
) -> Int64 {
    guard #available(macOS 27.0, *) else { return -5 }
    guard let px = pixels, let out = outAlpha, w > 0, h > 0 else { return -1 }
    let wi = Int(w)
    let hi = Int(h)
    if wi > 16384 || hi > 16384 { return -1 }
    let total = wi * hi
    if pixelsLen < total * 4 || outLen < total { return -1 }
    guard let cg = screamMakeCGImage(px, pixelsLen, wi, hi) else { return -2 }
    let dw = Double(wi)
    let dh = Double(hi)
    let nx0 = screamClampUnit(min(bx0, bx1) / dw)
    let nx1 = screamClampUnit(max(bx0, bx1) / dw)
    let ny0 = screamClampUnit(min(by0, by1) / dh)
    let ny1 = screamClampUnit(max(by0, by1) / dh)
    let rw = max(0.002, nx1 - nx0)
    let rh = max(0.002, ny1 - ny0)
    let nyBottom = screamClampUnit(1.0 - ny1)
    let rect = NormalizedRect(x: nx0, y: nyBottom, width: min(1.0 - nx0, rw), height: min(1.0 - nyBottom, rh))
    let sem = DispatchSemaphore(value: 0)
    var rc: Int64 = -3
    Task.detached(priority: .userInitiated) {
        defer { sem.signal() }
        do {
            let handler = ImageRequestHandler(cg)
            if let stats = try await screamPerformBox(handler, rect, wi, hi, out), stats.any {
                rc = Int64(total)
            } else {
                rc = -4
            }
        } catch {
            rc = -3
        }
    }
    sem.wait()
    return rc
}

@_cdecl("scream_iterseg_auto_mask_rgba")
public func scream_iterseg_auto_mask_rgba(
    _ pixels: UnsafePointer<UInt8>?,
    _ pixelsLen: Int,
    _ w: UInt32,
    _ h: UInt32,
    _ outAlpha: UnsafeMutablePointer<UInt8>?,
    _ outLen: Int
) -> Int64 {
    guard #available(macOS 27.0, *) else { return -5 }
    guard let px = pixels, let out = outAlpha, w > 0, h > 0 else { return -1 }
    let wi = Int(w)
    let hi = Int(h)
    if wi > 16384 || hi > 16384 { return -1 }
    let total = wi * hi
    if pixelsLen < total * 4 || outLen < total { return -1 }
    guard let cg = screamMakeCGImage(px, pixelsLen, wi, hi) else { return -2 }
    let sem = DispatchSemaphore(value: 0)
    var rc: Int64 = -4
    Task.detached(priority: .userInitiated) {
        defer { sem.signal() }
        do {
            let handler = ImageRequestHandler(cg)
            let objObs = try? await handler.perform(GenerateObjectnessBasedSaliencyImageRequest())
            if let objBox = screamUnionSalientBox(objObs),
               let stats = try await screamPerformBox(handler, objBox, wi, hi, out),
               screamAutoMaskSane(stats, total) {
                rc = Int64(total)
                return
            }
            let attObs = try? await handler.perform(GenerateAttentionBasedSaliencyImageRequest())
            if let attBox = screamUnionSalientBox(attObs),
               let stats = try await screamPerformBox(handler, attBox, wi, hi, out),
               screamAutoMaskSane(stats, total) {
                rc = Int64(total)
                return
            }
            rc = -4
        } catch {
            rc = -3
        }
    }
    sem.wait()
    return rc
}
