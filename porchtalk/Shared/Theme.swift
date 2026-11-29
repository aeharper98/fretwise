import SwiftUI
import UIKit

/// Porch colours: warm paper, dark ink, amber accents, with darker versions for dark mode.
enum Theme {
    static let paper = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.13, green: 0.11, blue: 0.09, alpha: 1)
        : UIColor(red: 0.98, green: 0.95, blue: 0.89, alpha: 1) })
    static let card = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.19, green: 0.16, blue: 0.13, alpha: 1)
        : UIColor(red: 1.0, green: 0.99, blue: 0.96, alpha: 1) })
    static let ink = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.96, green: 0.92, blue: 0.85, alpha: 1)
        : UIColor(red: 0.23, green: 0.16, blue: 0.10, alpha: 1) })
    static let muted = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.78, green: 0.71, blue: 0.62, alpha: 1)
        : UIColor(red: 0.45, green: 0.37, blue: 0.29, alpha: 1) })
    static let amber = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.95, green: 0.67, blue: 0.33, alpha: 1)
        : UIColor(red: 0.72, green: 0.40, blue: 0.11, alpha: 1) })
}
