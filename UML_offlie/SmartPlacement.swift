//
//  SmartPlacement.swift
//  UML_offlie
//
//  Offline layout engine — auto-calculates positions when the LLM
//  omits X/Y coordinates and resolves overlapping elements.
//

import Foundation

@MainActor
final class SmartPlacement {
    
    static let shared = SmartPlacement()
    private init() {}
    
    // ──────────────────────────────────────────────
    // MARK: - Configuration
    // ──────────────────────────────────────────────
    
    enum FlowDirection {
        case topToBottom
        case leftToRight
    }
    
    /// Current layout direction (can be toggled by the user later).
    var direction: FlowDirection = .topToBottom
    
    /// Minimum gap between elements.
    private let spacing: Double = 80
    
    /// Starting anchor for the first element.
    private let origin = CGPoint(x: 200, y: 120)
    
    // ──────────────────────────────────────────────
    // MARK: - Auto-Position
    // ──────────────────────────────────────────────
    
    /// Returns the next available position for a new element of the given size,
    /// ensuring it does not overlap any existing element.
    func nextPosition(
        for size: CGSize,
        existingElements: [ExcalidrawElement]
    ) -> CGPoint {
        // If no elements on the canvas yet, start at origin
        let nodes = existingElements.filter { ["rectangle", "diamond"].contains($0.type) }
        guard !nodes.isEmpty else { return origin }
        
        // Find the bounding box of all existing nodes
        var maxY: Double = 0
        var maxX: Double = 0
        var lastNodeCenterX: Double = origin.x
        var lastNodeBottomY: Double = origin.y
        
        for node in nodes {
            let nx = node.x ?? 0
            let ny = node.y ?? 0
            let nw = node.width ?? 140
            let nh = node.height ?? 60
            
            if ny + nh > maxY {
                maxY = ny + nh
                lastNodeCenterX = nx + nw / 2
                lastNodeBottomY = ny + nh
            }
            maxX = max(maxX, nx + nw)
        }
        
        switch direction {
        case .topToBottom:
            // Place below the lowest element, centered on its X
            let x = lastNodeCenterX - size.width / 2
            let y = lastNodeBottomY + spacing
            return CGPoint(x: x, y: y)
            
        case .leftToRight:
            // Place to the right of the rightmost element, aligned to origin Y
            let x = maxX + spacing
            let y = origin.y
            return CGPoint(x: x, y: y)
        }
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Overlap Resolution
    // ──────────────────────────────────────────────

    /// Pushes overlapping nodes apart, adjusting arrow endpoints accordingly.
    /// Uses a single top-to-bottom sweep (O(n²) — fine for ≤100 elements).
    func resolveOverlaps(_ elements: inout [ExcalidrawElement]) {
        let padding = spacing
        var nodeIndices = elements.indices.filter { ["rectangle", "diamond"].contains(elements[$0].type) }
        nodeIndices.sort { (elements[$0].y ?? 0) < (elements[$1].y ?? 0) }
        
        for i in 0..<nodeIndices.count {
            let ci = nodeIndices[i]
            for j in 0..<i {
                let pi = nodeIndices[j]
                
                let prevBottom = (elements[pi].y ?? 0) + (elements[pi].height ?? 60)
                let curTop = elements[ci].y ?? 0
                
                if curTop < prevBottom + padding {
                    let push = (prevBottom + padding) - curTop
                    elements[ci].y = curTop + push
                    
                    // Shift arrow points that touch this node
                    let nodeFrame = CGRect(
                        x: elements[ci].x ?? 0,
                        y: curTop,
                        width: elements[ci].width ?? 140,
                        height: elements[ci].height ?? 60
                    ).insetBy(dx: -10, dy: -10)
                    
                    for k in elements.indices where elements[k].type == "arrow" {
                        guard var pts = elements[k].points else { continue }
                        var changed = false
                        for p in pts.indices {
                            let absX = (elements[k].x ?? 0) + pts[p][0]
                            let absY = (elements[k].y ?? 0) + pts[p][1]
                            if nodeFrame.contains(CGPoint(x: absX, y: absY)) {
                                pts[p][1] += push
                                changed = true
                            }
                        }
                        if changed { elements[k].points = pts }
                    }
                }
            }
        }
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Auto-Connect
    // ──────────────────────────────────────────────
    
    /// Scans for vertically-stacked nodes that have no connecting arrow and creates one.
    func autoConnect(_ elements: inout [ExcalidrawElement]) {
        let nodes = elements
            .filter { ["rectangle", "diamond"].contains($0.type) }
            .sorted { ($0.y ?? 0) < ($1.y ?? 0) }
        
        guard nodes.count >= 2 else { return }
        
        for i in 0..<(nodes.count - 1) {
            let top = nodes[i]
            let bot = nodes[i + 1]
            let topCX = (top.x ?? 0) + (top.width ?? 140) / 2
            let botCX = (bot.x ?? 0) + (bot.width ?? 140) / 2
            
            guard abs(topCX - botCX) < (top.width ?? 140) * 1.5 else { continue }
            
            // Check existing connection
            let connected = elements.contains { el in
                guard el.type == "arrow", let pts = el.points, pts.count >= 2 else { return false }
                let sY = (el.y ?? 0) + pts[0][1]
                let eY = (el.y ?? 0) + pts.last![1]
                let topBottom = (top.y ?? 0) + (top.height ?? 60)
                let botTop = bot.y ?? 0
                return sY >= topBottom - 20 && eY <= botTop + 20
            }
            guard !connected else { continue }
            
            let sx = (top.x ?? 0) + (top.width ?? 140) / 2
            let sy = (top.y ?? 0) + (top.height ?? 60)
            let ex = (bot.x ?? 0) + (bot.width ?? 140) / 2
            let ey = bot.y ?? 0
            
            let arrow = ExcalidrawElement(
                type: "arrow",
                x: sx, y: sy,
                width: abs(ex - sx),
                height: abs(ey - sy),
                strokeColor: "#94a3b8",
                strokeWidth: 2,
                points: [[0, 0], [ex - sx, ey - sy]]
            )
            elements.append(arrow)
        }
    }
}
