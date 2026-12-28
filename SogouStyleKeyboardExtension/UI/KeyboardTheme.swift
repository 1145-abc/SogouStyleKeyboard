import UIKit

/// Native transparent glass palette that automatically adapts between White Glass (Light Mode)
/// and Gray Glass (Dark Mode) following the system / current host app's keyboardAppearance!
/// Uses ZERO fake background blur overlays so iOS's native Liquid Glass surface shines cleanly through.
public enum KeyboardTheme {

    /// Updated live by KeyboardViewController from `textDocumentProxy.keyboardAppearance` & `traitCollection`.
    public static var systemIsDark: Bool = true

    public static var effectiveIsDark: Bool {
        switch CustomConfigStore.shared.config.colorScheme {
        case .lightGlass:
            return false
        case .darkGlass:
            return true
        case .autoGlass, .sogouOrange:
            return systemIsDark
        }
    }

    private static var scheme: KeyboardColorScheme {
        CustomConfigStore.shared.config.colorScheme
    }

    public static var separatorColor: UIColor {
        effectiveIsDark ? UIColor(white: 1.0, alpha: 0.08) : UIColor(white: 0.0, alpha: 0.08)
    }

    // Translucent glass key caps (White Glass in light mode, Gray Glass in dark mode)
    public static var keyNormalFill: UIColor {
        effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.22)
            : UIColor(white: 1.0, alpha: 0.80)
    }

    public static var keyNormalHighlight: UIColor {
        effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.38)
            : UIColor(white: 0.86, alpha: 0.92)
    }

    public static var keyFunctionFill: UIColor {
        effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.11)
            : UIColor(red: 0.68, green: 0.71, blue: 0.76, alpha: 0.44)
    }

    public static var keyFunctionHighlight: UIColor {
        effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.26)
            : UIColor(white: 1.0, alpha: 0.82)
    }

    public static var keyAccentFill: UIColor {
        if scheme == .sogouOrange {
            return UIColor(red: 0.95, green: 0.42, blue: 0.10, alpha: 0.95)
        }
        return effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.30)
            : UIColor(white: 1.0, alpha: 0.92)
    }

    public static var keyAccentHighlight: UIColor {
        if scheme == .sogouOrange {
            return UIColor(red: 1.00, green: 0.52, blue: 0.20, alpha: 1.0)
        }
        return effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.44)
            : UIColor(white: 0.88, alpha: 0.96)
    }

    public static var keyAccentTextColor: UIColor {
        if scheme == .sogouOrange { return .white }
        return effectiveIsDark ? .white : UIColor(white: 0.10, alpha: 1.0)
    }

    public static let keyDangerHighlight = UIColor(red: 0.86, green: 0.25, blue: 0.24, alpha: 0.84)
    public static var keyTrackpadFill: UIColor {
        effectiveIsDark ? UIColor(white: 1.0, alpha: 0.28) : UIColor(white: 0.0, alpha: 0.12)
    }

    // Crisp foreground text colors adapting to light / dark glass
    public static var primaryText: UIColor {
        effectiveIsDark ? UIColor(white: 0.97, alpha: 1.0) : UIColor(white: 0.08, alpha: 1.0)
    }

    public static var secondaryHintText: UIColor {
        effectiveIsDark ? UIColor(white: 0.78, alpha: 0.70) : UIColor(white: 0.35, alpha: 0.78)
    }

    public static var secondaryHintActive: UIColor {
        if scheme == .sogouOrange {
            return UIColor(red: 0.98, green: 0.52, blue: 0.18, alpha: 1.0)
        }
        return primaryText
    }

    public static var mutedText: UIColor {
        effectiveIsDark ? UIColor(white: 0.62, alpha: 0.85) : UIColor(white: 0.42, alpha: 0.85)
    }

    public static var candidateAccent: UIColor {
        if scheme == .sogouOrange {
            return UIColor(red: 0.96, green: 0.48, blue: 0.16, alpha: 1.0)
        }
        return effectiveIsDark ? .white : UIColor(white: 0.05, alpha: 1.0)
    }

    public static var predictionTint: UIColor {
        effectiveIsDark ? UIColor(white: 0.92, alpha: 0.88) : UIColor(white: 0.16, alpha: 0.88)
    }

    public static var calloutFill: UIColor {
        effectiveIsDark
            ? UIColor(red: 0.34, green: 0.35, blue: 0.38, alpha: 0.96)
            : UIColor(white: 0.99, alpha: 0.97)
    }

    public static var calloutText: UIColor {
        effectiveIsDark ? .white : UIColor(white: 0.08, alpha: 1.0)
    }

    public static var calloutBorder: UIColor {
        effectiveIsDark ? UIColor(white: 1.0, alpha: 0.12) : UIColor(white: 0.0, alpha: 0.08)
    }

    public static var popupCardFill: UIColor {
        effectiveIsDark
            ? UIColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 0.96)
            : UIColor(white: 0.98, alpha: 0.97)
    }

    public static var popupCardHighlightFill: UIColor {
        if scheme == .sogouOrange {
            return UIColor(red: 0.95, green: 0.42, blue: 0.10, alpha: 0.92)
        }
        return effectiveIsDark ? UIColor(white: 1.0, alpha: 0.24) : UIColor(white: 0.0, alpha: 0.12)
    }

    public static var popupCardSelectedText: UIColor {
        if scheme == .sogouOrange { return .white }
        return effectiveIsDark ? .white : UIColor(white: 0.06, alpha: 1.0)
    }

    public static var panelOverlaySurface: UIColor {
        effectiveIsDark
            ? UIColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 0.84)
            : UIColor(white: 0.95, alpha: 0.88)
    }

    public static var drawerTileFill: UIColor {
        effectiveIsDark ? UIColor(white: 1.0, alpha: 0.10) : UIColor(white: 1.0, alpha: 0.72)
    }

    public static var keyShadowOpacity: Float {
        effectiveIsDark ? 0.14 : 0.10
    }

    public static var keyRimColor: UIColor {
        effectiveIsDark ? UIColor(white: 1.0, alpha: 0.10) : UIColor(white: 0.0, alpha: 0.08)
    }

    /// Visually invisible 1.5% alpha backing so iOS 26/27 Liquid Glass remote CALayerHost
    /// ALWAYS routes 100% of touches (gaps, lower key edges, candidate bar) to our keyboard
    /// instead of passing alpha==0 pixels through to Spotlight/host app behind the keyboard!
    public static var touchCaptureClear: UIColor {
        effectiveIsDark ? UIColor(white: 0.0, alpha: 0.015) : UIColor(white: 1.0, alpha: 0.015)
    }

    public static let keyCornerRadius: CGFloat = 7.5
    public static let keyHorizontalGap: CGFloat = 5.0
    public static let keyVerticalGap: CGFloat = 9.0
    public static var candidateBarHeight: CGFloat {
        max(38.0, min(54.0, CustomConfigStore.shared.config.candidateBarHeight))
    }
    public static let keyboardRowsHeight: CGFloat = 218.0
}
