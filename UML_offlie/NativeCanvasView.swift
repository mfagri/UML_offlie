//
//  NativeCanvasView.swift
//  UML_offlie
//
//  Created on October 14, 2025.
//

import SwiftUI

struct NativeCanvasView: View {
    var elements: [ExcalidrawElement]
    @State private var appearing: Bool = false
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
    
    var body: some View {
        GeometryReader { geometry in
            // The Drawing Canvas
            Canvas { context, size in
                // Apply Zoom/Pan transformations
                context.translateBy(x: size.width / 2 + offset.width, y: size.height / 2 + offset.height)
                context.scaleBy(x: scale, y: scale)
                
                // Draw grid only for the visible viewport (saves significant RAM & CPU)
                let gridSize: CGFloat = 40
                let gridColor = Color.gray.opacity(0.15)
                
                // Calculate visible region based on current pan/zoom
                let visibleWidth = size.width / scale
                let visibleHeight = size.height / scale
                let centerX = -(size.width / 2 + offset.width) / scale
                let centerY = -(size.height / 2 + offset.height) / scale
                let margin: CGFloat = gridSize * 2 // small margin beyond viewport
                let minX = centerX - visibleWidth / 2 - margin
                let maxX = centerX + visibleWidth / 2 + margin
                let minY = centerY - visibleHeight / 2 - margin
                let maxY = centerY + visibleHeight / 2 + margin
                
                // Snap to grid so lines align cleanly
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
                
                // Draw Elements with Animation
                // We multiply the total elements by 'appearing' (0 or 1) to trigger updates,
                // but for a true drawing effect we need a pervasive animation.
                // Since Canvas is immediate mode, we'll use a specific approach:
                // We assume 'appearing' triggers a transition.
                
                for (index, element) in elements.enumerated() {
                    // Simple stagger effect based on index
                    // In a real app we'd use a timeline, here we just show all if appearing is true
                    if appearing {
                        drawElement(context: context, element: element, index: index)
                    }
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
                withAnimation(.easeOut(duration: 0.8)) {
                    appearing = true
                }
            }
            .onChange(of: elements.count) { _ in
                // Re-trigger animation when elements change
                appearing = false
                withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                    appearing = true
                }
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
                
                // Label
                if let label = element.label {
                    let midX = x + (points[0][0] + points.last![0]) / 2
                    let midY = y + (points[0][1] + points.last![1]) / 2
                    drawText(context: context, text: label, at: CGPoint(x: midX, y: midY), color: strokeColor, background: true)
                }
            }
            
        default:
            break
        }
    }
    
    private func drawLabel(context: GraphicsContext, element: ExcalidrawElement, rect: CGRect) {
        if let label = element.label {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            drawText(context: context, text: label, at: center, color: Color(hex: element.strokeColor ?? "#000000"))
        }
    }
    
    // Helper to draw text centered at a point
    private func drawText(context: GraphicsContext, text: String, at point: CGPoint, color: Color, background: Bool = false) {
        let resolvedText = Text(text)
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .foregroundColor(color)
        
        // If background is needed (e.g., for arrows crossing lines), draw a small background rect
        // BUT `context.resolve` doesn't give us size easily in draw call without layout.
        // For simple MVP, we just draw the text.
        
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
