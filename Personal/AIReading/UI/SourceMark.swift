import SwiftUI

// Compact channel initials remain legible without loading remote avatars.
struct SourceMark: View {
    let source: Source
    private var monogram: (String, Color) {
        switch source {
        case .handbook: return ("拾", .jade)
        case .ifanr: return ("爱", Color(red: 0.81, green: 0.26, blue: 0.13))
        case .ithome: return ("IT", Color(red: 0.86, green: 0.13, blue: 0.19))
        case .bili: return ("B", Color(red: 0.11, green: 0.53, blue: 0.75))
        case .hands, .machines: return ("T", Color(red: 0.29, green: 0.26, blue: 0.56))
        case .openai: return ("O", Color(red: 0.09, green: 0.14, blue: 0.15))
        case .deepmind: return ("D", Color(red: 0.34, green: 0.28, blue: 0.72))
        case .google: return ("G", Color(red: 0.14, green: 0.4, blue: 0.84))
        }
    }
    var body: some View {
        Text(monogram.0)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 23, height: 23)
            .background(monogram.1, in: Circle()).accessibilityHidden(true)
    }
}
