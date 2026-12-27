import SwiftUI

/// Core Animation slides it, so nothing of the app runs between two values.
struct LiveGraph: View {
    struct Point: Equatable {
        let date: Date
        let value: Double
        /// What the marks write beside the lowest and highest points.
        let text: String
    }

    let field: StatsRecord.Field
    let samples: [MonitorSample]
    let seconds: Int
    var style = Style()
    /// Fits the graph's own values unless given.
    var scale: LiveGraphScale?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @Environment(\.drawsFlatSurfaces) private var isFlat
    #endif

    struct Style: Equatable {
        var lineWidth: CGFloat = 1.4
        var dot: CGFloat = 3.5
        var hasBaseline = false
        /// In place of the figure's own colours, on a ground that hides them.
        var color: Color?
        /// Dots and figures on the lowest and highest points.
        var hasMarks = false
    }

    var body: some View {
        let points = shown.compactMap { sample in
            sample.value(of: field).map { Point(date: sample.date, value: $0, text: style.hasMarks ? sample.text(of: field) : "") }
        }
        Group {
            #if DEBUG
            // A layer shows nothing in an offscreen render.
            if isFlat { flat(points) } else { graph(points) }
            #else
            graph(points)
            #endif
        }
        .accessibilityHidden(true)
    }

    /// The samples in sight and the one the line comes from: a peak that has left no longer sets the scale.
    private var shown: ArraySlice<MonitorSample> {
        guard let last = samples.last else { return [] }
        let first = samples.lastIndex { last.date.timeIntervalSince($0.date) >= Double(seconds) } ?? samples.startIndex
        return samples[first...]
    }

    private func graph(_ points: [Point]) -> some View {
        LiveGraphLayers(content: .init(points: points, field: field, seconds: Double(seconds), style: style, scale: scale, slides: !reduceMotion))
    }

    #if DEBUG
    private func flat(_ points: [Point]) -> some View {
        let end = points.last?.date ?? .now, scale = scale ?? LiveGraphScale(points.map(\.value))
        return GradientGraph(points: points.map { .init(x: 1 - end.timeIntervalSince($0.date) / Double(seconds), y: scale.height($0.value)) },
                             colors: field.colors, lineWidth: style.lineWidth, marksLast: true)
    }
    #endif
}

/// The graph's own lowest and highest values fill its height; a figure that never moves sits in the middle.
nonisolated struct LiveGraphScale: Equatable {
    let low, high: Double

    init(_ values: [Double]) {
        low = values.min() ?? 0
        high = values.max() ?? 0
    }

    init(top: Double) { (low, high) = (0, top) }

    func height(_ value: Double) -> Double { high > low ? (value - low) / (high - low) : 0.5 }
}

private struct LiveGraphLayers: NSViewRepresentable {
    let content: LiveGraphView.Content

    func makeNSView(context: Context) -> LiveGraphView { LiveGraphView() }
    func updateNSView(_ view: LiveGraphView, context: Context) { view.content = content }
}

final class LiveGraphView: NSView {
    struct Content: Equatable {
        let points: [LiveGraph.Point]
        let field: StatsRecord.Field
        let seconds: Double
        let style: LiveGraph.Style
        let scale: LiveGraphScale?
        let slides: Bool
    }

    var content: Content? {
        didSet {
            guard content != oldValue else { return }
            draw(morphing: content?.field == oldValue?.field && content?.seconds == oldValue?.seconds)
        }
    }

    private let baseline = CALayer(), graph = CALayer(), fade = CAGradientLayer()
    private let area = CAGradientLayer(), areaClip = CALayer(), areaShape = CAShapeLayer()
    private let line = CAGradientLayer(), lineMask = CALayer(), lineClip = CALayer(), lineShape = CAShapeLayer(), endDot = CAShapeLayer()
    private let labelClip = CALayer(), labels = CALayer()
    private let lowMark = Mark(), highMark = Mark()
    /// The heights on screen, from 0 to 1, which the next values start from.
    private var heights: [Date: Double] = [:]
    private var lastHeight: Double?

    private struct Mark {
        let dot = CAShapeLayer(), label = CATextLayer()
    }

    /// Longer than any wait for the next value.
    private static let horizon: TimeInterval = 120
    private static let morph: TimeInterval = 0.8
    private static let labelSize = CGSize(width: 64, height: 12)

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        layer = root
        wantsLayer = true
        for layer in [areaClip, lineClip, labelClip] { layer.masksToBounds = true }
        for layer in [areaShape, lineShape, labels, lowMark.dot, highMark.dot, endDot] as [CALayer] { layer.anchorPoint = .zero }
        lineShape.fillColor = nil
        lineShape.strokeColor = .black
        lineShape.lineCap = .round
        lineShape.lineJoin = .round
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [CGColor.clear, CGColor.black]
        areaClip.addSublayer(areaShape)
        area.mask = areaClip
        lineShape.addSublayer(lowMark.dot)
        lineShape.addSublayer(highMark.dot)
        lineClip.addSublayer(lineShape)
        lineMask.addSublayer(lineClip)
        lineMask.addSublayer(endDot)
        line.mask = lineMask
        for mark in [lowMark, highMark] {
            mark.label.fontSize = 9
            mark.label.font = NSFont.systemFont(ofSize: 9, weight: .medium)
            mark.label.alignmentMode = .center
            mark.label.bounds.size = Self.labelSize
            labels.addSublayer(mark.label)
        }
        labelClip.addSublayer(labels)
        graph.mask = fade
        for layer in [area, line, labelClip] { graph.addSublayer(layer) }
        root.addSublayer(baseline)
        root.addSublayer(graph)
    }

    required init?(coder: NSCoder) { nil }

    /// AppKit turns the layer to match: `isGeometryFlipped` set by hand is undone when the view enters its window.
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        if graph.bounds.size != bounds.size { draw(morphing: false) }
    }

    /// Core Animation forgets its animations when the view leaves its window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { draw(morphing: false) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        draw(morphing: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        draw(morphing: false)
    }

    private func draw(morphing: Bool) {
        guard let content, window != nil, bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        place(content)

        let now = Date.now, points = content.points, scale = content.scale ?? LiveGraphScale(points.map(\.value))
        graph.isHidden = points.isEmpty
        guard let last = points.last else {
            heights = [:]
            lastHeight = nil
            return
        }
        let new = points.map { scale.height($0.value) }
        let isMorphing = morphing && lastHeight != nil && content.slides
        let old = zip(points, new).map { point, height in isMorphing ? heights[point.date] ?? lastHeight ?? height : height }
        let speed = edge / content.seconds
        func path(_ heights: [Double], isArea: Bool) -> CGPath {
            let flat = zip(points, heights).map { CGPoint(x: $0.date.timeIntervalSince(now) * speed, y: y($1)) }
            return Self.path(flat, until: Self.horizon * speed, floor: isArea ? bounds.height : nil)
        }
        for (shape, isArea) in [(lineShape, false), (areaShape, true)] {
            let target = path(new, isArea: isArea)
            shape.path = target
            if isMorphing { animate(shape, "path", from: path(old, isArea: isArea), to: target) } else { shape.removeAnimation(forKey: "path") }
        }
        move(endDot, to: CGPoint(x: edge, y: y(new[new.count - 1])), from: isMorphing ? y(old[old.count - 1]) : nil)

        // The first of them must still be clear of the fading edge.
        let marked = content.style.hasMarks && scale.high > scale.low
            ? points.indices.filter { edge + points[$0].date.timeIntervalSince(now) * speed > Self.fadeWidth + 4 } : []
        for (mark, index, side) in [(lowMark, marked.min { points[$0].value < points[$1].value }, -1.0),
                                    (highMark, marked.max { points[$0].value < points[$1].value }, 1.0)] {
            guard let index, points[index].value == (side < 0 ? scale.low : scale.high) else {
                mark.dot.isHidden = true
                mark.label.isHidden = true
                continue
            }
            mark.dot.isHidden = false
            mark.label.isHidden = false
            let x = points[index].date.timeIntervalSince(now) * speed, start = isMorphing ? y(old[index]) : nil
            move(mark.dot, to: CGPoint(x: x, y: y(new[index])), from: start)
            mark.label.string = points[index].text
            // The newest value is written inside the graph, not across its edge.
            move(mark.label, to: CGPoint(x: min(x, -18), y: y(new[index]) + side * 9), from: start.map { $0 + side * 9 })
        }
        slide(by: Self.horizon * speed, isOn: content.slides)
        heights = Dictionary(zip(points.map(\.date), new)) { $1 }
        lastHeight = scale.height(last.value)
    }

    private static let fadeWidth: CGFloat = 9

    /// The end of the line, with room for its dot.
    private var edge: CGFloat { bounds.width - (content?.style.dot ?? 0) / 2 }

    private func y(_ height: Double) -> CGFloat {
        let inset = (content?.style.dot ?? 0) / 2 + 0.5
        return inset + (1 - height) * max(bounds.height - 2 * inset - (content?.style.hasBaseline == true ? 1 : 0), 0)
    }

    private func place(_ content: Content) {
        let style = content.style, scale = window?.backingScaleFactor ?? 2
        let colors = (style.color.map { [$0, $0] } ?? content.field.colors).reversed().map { NSColor($0) }
        for layer in [graph, area, areaClip, line, lineMask, labelClip, fade] as [CALayer] { layer.frame = bounds }
        lineClip.frame = CGRect(x: 0, y: 0, width: edge, height: bounds.height)
        fade.locations = [0, NSNumber(value: Double(Self.fadeWidth / bounds.width))]
        line.colors = colors.map(\.cgColor)
        area.colors = colors.enumerated().map { index, color in
            color.withAlphaComponent(0.5 - 0.42 * Double(index) / Double(max(colors.count - 1, 1))).cgColor
        }
        lineShape.lineWidth = style.lineWidth
        for dot in [endDot, lowMark.dot, highMark.dot] {
            dot.path = CGPath(ellipseIn: CGRect(x: -style.dot / 2, y: -style.dot / 2, width: style.dot, height: style.dot), transform: nil)
            dot.contentsScale = scale
        }
        for shape in [lineShape, areaShape] { shape.contentsScale = scale }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            baseline.backgroundColor = NSColor.labelColor.withAlphaComponent(0.2).cgColor
            for mark in [lowMark, highMark] {
                mark.label.foregroundColor = NSColor.labelColor.cgColor
                mark.label.contentsScale = scale
            }
        }
        baseline.isHidden = !style.hasBaseline
        baseline.frame = CGRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
    }

    private func slide(by distance: CGFloat, isOn: Bool) {
        // Each frame has the whole glass composed again: 30 a second took 7 % of a core in WindowServer, 15 takes 3, fewer gains nothing (27.3).
        let pixels = Float(distance / Self.horizon * (window?.backingScaleFactor ?? 2)), frames = min(max(pixels, 15), 30)
        for layer in [lineShape, areaShape, labels] as [CALayer] {
            layer.position = CGPoint(x: edge, y: 0)
            guard isOn else {
                layer.removeAnimation(forKey: "slide")
                continue
            }
            let animation = CABasicAnimation(keyPath: "position.x")
            animation.fromValue = edge
            animation.toValue = edge - distance
            animation.duration = Self.horizon
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: frames)
            layer.add(animation, forKey: "slide")
        }
    }

    private func move(_ layer: CALayer, to position: CGPoint, from y: CGFloat?) {
        layer.position = position
        if let y, y != position.y { animate(layer, "position.y", from: y, to: position.y) } else { layer.removeAnimation(forKey: "position.y") }
    }

    private func animate(_ layer: CALayer, _ key: String, from start: Any, to end: Any) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = start
        animation.toValue = end
        animation.duration = Self.morph
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: key)
    }

    /// Through every point, then flat; closed along `floor` for the area.
    private static func path(_ points: [CGPoint], until end: CGFloat, floor: CGFloat?) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        for (from, to) in zip(points, points.dropFirst()) {
            let middle = (from.x + to.x) / 2
            path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }
        path.addLine(to: CGPoint(x: end, y: last.y))
        if let floor {
            path.addLine(to: CGPoint(x: end, y: floor))
            path.addLine(to: CGPoint(x: first.x, y: floor))
            path.closeSubpath()
        }
        return path
    }
}
