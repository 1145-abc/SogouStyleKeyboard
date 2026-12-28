import UIKit

public enum KeyboardTheme {
    // Airy dark iOS frosted glass surface (matches Sogou iOS / Hamster dark screenshots)
    public static let backgroundOverlay = UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 0.22)
    public static let candidateBarBackground = UIColor.clear
    public static let separatorColor = UIColor(white: 1.0, alpha: 0.08)

    // Key caps: clean borderless translucent dark gray (no harsh outlines)
    public static let keyNormalFill = UIColor(white: 1.0, alpha: 0.23)
    public static let keyNormalHighlight = UIColor(white: 1.0, alpha: 0.42)
    public static let keyFunctionFill = UIColor(white: 1.0, alpha: 0.11)
    public static let keyFunctionHighlight = UIColor(white: 1.0, alpha: 0.28)
    // Iconic Sogou warm orange accent for Search / Send / Go / Done
    public static let keyAccentFill = UIColor(red: 0.95, green: 0.42, blue: 0.10, alpha: 0.96)
    public static let keyAccentHighlight = UIColor(red: 1.00, green: 0.52, blue: 0.20, alpha: 1.0)
    public static let keyDangerHighlight = UIColor(red: 0.88, green: 0.26, blue: 0.24, alpha: 0.85)
    public static let keyTrackpadFill = UIColor(red: 0.22, green: 0.56, blue: 0.98, alpha: 0.34)
    public static let keyInstantFlashFill = UIColor(red: 0.26, green: 0.62, blue: 1.0, alpha: 0.38)

    // Text colors
    public static let primaryText = UIColor(white: 0.97, alpha: 1.0)
    public static let secondaryHintText = UIColor(white: 0.78, alpha: 0.72)
    public static let secondaryHintActive = UIColor(red: 0.98, green: 0.62, blue: 0.28, alpha: 1.0)
    public static let mutedText = UIColor(white: 0.62, alpha: 0.85)
    public static let candidateAccent = UIColor(red: 0.98, green: 0.56, blue: 0.22, alpha: 1.0)
    public static let predictionTint = UIColor(white: 0.94, alpha: 0.92)

    // Lightweight popup preview (optional)
    public static let popupFill = UIColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 0.96)

    // Geometry
    public static let keyCornerRadius: CGFloat = 6.5
    public static let keyHorizontalGap: CGFloat = 5.0
    public static let keyVerticalGap: CGFloat = 8.5
    public static let candidateBarHeight: CGFloat = 42.0
    public static let keyboardRowsHeight: CGFloat = 216.0
    public static let totalKeyboardHeight: CGFloat = candidateBarHeight + keyboardRowsHeight
}
