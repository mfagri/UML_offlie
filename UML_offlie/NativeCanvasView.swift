//
//  NativeCanvasView.swift
//  UML_offlie
//
//  Created on October 14, 2025.
//

import SwiftUI

struct NativeCanvasView: View {
    var elements: [ExcalidrawElement]
    
    // ── Animation state ──────────────────────────────
    /// How many elements are currently visible (increases one-by-one via timer)
    @State private var visibleCount: Int = 0
    /// Per-element opacity (0…1) for smooth fade-in
    @State private var elementOpacities: [Double] = []
    /// Whether the staggered reveal is in progress
    @State private var isAnimating: Bool = false
    
    // ── Pan / Zoom ───────────────────────────────────
    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastDragOffset: CGSize = .zero
    
    // Theme Configuration
    struct Theme {
        static let background = Color(hex: "f8fafc") // slate-50
        static let stroke = Color(hex: "334155") // slate-700
        static let weirdFill = Color(hex: "f1f5f9") // slate-100
        static let primaryFill = Color(hex: "dbeafe") // blue-100
        static let warningFill = Color(hex: "fef9c3") // yellow-100
        static let errorFill = Color(hex: "fee2e2") // red-100
        static let successFill = Color(hex: "dcfce7") // green-100
    }
    
    // SwiftUI-native timer publisher for staggered reveal
    private let revealTick = Timer.publish(every: 0.12, on: .main, in: .common).autoconnect()
    
    var body: some View {
        GeometryReader { geometry in
            // The Drawing Canvas
            Canvas { context, size in
                // Apply Zoom/Pan transformations
                context.translateBy(x: size.width / 2 + offset.width, y: size.height / 2 + offset.height)
                context.scaleBy(x: scale, y: scale)
                
                // Draw grid only for the visible viewport
                let gridSize: CGFloat = 40
                let gridColor = Color.gray.opacity(0.15)
                
                let visibleWidth = size.width / scale
                let visibleHeight = size.height / scale
                let centerX = -(size.width / 2 + offset.width) / scale
                let centerY = -(size.height / 2 + offset.height) / scale
                let margin: CGFloat = gridSize * 2
                let minX = centerX - visibleWidth / 2 - margin
                let maxX = centerX + visibleWidth / 2 + margin
                let minY = centerY - visibleHeight / 2 - margin
                let maxY = centerY + visibleHeight / 2 + margin
                
                let startX = (minX / gridSize).rounded(.down) * gridSize
                let endX   = (maxX / gridSize).rounded(.up)   * gridSize
                let startY = (minY / gridSize).rounded(.down) * gridSize
                let endY   = (maxY / gridSize).rounded(.up)   * gridSize
                
                var gridPath = Path()
                for i in stride(from: startX, through: endX, by: gridSize) {
                    gridPath.move(to: CGPoint(x: i, y: startY))
                    gridPath.addLine(to: CGPoint(x: i, y: endY))
                }
                for i in stride(from: startY, through: endY, by: gridSize) {
                    gridPath.move(to: CGPoint(x: startX, y: i))
                    gridPath.addLine(to: CGPoint(x: endX, y: i))
                }
                context.stroke(gridPath, with: .color(gridColor), lineWidth: 1 / scale)
                
                // ── Draw elements with per-element staggered opacity ──
                for (index, element) in elements.enumerated() {
                    // Only draw elements that have been revealed
                    guard index < visibleCount else { break }
                    let opacity = index < elementOpacities.count ? elementOpacities[index] : 0.0
                    guard opacity > 0 else { continue }
                    
                    // Apply per-element opacity
                    var ctx = context
                    ctx.opacity = opacity
                    drawElement(context: ctx, element: element, index: index)
                }
            }
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = CGSize(width: lastDragOffset.width + value.translation.width,
                                      height: lastDragOffset.height + value.translation.height)
                    }
                    .onEnded { _ in
                        lastDragOffset = offset
                    }
            )
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        scale = max(0.1, min(5.0, value))
                    }
            )
            .ignoresSafeArea()
            .onAppear {
                beginReveal(viewSize: geometry.size)
            }
            .onChange(of: elements.count) { newCount in
                // Only re-trigger if elements actually changed count
                if newCount > 0 {
                    beginReveal(viewSize: geometry.size)
                }
            }
            .onReceive(revealTick) { _ in
                guard isAnimating, visibleCount < elements.count else {
                    if visibleCount >= elements.count { isAnimating = false }
                    return
                }
                let idx = visibleCount
                visibleCount = idx + 1
                withAnimation(.easeOut(duration: 0.35)) {
                    if idx < elementOpacities.count {
                        elementOpacities[idx] = 1.0
                    }
                }
            }
        }
    }
    
    // ──────────────────────────────────────────
    // MARK: - Auto-Center on Diagram
    // ──────────────────────────────────────────
    
    /// Centers the viewport on the bounding box of all elements.
    private func centerOnDiagram(viewSize: CGSize) {
        guard !elements.isEmpty else { return }
        
        // Calculate bounding box of all non-arrow elements (nodes only for accurate centering)
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        
        let nodeElements = elements.filter { ["rectangle", "diamond"].contains($0.type) }
        let targets = nodeElements.isEmpty ? elements : nodeElements
        
        for el in targets {
            let ex = el.x ?? 0
            let ey = el.y ?? 0
            let ew = el.width ?? 100
            let eh = el.height ?? 60
            
            minX = min(minX, ex)
            minY = min(minY, ey)
            maxX = max(maxX, ex + ew)
            maxY = max(maxY, ey + eh)
        }
        
        let diagramWidth = maxX - minX
        let diagramHeight = maxY - minY
        let centerX = minX + diagramWidth / 2
        let centerY = minY + diagramHeight / 2
        
        // Fit diagram in view with some padding
        let paddingFactor = 0.85
        let scaleX = (viewSize.width * paddingFactor) / max(1, diagramWidth)
        let scaleY = (viewSize.height * paddingFactor) / max(1, diagramHeight)
        let fitScale = min(scaleX, scaleY, 1.5) // don't zoom in more than 1.5×
        
        withAnimation(.easeOut(duration: 0.4)) {
            scale = max(0.15, fitScale)
            // The Canvas translates by (viewSize.width/2, viewSize.height/2),
            // so we negate diagram center in scaled coordinates.
            offset = CGSize(
                width: -centerX * scale,
                height: -centerY * scale
            )
            lastDragOffset = offset
        }
    }
    
    // ──────────────────────────────────────────
    // MARK: - Reveal Animation
    // ──────────────────────────────────────────
    
    /// Resets animation state and begins staggered reveal.
    private func beginReveal(viewSize: CGSize) {
        // Guard: don't center if geometry isn't laid out yet
        guard viewSize.width > 50, viewSize.height > 50 else { return }
        
        centerOnDiagram(viewSize: viewSize)
        visibleCount = 0
        elementOpacities = Array(repeating: 0.0, count: elements.count)
        isAnimating = !elements.isEmpty
        
        // Visibility watchdog: if staggered reveal takes too long or fails,
        // force all elements visible after 2 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if !elements.isEmpty && visibleCount < elements.count {
                visibleCount = elements.count
                elementOpacities = Array(repeating: 1.0, count: elements.count)
                isAnimating = false
            }
        }
    }
    
    private func drawElement(context: GraphicsContext, element: ExcalidrawElement, index: Int) {
        let x = element.x ?? 0
        let y = element.y ?? 0
        let w = element.width ?? 100
        let h = element.height ?? 50
        
        // Use Theme colors if defaults are boring (black/transparent)
        // But respect LLM choices if specific
        let rawStroke = element.strokeColor ?? "#000000"
        let rawFill = element.backgroundColor ?? "transparent"
        
        let strokeColor = (rawStroke == "#000000" || rawStroke == "transparent") ? Theme.stroke : Color(hex: rawStroke)
        
        // Smart Default Fills based on Type if transparent
        var fillColor = (rawFill == "transparent") ? .clear : Color(hex: rawFill)
        if fillColor == .clear {
            switch element.type {
            case "rectangle": fillColor = Theme.weirdFill
            case "diamond": fillColor = Theme.warningFill
            default: break
            }
        }
        
        // Setup Stroke Style
        var style = StrokeStyle(lineWidth: CGFloat(element.strokeWidth ?? 2), lineCap: .round, lineJoin: .round)
        if let s = element.strokeStyle, s == "dashed" {
            style.dash = [5, 5]
        }
        
        // Shadow for depth
        let shadowColor = Color.black.opacity(0.1)
        let shadowOffset = CGSize(width: 4, height: 4)
        
        switch element.type {
        case "rectangle":
            let rect = CGRect(x: x, y: y, width: w, height: h)
            let path = Path(roundedRect: rect, cornerRadius: 8) // Softer corners
            
            // Draw Shadow
            context.fill(path, with: .color(shadowColor))
            // Draw Fill
            if fillColor != .clear {
                context.fill(path, with: .color(fillColor))
            }
            // Draw Stroke
            context.stroke(path, with: .color(strokeColor), style: style)
            
            drawLabel(context: context, element: element, rect: rect)
            
        case "diamond":
            var path = Path()
            path.move(to: CGPoint(x: x + w / 2, y: y))           // Top
            path.addLine(to: CGPoint(x: x + w, y: y + h / 2))    // Right
            path.addLine(to: CGPoint(x: x + w / 2, y: y + h))    // Bottom
            path.addLine(to: CGPoint(x: x, y: y + h / 2))        // Left
            path.closeSubpath()
            
            context.fill(path, with: .color(shadowColor))
            if fillColor != .clear {
                context.fill(path, with: .color(fillColor))
            }
            context.stroke(path, with: .color(strokeColor), style: style)
            
            let rect = CGRect(x: x, y: y, width: w, height: h)
            drawLabel(context: context, element: element, rect: rect)
            
        case "arrow":
            // Arrow logic (remains mostly same, just styled)
            if let points = element.points, points.count >= 2 {
                var path = Path()
                let start = CGPoint(x: x + points[0][0], y: y + points[0][1])
                path.move(to: start)
                
                for i in 1..<points.count {
                    let pt = CGPoint(x: x + points[i][0], y: y + points[i][1])
                    // Use curves for smoother lines? For now stick to straight for accuracy
                    path.addLine(to: pt)
                }
                
                context.stroke(path, with: .color(strokeColor), style: style)
                
                // Draw Arrowhead
                if let last = points.last, points.count >= 2 {
                    let endPt = CGPoint(x: x + last[0], y: y + last[1])
                    let prevPt = CGPoint(x: x + points[points.count - 2][0], y: y + points[points.count - 2][1])
                    drawArrowHead(context: context, end: endPt, prev: prevPt, color: strokeColor)
                }
                
                // Label on arrow with background pill for readability
                if let label = element.label {
                    let midX = x + (points[0][0] + points.last![0]) / 2
                    let midY = y + (points[0][1] + points.last![1]) / 2
                    drawText(context: context, text: label, at: CGPoint(x: midX, y: midY), color: strokeColor, fontSize: 11, weight: .semibold, background: true)
                }
            }
            
        default:
            break
        }
    }
    
    private func drawLabel(context: GraphicsContext, element: ExcalidrawElement, rect: CGRect) {
        guard let label = element.label else { return }
        
        // Determine label color — ensure contrast against background
        let labelColor = contrastingLabelColor(element: element)
        let lines = label.components(separatedBy: "\n")
        
        if lines.count <= 1 {
            // Single line — center it
            drawText(context: context, text: label, at: CGPoint(x: rect.midX, y: rect.midY), color: labelColor, fontSize: 13)
        } else {
            // Multi-line: stack lines vertically inside the rect
            let lineHeight: CGFloat = 16
            let totalHeight = CGFloat(lines.count) * lineHeight
            let startY = rect.midY - totalHeight / 2 + lineHeight / 2
            
            for (i, line) in lines.enumerated() {
                let y = startY + CGFloat(i) * lineHeight
                let isSeparator = line.allSatisfy { $0 == "─" || $0 == "-" || $0 == "=" }
                if isSeparator {
                    // Draw a thin horizontal divider
                    let dividerInset: CGFloat = 12
                    var divPath = Path()
                    divPath.move(to: CGPoint(x: rect.minX + dividerInset, y: y))
                    divPath.addLine(to: CGPoint(x: rect.maxX - dividerInset, y: y))
                    context.stroke(divPath, with: .color(labelColor.opacity(0.3)), lineWidth: 1)
                } else {
                    let weight: Font.Weight = (i == 0) ? .semibold : .regular
                    let size: CGFloat = (i == 0) ? 13 : 11
                    drawText(context: context, text: line, at: CGPoint(x: rect.midX, y: y), color: labelColor, fontSize: size, weight: weight)
                }
            }
        }
    }
    
    /// Returns a label color that contrasts with the element's background.
    /// If strokeColor is too similar to backgroundColor, pick a readable alternative.
    private func contrastingLabelColor(element: ExcalidrawElement) -> Color {
        let rawStroke = element.strokeColor ?? "#000000"
        let rawBg = element.backgroundColor ?? "transparent"
        
        // If background is transparent or very light, dark stroke is fine
        if rawBg == "transparent" { return Color(hex: rawStroke) }
        
        // Check if stroke and background are the same or very similar
        let strokeHex = rawStroke.trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        let bgHex = rawBg.trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        
        if strokeHex == bgHex {
            // Same color — use white text on dark bg, dark text on light bg
            let brightness = hexBrightness(strokeHex)
            return brightness < 0.5 ? .white : Color(hex: "1e293b")
        }
        
        // Check if background is very dark (would make dark text hard to read)
        let bgBrightness = hexBrightness(bgHex)
        let strokeBrightness = hexBrightness(strokeHex)
        
        // Both are dark
        if bgBrightness < 0.4 && strokeBrightness < 0.4 {
            return .white
        }
        
        return Color(hex: rawStroke)
    }
    
    /// Approximate perceived brightness (0=dark, 1=light) from a hex color.
    private func hexBrightness(_ hex: String) -> Double {
        guard hex.count >= 6 else { return 0.5 }
        let scanner = Scanner(string: hex)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        // Perceived luminance formula
        return 0.299 * r + 0.587 * g + 0.114 * b
    }
    
    // Helper to draw text centered at a point
    private func drawText(context: GraphicsContext, text: String, at point: CGPoint, color: Color, fontSize: CGFloat = 13, weight: Font.Weight = .medium, background: Bool = false) {
        let resolvedText = Text(text)
            .font(.system(size: fontSize, weight: weight, design: .rounded))
            .foregroundColor(color)
        
        if background {
            // Draw a small pill background behind arrow labels for readability
            let bgText = Text(text).font(.system(size: fontSize, weight: weight, design: .rounded))
            let resolved = context.resolve(bgText)
            let textSize = resolved.measure(in: CGSize(width: 300, height: 100))
            let pillRect = CGRect(
                x: point.x - textSize.width / 2 - 6,
                y: point.y - textSize.height / 2 - 3,
                width: textSize.width + 12,
                height: textSize.height + 6
            )
            let pillPath = Path(roundedRect: pillRect, cornerRadius: 6)
            context.fill(pillPath, with: .color(Color.white.opacity(0.9)))
            context.stroke(pillPath, with: .color(Color.gray.opacity(0.2)), lineWidth: 0.5)
        }
        
        context.draw(resolvedText, at: point, anchor: .center)
    }
    
    private func drawArrowHead(context: GraphicsContext, end: CGPoint, prev: CGPoint, color: Color) {
        let angle = atan2(end.y - prev.y, end.x - prev.x)
        let arrowLength: CGFloat = 10
        let arrowAngle: CGFloat = .pi / 6 // 30 degrees
        
        var path = Path()
        path.move(to: end)
        path.addLine(to: CGPoint(x: end.x - arrowLength * cos(angle - arrowAngle),
                                 y: end.y - arrowLength * sin(angle - arrowAngle)))
        path.move(to: end)
        path.addLine(to: CGPoint(x: end.x - arrowLength * cos(angle + arrowAngle),
                                 y: end.y - arrowLength * sin(angle + arrowAngle)))
        
        context.stroke(path, with: .color(color), lineWidth: 2)
    }
}
