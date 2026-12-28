import Foundation

public enum InputLanguageMode: Equatable {
    case chinese
    case english
}

public enum CandidateSource: Equatable {
    case customPhrase
    case pinyinSentence
    case pinyinPhrase
    case pinyinSingle
    case englishWord
    case handwriting
    case prediction
    case punctuation
    case rawInput
}

public struct Candidate: Equatable {
    public let text: String
    public let displayText: String
    public let consumedLength: Int
    public let source: CandidateSource
    public let score: Double
    /// Whether committing this candidate in English mode should append a trailing space.
    public let appendsTrailingSpace: Bool

    public init(
        text: String,
        displayText: String? = nil,
        consumedLength: Int,
        source: CandidateSource,
        score: Double,
        appendsTrailingSpace: Bool = false
    ) {
        self.text = text
        self.displayText = displayText ?? text
        self.consumedLength = consumedLength
        self.source = source
        self.score = score
        self.appendsTrailingSpace = appendsTrailingSpace
    }
}
