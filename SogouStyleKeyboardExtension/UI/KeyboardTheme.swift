import UIKit

public enum KeyboardTheme {
    private static var scheme: KeyboardColorScheme {
        CustomConfigStore.shared.config.colorScheme
    }

    public static var backgroundOverlay: UIColor {
        let cfg = CustomConfigStore.shared.config
        let baseAlpha = CGFloat(max(0.08, min(0.75, cfg.glassDarkness)))
        switch scheme {
        case .pureDark:
            return UIColor(red: 0.03, green: 0.03, blue: 0.04, alpha: max(baseAlpha, 0.58))
        default:
            return UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: baseAlpha)
        }
    }

    public static let candidateBarBackground = UIColor.clear
    public static let separatorColor = UIColor(white: 1.0, alpha: 0.08)

    public static var keyNormalFill: UIColor {
        switch scheme {
        case .pureDark:
            return UIColor(white: 1.0, alpha: 0.16)
        case .allGray:
            return UIColor(white: 1.0, alpha: 0.22)
        default:
            return UIColor(white: 1.0, alpha: 0.23)
        }
    }

    public static var keyNormalHighlight: UIColor {
        UIColor(white: 1.0, alpha: 0.38)
    }

    public static var keyFunctionFill: UIColor {
        switch scheme {
        case .pureDark:
            return UIColor(white: 1.0, alpha: 0.08)
        default:
            return UIColor(white: 1.0, alpha: 0.11)
        }
    }

    public static var keyFunctionHighlight: UIColor {
        UIColor(white: 1.0, alpha: 0.26)
    }

    public static var keyAccentFill: UIColor {
        switch scheme {
        case .allGray:
            return UIColor(white: 1.0, alpha: 0.32)
        case .sogouOrange:
            return UIColor(red: 0.95, green: 0.42, blue: 0.10, alpha: 0.96)
        case .pureDark:
            return UIColor(white: 1.0, alpha: 0.24)
        case .iosBlue:
            return UIColor(red: 0.12, green: 0.48, blue: 0.96, alpha: 0.94)
        }
    }

    public static var keyAccentHighlight: UIColor {
        switch scheme {
        case .allGray, .pureDark:
            return UIColor(white: 1.0, alpha: 0.46)
        case .sogouOrange:
            return UIColor(red: 1.00, green: 0.52, blue: 0.20, alpha: 1.0)
        case .iosBlue:
            return UIColor(red: 0.24, green: 0.58, blue: 1.0, alpha: 1.0)
        }
    }

    public static let keyDangerHighlight = UIColor(red: 0.85, green: 0.25, blue: 0.24, alpha: 0.82)
    public static let keyTrackpadFill = UIColor(white: 1.0, alpha: 0.28)
    public static let keyInstantFlashFill = UIColor(white: 1.0, alpha: 0.36)

    public static let primaryText = UIColor(white: 0.97, alpha: 1.0)
    public static let secondaryHintText = UIColor(white: 0.78, alpha: 0.70)
    public static var secondaryHintActive: UIColor {
        switch scheme {
        case .allGray, .pureDark:
            return .white
        case .sogouOrange:
            return UIColor(red: 0.98, green: 0.62, blue: 0.28, alpha: 1.0)
        case .iosBlue:
            return UIColor(red: 0.44, green: 0.78, blue: 1.0, alpha: 1.0)
        }
    }
    public static let mutedText = UIColor(white: 0.62, alpha: 0.85)

    public static var candidateAccent: UIColor {
        switch scheme {
        case .allGray, .pureDark:
            return .white
        case .sogouOrange:
            return UIColor(red: 0.98, green: 0.56, blue: 0.22, alpha: 1.0)
        case .iosBlue:
            return UIColor(red: 0.40, green: 0.76, blue: 1.0, alpha: 1.0)
        }
    }
    public static let predictionTint = UIColor(white: 0.93, alpha: 0.90)

    public static let popupCardFill = UIColor(red: 0.20, green: 0.21, blue: 0.24, alpha: 0.97)
    public static var popupCardHighlightFill: UIColor {
        switch scheme {
        case .allGray, .pureDark:
            return UIColor(white: 1.0, alpha: 0.24)
        case .sogouOrange:
            return UIColor(red: 0.95, green: 0.42, blue: 0.10, alpha: 0.92)
        case .iosBlue:
            return UIColor(red: 0.14, green: 0.50, blue: 0.96, alpha: 0.92)
        }
    }

    public static let keyCornerRadius: CGFloat = 6.5
    public static let keyHorizontalGap: CGFloat = 5.0
    public static let keyVerticalGap: CGFloat = 8.5
    public static var candidateBarHeight: CGFloat {
        max(38.0, min(56.0, CustomConfigStore.shared.config.candidateBarHeight))
    }
    public static let keyboardRowsHeight: CGFloat = 216.0
}
