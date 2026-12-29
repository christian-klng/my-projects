import Core
import SwiftUI

/// The plant of a project in a pot of the project's color.
struct PlantView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plant: Plant
    let color: Color
    let height: CGFloat

    var body: some View {
        PlantDrawing(stage: Double(plant.stage), color: color)
            .frame(width: Self.width(forHeight: height), height: height)
            .animation(reduceMotion ? nil : .spring(duration: 1, bounce: 0.4), value: plant.stage)
            .accessibilityElement()
            .accessibilityLabel("Plant, size \(plant.stage + 1) of \(Plant.lastStage + 1)")
            .accessibilityValue(help)
            .help(help)
    }

    static func width(forHeight height: CGFloat) -> CGFloat { height * 0.85 }

    private var help: String { "\(plant.completedThisWeek) done this week" }
}

/// Draws any size between the stages, so that growing can be animated.
///
/// Every stage makes the stem longer and adds a leaf. The last three add a flower each. All
/// measures are for a picture of 102 by 120 points.
private struct PlantDrawing: View, Animatable {
    var stage: Double
    let color: Color

    var animatableData: Double {
        get { stage }
        set { stage = newValue }
    }

    private static let ground = CGPoint(x: 51, y: 94)
    private static let growth = 6.0
    private static let firstFlowerStage = 9.0

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 102, y: size.height / 120)
            let stage = max(stage, 0)
            let length = 14 + stage * Self.growth

            context.stroke(stem(to: length), with: .color(.plantStem), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

            // The two leaves at the tip are there from the start.
            let tip = point(at: length)
            let tipScale = 0.55 + min(stage, 6) * 0.05
            drawLeaf(in: context, at: tip, angle: -40, scale: tipScale)
            drawLeaf(in: context, at: tip, angle: -140, scale: tipScale)

            for index in 0..<Plant.lastStage where stage > Double(index) {
                let age = stage - Double(index)
                let scale = min(age, 1) * (0.5 + min(age, 8) * 0.075)
                drawLeaf(
                    in: context, at: point(at: 10 + Double(index) * Self.growth),
                    angle: index.isMultiple(of: 2) ? -28 : -152, scale: scale
                )
            }

            let flowers = [(length + 2, 0.0), (length * 0.72, 17.0), (length * 0.52, -19.0)]
            for (index, flower) in flowers.enumerated() {
                let scale = min(max(stage - Self.firstFlowerStage + 1 - Double(index), 0), 1)
                guard scale > 0 else { continue }
                let start = point(at: min(flower.0, length))
                let center = CGPoint(x: start.x + flower.1 * scale, y: start.y - (flower.1 == 0 ? 2 : 9 * scale))
                var stalk = Path()
                stalk.move(to: start)
                stalk.addLine(to: center)
                context.stroke(stalk, with: .color(.plantStem), lineWidth: 2)
                drawFlower(in: context, at: center, radius: (index == 0 ? 10 : 7.5) * scale)
            }

            drawPot(in: context)
        }
    }

    /// A point on the slightly curved stem.
    private func point(at length: Double) -> CGPoint {
        CGPoint(x: Self.ground.x + sin(length / 14) * 2.2, y: Self.ground.y - length)
    }

    private func stem(to length: Double) -> Path {
        var path = Path()
        path.move(to: Self.ground)
        for step in stride(from: 2.0, to: length, by: 2) { path.addLine(to: point(at: step)) }
        path.addLine(to: point(at: length))
        return path
    }

    private func drawLeaf(in context: GraphicsContext, at base: CGPoint, angle: Double, scale: Double) {
        var context = context
        context.translateBy(x: base.x, y: base.y)
        context.rotate(by: .degrees(angle))
        context.scaleBy(x: scale, y: scale)
        var leaf = Path()
        leaf.move(to: .zero)
        leaf.addQuadCurve(to: CGPoint(x: 34, y: 0), control: CGPoint(x: 14, y: -11))
        leaf.addQuadCurve(to: .zero, control: CGPoint(x: 14, y: 9))
        context.fill(leaf, with: .linearGradient(
            Gradient(colors: [.plantLeafDark, .plantLeaf]), startPoint: .zero, endPoint: CGPoint(x: 34, y: 0)
        ))
    }

    private func drawFlower(in context: GraphicsContext, at center: CGPoint, radius: Double) {
        for petal in 0..<5 {
            let angle = Double(petal) / 5 * 2 * .pi - .pi / 2
            let middle = CGPoint(x: center.x + cos(angle) * radius * 0.6, y: center.y + sin(angle) * radius * 0.6)
            context.fill(circle(middle, radius * 0.52), with: .color(.plantPetal))
        }
        context.fill(circle(center, radius * 0.38), with: .color(.yellow))
    }

    private func circle(_ center: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func drawPot(in context: GraphicsContext) {
        var body = Path()
        body.move(to: CGPoint(x: 33, y: 96))
        body.addLine(to: CGPoint(x: 69, y: 96))
        body.addLine(to: CGPoint(x: 65, y: 115))
        body.addQuadCurve(to: CGPoint(x: 61, y: 118), control: CGPoint(x: 64.5, y: 118))
        body.addLine(to: CGPoint(x: 41, y: 118))
        body.addQuadCurve(to: CGPoint(x: 37, y: 115), control: CGPoint(x: 37.5, y: 118))
        body.closeSubpath()
        context.fill(body, with: .color(color.mix(with: .black, by: 0.12)))
        context.fill(
            Path(roundedRect: CGRect(x: 30, y: 91, width: 42, height: 8), cornerRadius: 3), with: .color(color)
        )
    }
}

private extension Color {
    static let plantStem = Color(red: 0.30, green: 0.58, blue: 0.30)
    static let plantLeaf = Color(red: 0.42, green: 0.78, blue: 0.40)
    static let plantLeafDark = Color(red: 0.24, green: 0.60, blue: 0.32)
    static let plantPetal = Color(red: 1.0, green: 0.62, blue: 0.74)
}
