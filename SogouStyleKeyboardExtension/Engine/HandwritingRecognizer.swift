import Foundation
import UIKit
import Vision

/// 100% offline on-device handwriting recognizer powered by Apple Vision (`VNRecognizeTextRequest`).
/// Renders strokes onto a properly padded wide white page (440x220) so Vision's text-line detector
/// reliably locks onto single handwritten Chinese characters as well as multi-character words.
public final class HandwritingRecognizer {
    private let queue = DispatchQueue(label: "com.custom.SogouStyleKB.handwriting", qos: .userInitiated)
    private let stateLock = NSLock()
    private var generation: Int = 0

    public init() {}

    public func cancelPending() {
        stateLock.lock()
        generation += 1
        stateLock.unlock()
    }

    public func recognize(
        strokes: [[CGPoint]],
        highAccuracy: Bool,
        completion: @escaping ([Candidate]) -> Void
    ) {
        let nonEmptyStrokes = strokes.filter { !$0.isEmpty }
        guard !nonEmptyStrokes.isEmpty else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        stateLock.lock()
        generation += 1
        let currentGen = generation
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self = self else { return }
            let results: [Candidate] = autoreleasepool {
                guard let cgImage = self.renderNormalizedPageImage(from: nonEmptyStrokes) else {
                    return []
                }
                var list = self.runVisionPass(on: cgImage, highAccuracy: highAccuracy, languageCorrection: false)
                if list.isEmpty {
                    list = self.runVisionPass(on: cgImage, highAccuracy: true, languageCorrection: true)
                }
                return list
            }

            self.stateLock.lock()
            let stillCurrent = (self.generation == currentGen)
            self.stateLock.unlock()
            guard stillCurrent else { return }

            DispatchQueue.main.async {
                completion(results)
            }
        }
    }

    /// Renders strokes inside a realistic padded page (440x220) with ~40% glyph height so
    /// Apple Vision's text line detector reliably detects single Chinese glyphs!
    private func renderNormalizedPageImage(from strokes: [[CGPoint]]) -> CGImage? {
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for stroke in strokes {
            for pt in stroke {
                if pt.x < minX { minX = pt.x }
                if pt.y < minY { minY = pt.y }
                if pt.x > maxX { maxX = pt.x }
                if pt.y > maxY { maxY = pt.y }
            }
        }

        let rawW = max(maxX - minX, 16)
        let rawH = max(maxY - minY, 16)
        let aspect = rawW / rawH

        let pageH: CGFloat = 220
        let pageW: CGFloat = aspect > 1.8 ? min(640, ceil(pageH * aspect * 1.4)) : 440
        let targetGlyphH: CGFloat = 104
        let maxGlyphW: CGFloat = pageW - 140
        let scale = min(maxGlyphW / rawW, targetGlyphH / rawH)

        let scaledW = rawW * scale
        let scaledH = rawH * scale
        let offsetX = (pageW - scaledW) * 0.5 - minX * scale
        let offsetY = (pageH - scaledH) * 0.5 - minY * scale

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: pageW, height: pageH), format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: pageW, height: pageH))

            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setFillColor(UIColor.black.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            let lineW: CGFloat = 5.5
            cg.setLineWidth(lineW)

            for stroke in strokes {
                if stroke.count == 1, let p = stroke.first {
                    let tx = p.x * scale + offsetX
                    let ty = p.y * scale + offsetY
                    cg.fillEllipse(in: CGRect(x: tx - lineW * 0.5, y: ty - lineW * 0.5, width: lineW, height: lineW))
                    continue
                }
                cg.beginPath()
                for (idx, pt) in stroke.enumerated() {
                    let tx = pt.x * scale + offsetX
                    let ty = pt.y * scale + offsetY
                    if idx == 0 {
                        cg.move(to: CGPoint(x: tx, y: ty))
                    } else {
                        cg.addLine(to: CGPoint(x: tx, y: ty))
                    }
                }
                cg.strokePath()
            }
        }
        return image.cgImage
    }

    private func runVisionPass(on cgImage: CGImage, highAccuracy: Bool, languageCorrection: Bool) -> [Candidate] {
        var recognizedStrings: [(text: String, confidence: Float)] = []

        let request = VNRecognizeTextRequest { req, _ in
            guard let observations = req.results as? [VNRecognizedTextObservation] else { return }
            if observations.count == 1, let firstObs = observations.first {
                for top in firstObs.topCandidates(10) {
                    let cleaned = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleaned.isEmpty {
                        recognizedStrings.append((cleaned, top.confidence))
                    }
                }
            } else if observations.count > 1 {
                let ordered = observations.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                let joined = ordered.compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }.joined()
                if !joined.isEmpty {
                    recognizedStrings.append((joined, 0.95))
                }
                for obs in ordered {
                    for top in obs.topCandidates(4) {
                        let cleaned = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            recognizedStrings.append((cleaned, top.confidence * 0.85))
                        }
                    }
                }
            }
        }

        if #available(iOS 16.0, *) {
            request.revision = VNRecognizeTextRequestRevision3
        }
        request.recognitionLevel = highAccuracy ? .accurate : .fast
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = languageCorrection
        request.minimumTextHeight = 0.08

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])

        var seen = Set<String>()
        var candidates: [Candidate] = []
        for (idx, item) in recognizedStrings.enumerated() {
            if seen.insert(item.text).inserted {
                let score = Double(item.confidence) * 10000.0 - Double(idx * 120)
                candidates.append(Candidate(
                    text: item.text,
                    consumedLength: 0,
                    source: .handwriting,
                    score: score
                ))
            }
        }
        return candidates
    }
}
