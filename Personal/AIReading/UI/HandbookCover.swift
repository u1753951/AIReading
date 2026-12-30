import SwiftUI

struct HandbookCover: View {
    let story: Story
    private struct Plate {
        let title: String
        let ink: Color
        let accent: Color
    }

    private static let plates: [Plate] = [
        Plate(title: "大模型", ink: Color(red: 0.01, green: 0.22, blue: 0.23), accent: Color(red: 0.38, green: 0.94, blue: 0.73)),
        Plate(title: "智能体", ink: Color(red: 0.14, green: 0.18, blue: 0.44), accent: Color(red: 0.7, green: 0.8, blue: 1)),
        Plate(title: "编程", ink: Color(red: 0.4, green: 0.17, blue: 0.09), accent: Color(red: 1, green: 0.72, blue: 0.41)),
        Plate(title: "前沿研究", ink: Color(red: 0.24, green: 0.12, blue: 0.35), accent: Color(red: 1, green: 0.65, blue: 0.86)),
        Plate(title: "机器人", ink: Color(red: 0.06, green: 0.21, blue: 0.39), accent: Color(red: 0.39, green: 0.84, blue: 1)),
        Plate(title: "影像创作", ink: Color(red: 0.39, green: 0.11, blue: 0.19), accent: Color(red: 1, green: 0.64, blue: 0.59))
    ]

    var body: some View {
        let number = min(Self.plates.count, max(1, Int(story.link.lastPathComponent) ?? 1))
        let plate = Self.plates[number - 1]
        GeometryReader { bounds in
            let scale = min(bounds.size.width, bounds.size.height)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [plate.ink, plate.ink, plate.accent.opacity(0.9)],
                               startPoint: .bottomLeading, endPoint: .topTrailing)
                Canvas { context, size in
                    context.translateBy(x: size.width * 0.73, y: size.height * 0.39)
                    context.scaleBy(x: scale, y: scale)
                    for line in 0...16 {
                        let fraction = CGFloat(line) / 16.0
                        var path = Path()
                        switch number {
                        case 1:
                            path = Path(ellipseIn: CGRect(x: -0.43, y: -0.22, width: 0.86, height: 0.44))
                                .applying(.init(rotationAngle: fraction * .pi))
                        case 2:
                            let radius = 0.1 + fraction * 0.27
                            path = Path(roundedRect: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius),
                                        cornerRadius: 0.055).applying(.init(rotationAngle: fraction * 1.3))
                        case 3:
                            let x = 0.048 * CGFloat(line) - 0.38
                            path.move(to: CGPoint(x: x, y: -0.45))
                            path.addLine(to: CGPoint(x: x - 0.165, y: -0.06))
                            path.addLine(to: CGPoint(x: x + 0.045, y: 0.11))
                            path.addLine(to: CGPoint(x: x - 0.11, y: 0.42))
                        case 4:
                            let radius = 0.1 + fraction * 0.35
                            path = Path(ellipseIn: CGRect(x: -radius * 1.14, y: -radius * 1.35,
                                                          width: radius * 2.1, height: radius * 1.6))
                                .applying(.init(rotationAngle: 0.8 - fraction * 2.5))
                        case 5:
                            let angle = fraction * .pi * 2
                            let end = CGPoint(x: 0.38 * cos(angle), y: 0.38 * sin(angle))
                            path.move(to: CGPoint(x: 0.15 * sin(angle), y: 0.15 * cos(angle)))
                            path.addLine(to: end)
                            path.addEllipse(in: CGRect(x: end.x - 0.023, y: end.y - 0.023, width: 0.046, height: 0.046))
                        default:
                            let y = fraction * 0.56 - 0.25
                            path.move(to: CGPoint(x: -0.59, y: y))
                            path.addCurve(to: CGPoint(x: 0.64, y: y - 0.22),
                                          control1: CGPoint(x: -0.2, y: y - 0.85), control2: CGPoint(x: 0.08, y: 0.8 - y))
                        }
                        context.stroke(path, with: .color(plate.accent.opacity(0.84)), lineWidth: 0.007)
                    }
                }
                VStack(alignment: .leading, spacing: scale * 0.027) {
                    Text(String(format: "VOL. %02d", number))
                        .font(.system(size: max(9, scale * 0.083), weight: .semibold, design: .monospaced))
                        .tracking(0.7).foregroundStyle(plate.accent)
                    Text(plate.title).font(.system(size: max(14, scale * 0.16), weight: .bold)).foregroundStyle(.white)
                }.padding(scale * 0.1)
            }
        }.clipped()
    }
}
