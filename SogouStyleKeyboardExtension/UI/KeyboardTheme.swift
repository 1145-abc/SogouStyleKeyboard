import UIKit

public enum KeyboardTheme {
    // Dark frosted glass surface
    public static let backgroundOverlay = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 0.72)
    public static let candidateBarBackground = UIColor(white: 1.0, alpha: 0.04)
    public static let separatorColor = UIColor(white: 1.0, alpha: 0.10)

    // Key caps
    public static let keyNormalFill = UIColor(white: 1.0, alpha: 0.17)
    public static let keyNormalHighlight = UIColor(white: 1.0, alpha: 0.34)
    public static let keyFunctionFill = UIColor(white: 1.0, alpha: 0.09)
    public static let keyFunctionHighlight = UIColor(white: 1.0, alpha: 0.24)
    public static let keyAccentFill = UIColor(red: 0.15, green: 0.50, blue: 0.96, alpha: 0.88)
    public static let keyAccentHighlight = UIColor(red: 0.25, green: 0.60, blue: 1.00, alpha: 0.96)
    public static let keyDangerHighlight = UIColor(red: 0.90, green: 0.28, blue: 0.26, alpha: 0.78)
    public static let keyActiveBorder = UIColor(white: 1.0, alpha: 0.15)
    public static let keyTrackpadFill = UIColor(red: 0.18, green: 0.52, blue: 0.95, alpha: 0.35)

    // Text colors
    public static let primaryText = UIColor(white: 0.97, alpha: 1.0)
    public static let secondaryHintText = UIColor(white: 0.70, alpha: 0.90)
    public static let secondaryHintActive = UIColor(red: 0.45, green: 0.82, blue: 1.0, alpha: 1.0)
    public static let mutedText = UIColor(white: 0.56, alpha: 0.85)
    public static let candidateAccent = UIColor(red: 0.46, green: 0.80, blue: 1.0, alpha: 1.0)
    public static let predictionTint = UIColor(white: 0.92, alpha: 0.92)

    // Popup preview
    public static let popupFill = UIColor(red: 0.18, green: 0.20, blue: 0.25, alpha: 0.96)
    public static let popupBorder = UIColor(white: 1.0, alpha: 0.22)

    // Geometry
    public static let keyCornerRadius: CGFloat = 7.0
    public static let keyHorizontalGap: CGFloat = 4.5
    public static let keyVerticalGap: CGFloat = 7.5
    public static let candidateBarHeight: CGFloat = 44.0
    public static let keyboardRowsHeight: CGFloat = 216.0
    public static let totalKeyboardHeight: CGFloat = candidateBarHeight + keyboardRowsHeight
}
