import Foundation
import UIKit
import Vision

/// 100% offline on-device handwriting recognizer powered by Apple Vision (`VNRecognizeTextRequest`).
/// Renders normalized high-contrast strokes into a compact 256x256 bitmap inside an autoreleasepool
/// to stay comfortably within the iOS Keyboard Extension memory budget.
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
                guard let cgImage = self.renderNormalizedImage(from: nonEmptyStrokes) else {
                    return []
                }
                return self.performVisionRecognition(on: cgImage, highAccuracy: highAccuracy)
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

    private func renderNormalizedImage(from strokes: [[CGPoint]]) -> CGImage? {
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

        let rawW = max(maxX - minX, 12)
        let rawH = max(maxY - minY, 12)
        let aspect = rawW / rawH

        // Wide multi-character handwriting gets a wider canvas; single character gets 256x256 square
        let canvasH: CGFloat = 256
        let canvasW: CGFloat = aspect > 1.45 ? min(512, ceil(canvasH * aspect)) : 256
        let margin: CGFloat = 34

        let drawW = canvasW - margin * 2
        let drawH = canvasH - margin * 2
        let scale = min(drawW / rawW, drawH / rawH)

        let scaledW = rawW * scale
        let scaledH = rawH * scale
        let offsetX = (canvasW - scaledW) * 0.5 - minX * scale
        let offsetY = (canvasH - scaledH) * 0.5 - minY * scale

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvasW, height: canvasH), format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setFillColor(UIColor.black.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            let strokeWidth: CGFloat = aspect > 1.6 ? 7.0 : 9.0
            cg.setLineWidth(strokeWidth)

            for stroke in strokes {
                if stroke.count == 1, let p = stroke.first {
                    let tx = p.x * scale + offsetX
                    let ty = p.y * scale + offsetY
                    cg.fillEllipse(in: CGRect(x: tx - strokeWidth * 0.5, y: ty - strokeWidth * 0.5, width: strokeWidth, height: strokeWidth))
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

    private func performVisionRecognition(on cgImage: CGImage, highAccuracy: Bool) -> [Candidate] {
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
                // Sort left-to-right for multi-character writing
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

        request.recognitionLevel = highAccuracy ? .accurate : .fast
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false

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
