import SwiftUI

// Compact channel initials remain legible without loading remote avatars.
struct SourceMark: View {
    let source: Source
    private var monogram: (String, Color) {
        switch source {
        case .column: return ("文", .jade)
        case .workshop: return ("课", .jade)
        case .handbook: return ("拾", .jade)
        case .papers: return ("C", Color(red: 0.08, green: 0.34, blue: 0.61))
        case .aiTalks, .mlTalks: return ("D", Color(red: 0.29, green: 0.26, blue: 0.56))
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
