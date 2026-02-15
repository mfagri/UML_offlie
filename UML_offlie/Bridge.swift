//
//  Bridge.swift
//  UML_offlie
//
//  Created on October 14, 2025.
//

import Foundation
import WebKit

/// The Bridge acts as the "Native MCP" (Model Context Protocol).
/// It intercepts tool calls from the LLM and translates them into
/// JavaScript commands for the Excalidraw WebView.
@MainActor
class Bridge: ObservableObject {
    // MARK: - Properties
    
    // The source of truth for the native SwiftUI Canvas
    @Published var canvasElements: [ExcalidrawElement] = []
    
    // MARK: - Initialization
    init() {}
    
    // MARK: - Element CRUD (used by ToolRegistry)
    
    /// Appends a single element and publishes the change.
    func addElement(_ element: ExcalidrawElement) {
        canvasElements.append(element)
        LogManager.shared.addLog("+ \(element.type) '\(element.label ?? "-")' id=\(element.id.prefix(8))", category: "Bridge")
    }
    
    /// Replaces the element at a given index (used for update_element).
    func replaceElement(at index: Int, with element: ExcalidrawElement) {
        guard canvasElements.indices.contains(index) else { return }
        canvasElements[index] = element
        LogManager.shared.addLog("~ Updated '\(element.label ?? "-")' id=\(element.id.prefix(8))", category: "Bridge")
    }
    
    /// Removes all elements from the canvas.
    func clearCanvas() {
        canvasElements.removeAll()
        LogManager.shared.addLog("Canvas cleared", category: "Bridge")
    }
    
    // MARK: - Legacy Bulk API
    
    /// Parses the raw LLM output and executes detected tool calls.
    /// This is where the magic happens: LLM -> Tool Call -> Native Canvas
    func handleLLMOutput(_ output: String) {
        print("🌉 Bridge interpreting output: \(output)")
        LogManager.shared.addLog("Raw LLM Output: \(output.prefix(50))...", category: "Bridge")
        
        // 1. Extract JSON Block
        // Regex to find ```json ... ``` or just ``` ... ``` or just [...]
        // Allow optional 'json' identifier
        let pattern = "```(?:json)?\\s*(\\[.*?\\])\\s*```"
        
        var jsonString: String?
        
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) {
            if let match = regex.firstMatch(in: output, options: [], range: NSRange(location: 0, length: output.utf16.count)) {
                if let range = Range(match.range(at: 1), in: output) {
                    jsonString = String(output[range])
                }
            }
        }
        
        // Fallback: try to find just the first [ ... ] if no markdown tags
        if jsonString == nil, let start = output.firstIndex(of: "["), let end = output.lastIndex(of: "]") {
             jsonString = String(output[start...end])
        }
        
        // Fallback 2: truncated array — has `[` but no closing `]` (token limit hit)
        if jsonString == nil, let start = output.firstIndex(of: "[") {
            jsonString = String(output[start...]) // take everything from `[` onwards
            LogManager.shared.addLog("JSON array appears truncated (no closing ])", category: "Bridge", type: .warning)
        }
        
        guard var json = jsonString else {
            LogManager.shared.addLog("No JSON diagram found in output", category: "Bridge", type: .warning)
            return
        }
        
        // 1.5 Repair JSON (LLM cleanup) — operate in-place to avoid extra copies
        json = json.replacingOccurrences(of: "]]\"" , with: "]]")
        json = json.replacingOccurrences(of: ",\\s*\\}", with: "}", options: .regularExpression)
        json = json.replacingOccurrences(of: ",\\s*\\]", with: "]", options: .regularExpression)
        
        // Release the original output string reference
        jsonString = nil
        
        LogManager.shared.addLog("Found JSON diagram, parsing...", category: "Bridge")
        
        // 2. Parse JSON — with truncation recovery
        //    If the LLM hit the token limit, the JSON array may be cut off mid-element.
        //    Strategy: try full parse first, then progressively trim to the last complete element.
        var elements: [ExcalidrawElement]? = nil
        
        // Attempt 1: parse as-is
        if let data = json.data(using: .utf8) {
            elements = try? JSONDecoder().decode([ExcalidrawElement].self, from: data)
        }
        
        // Attempt 2: truncation repair — find the last complete "}," or "}]" and close the array
        if elements == nil {
            LogManager.shared.addLog("JSON truncated — attempting repair...", category: "Bridge", type: .warning)
            var repaired = json
            // Walk backwards to find the last complete object closure
            while !repaired.isEmpty {
                // Try closing the array at the last "}" we can find
                if let lastBrace = repaired.lastIndex(of: "}") {
                    let candidate = String(repaired[repaired.startIndex...lastBrace]) + "]"
                    if let data = candidate.data(using: .utf8),
                       let parsed = try? JSONDecoder().decode([ExcalidrawElement].self, from: data),
                       !parsed.isEmpty {
                        elements = parsed
                        LogManager.shared.addLog("Repaired truncated JSON — recovered \(parsed.count) elements", category: "Bridge", type: .success)
                        break
                    }
                    // That closing brace wasn't the right spot — trim further
                    repaired = String(repaired[repaired.startIndex..<lastBrace])
                } else {
                    break
                }
            }
        }
        
        do {
            guard let elements = elements else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Could not parse or repair JSON"))
            }
            
            LogManager.shared.addLog("Parsed \(elements.count) elements", category: "Bridge", type: .success)
            
            // 3. Post-Process: Normalize layout (enforce proper dimensions and spacing)
            let normalizedElements = normalizeLayout(elements)
            
            // 4. Post-Process: Fix Layout Overlaps
            let fixedElements = resolveOverlaps(normalizedElements)
            
            // 5. Rebuild arrows based on final node positions (after overlap fix)
            let nodes = fixedElements.filter { ["rectangle", "diamond"].contains($0.type) }
            let arrows = fixedElements.filter { $0.type == "arrow" }
            let connections = detectConnections(nodes: nodes, arrows: arrows)
            let freshArrows = rebuildArrows(nodes: nodes, connections: connections)
            
            // 6. Auto-Connect Sequential Nodes
            let finalElements = autoConnectNodes(nodes + freshArrows)
            
            updateScene(with: finalElements)
            
        } catch {
            print("❌ JSON Parse Error: \(error)")
            LogManager.shared.addLog("JSON Parse Error: \(error.localizedDescription)", category: "Bridge", type: .error)
        }
    }
    
    /// Automatically adds arrows between vertically stacked nodes if they are missing.
    /// This fixes "floating boxes" when the LLM forgets arrows.
    private func autoConnectNodes(_ elements: [ExcalidrawElement]) -> [ExcalidrawElement] {
        var processed = elements
        let nodes = processed.filter { ["rectangle", "diamond"].contains($0.type) }
            .sorted { ($0.y ?? 0) < ($1.y ?? 0) }
        
        guard nodes.count >= 2 else { return processed }
        
        for i in 0..<(nodes.count - 1) {
            let topNode = nodes[i]
            let bottomNode = nodes[i+1]
            
            // Check if vertically aligned(ish)
            let topX = topNode.x ?? 0
            let bottomX = bottomNode.x ?? 0
            let width = topNode.width ?? 100
            
            // If they are roughly in the same column (within reasonable X deviation)
            if abs(topX - bottomX) < width * 1.5 {
                
                // CHECK: Is there already an arrow connecting them?
                // We define "connecting" as having start near topNode and end near bottomNode
                let hasConnection = processed.contains { el in
                    guard el.type == "arrow", let points = el.points else { return false }
                    let startY = (el.y ?? 0) + points[0][1]
                    let endY = (el.y ?? 0) + points.last![1]
                    
                    let topNodeBottom = (topNode.y ?? 0) + (topNode.height ?? 0)
                    let bottomNodeTop = (bottomNode.y ?? 0)
                    
                    // Simple Y-range check: Does arrow span the gap?
                    return startY >= topNodeBottom - 20 && endY <= bottomNodeTop + 20
                }
                
                if !hasConnection {
                    LogManager.shared.addLog("Auto-Connect: Connecting \(topNode.label ?? "Node") -> \(bottomNode.label ?? "Node")", category: "Layout")
                    
                    // Create Virtual Arrow
                    let startX = (topNode.x ?? 0) + (topNode.width ?? 100) / 2
                    let startY = (topNode.y ?? 0) + (topNode.height ?? 50) // Bottom of top node
                    
                    let endX = (bottomNode.x ?? 0) + (bottomNode.width ?? 100) / 2
                    let endY = (bottomNode.y ?? 0) // Top of bottom node
                    
                    let midY = (startY + endY) / 2
                    
                    let newArrow = ExcalidrawElement(
                        type: "arrow",
                        x: startX,
                        y: startY,
                        width: abs(endX - startX),
                        height: abs(endY - startY),
                        label: nil,
                        strokeColor: "#94a3b8", // Default gray arrow
                        backgroundColor: "transparent",
                        fillStyle: "hachure",
                        strokeWidth: 2,
                        strokeStyle: "solid",
                        points: [[0, 0], [endX - startX, endY - startY]] // Simple straight line
                    )
                    processed.append(newArrow)
                }
            }
        }
        
        return processed
    }
    
    /// Resolves overlapping nodes by pushing them apart.
    /// Only pushes nodes that ACTUALLY overlap in both X and Y dimensions,
    /// so side-by-side nodes in multi-column layouts are not disturbed.
    private func resolveOverlaps(_ elements: [ExcalidrawElement]) -> [ExcalidrawElement] {
        var processed = elements
        
        let nodesIndices = processed.indices
            .filter { ["rectangle", "diamond"].contains(processed[$0].type) }
        
        guard nodesIndices.count >= 2 else { return processed }
        
        let padding: Double = 30.0
        
        // Compare all node pairs and push apart if they overlap in BOTH X and Y
        // Use simple iterative approach (max 3 passes to settle)
        for _ in 0..<3 {
            var moved = false
            for i in 0..<nodesIndices.count {
                for j in (i+1)..<nodesIndices.count {
                    let idxA = nodesIndices[i]
                    let idxB = nodesIndices[j]
                    
                    let ax = processed[idxA].x ?? 0
                    let ay = processed[idxA].y ?? 0
                    let aw = processed[idxA].width ?? 200
                    let ah = processed[idxA].height ?? 80
                    
                    let bx = processed[idxB].x ?? 0
                    let by = processed[idxB].y ?? 0
                    let bw = processed[idxB].width ?? 200
                    let bh = processed[idxB].height ?? 80
                    
                    // Check horizontal overlap (with padding)
                    let xOverlap = ax < bx + bw + padding && bx < ax + aw + padding
                    // Check vertical overlap (with padding)
                    let yOverlap = ay < by + bh + padding && by < ay + ah + padding
                    
                    if xOverlap && yOverlap {
                        // They truly overlap in 2D — push the lower one down
                        let pushTo = ay + ah + padding
                        if by < pushTo {
                            processed[idxB].y = pushTo
                            moved = true
                        }
                    }
                }
            }
            if !moved { break }
        }
        
        return processed
    }
    
    /// Maximum number of canvas elements to keep in memory
    private static let maxCanvasElements = 80
    
    // MARK: - Layout Normalization
    
    /// Minimum node dimensions
    private static let minNodeWidth: Double = 200
    private static let minNodeHeight: Double = 80
    private static let minDiamondWidth: Double = 160
    private static let minDiamondHeight: Double = 120
    
    /// Spacing between elements
    private static let verticalGap: Double = 50
    private static let horizontalGap: Double = 60
    private static let columnWidth: Double = 260
    
    /// Runs the full re-layout pipeline on whatever is currently on canvas:
    /// normalize → resolve overlaps → rebuild arrows → auto-connect → update scene.
    /// Call this after merging elements from different sources.
    func reLayoutAll() {
        guard canvasElements.count >= 2 else { return }
        
        // Phase 1: Normalize (fixes dimensions, detects topology, re-lays out, rebuilds arrows)
        var elements = normalizeLayout(canvasElements)
        
        // Phase 2: Resolve overlaps (only pushes nodes that truly overlap in 2D)
        elements = resolveOverlaps(elements)
        
        // Phase 3: Rebuild arrows based on FINAL node positions (after overlap fix)
        let nodes = elements.filter { ["rectangle", "diamond"].contains($0.type) }
        let arrows = elements.filter { $0.type == "arrow" }
        let connections = detectConnections(nodes: nodes, arrows: arrows)
        let freshArrows = rebuildArrows(nodes: nodes, connections: connections)
        
        // Phase 4: Auto-connect any remaining unlinked sequential nodes
        var finalElements = autoConnectNodes(nodes + freshArrows)
        
        updateScene(with: finalElements)
        LogManager.shared.addLog("Re-laid out \(canvasElements.count) elements", category: "Bridge", type: .success)
    }
    
    /// Normalizes the layout: enforces minimum dimensions, proper spacing,
    /// detects topology from existing arrows, and rebuilds everything cleanly.
    func normalizeLayout(_ elements: [ExcalidrawElement]) -> [ExcalidrawElement] {
        // 1. Separate nodes and arrows
        var nodes = elements.filter { ["rectangle", "diamond"].contains($0.type) }
        let arrows = elements.filter { $0.type == "arrow" }
        
        // 1.5 Dedup: Remove nodes with duplicate labels (LLM often repeats)
        var seenLabels = Set<String>()
        nodes = nodes.filter { node in
            guard let label = node.label?.lowercased().trimmingCharacters(in: .whitespaces),
                  !label.isEmpty else { return true } // keep unlabeled nodes
            if seenLabels.contains(label) { return false }
            seenLabels.insert(label)
            return true
        }
        
        guard nodes.count >= 2 else {
            // Still enforce minimum dimensions even for 1 node
            for i in nodes.indices {
                enforceMinDimensions(&nodes[i])
                fixColorContrast(&nodes[i])
            }
            return nodes + arrows
        }
        
        // 2. Enforce minimum dimensions and fix color contrast on all nodes
        for i in nodes.indices {
            enforceMinDimensions(&nodes[i])
            fixColorContrast(&nodes[i])
        }
        
        // 3. Detect topology: which node connects to which via arrows
        //    Build adjacency list from arrow positions
        let connections = detectConnections(nodes: nodes, arrows: arrows)
        
        // 4. Determine layout style:
        //    - Multi-column if the LLM used 3+ distinct X buckets, OR
        //    - Multi-column if there are 5+ nodes (auto-spread for readability)
        let uniqueXBuckets = Set(elements.filter { ["rectangle", "diamond"].contains($0.type) }
            .compactMap { $0.x.map { Int($0 / 60) } })
        let isMultiColumn = uniqueXBuckets.count >= 3 || nodes.count >= 5
        
        // 5. Re-layout nodes
        if isMultiColumn {
            layoutMultiColumn(&nodes, connections: connections)
        } else {
            layoutVerticalFlow(&nodes)
        }
        
        // 6. Rebuild arrows from topology
        let newArrows = rebuildArrows(nodes: nodes, connections: connections)
        
        return nodes + newArrows
    }
    
    /// Enforces minimum width/height on a node.
    private func enforceMinDimensions(_ node: inout ExcalidrawElement) {
        if node.type == "diamond" {
            node.width = max(node.width ?? 0, Self.minDiamondWidth)
            node.height = max(node.height ?? 0, Self.minDiamondHeight)
        } else {
            node.width = max(node.width ?? 0, Self.minNodeWidth)
            node.height = max(node.height ?? 0, Self.minNodeHeight)
        }
        // Scale up for long labels — use 12px per character for more readable sizing
        if let label = node.label {
            let labelLen = Double(label.count)
            let neededWidth = labelLen * 12 + 48
            node.width = max(node.width ?? 0, neededWidth)
            // If label is very long, bump height too
            if labelLen > 20 {
                let neededHeight = (node.type == "diamond") ? Self.minDiamondHeight + 20 : Self.minNodeHeight + 20
                node.height = max(node.height ?? 0, neededHeight)
            }
        }
    }
    
    /// Fixes color contrast: if strokeColor is the same as backgroundColor,
    /// separate them so labels are visible. Uses a themed palette instead.
    private func fixColorContrast(_ node: inout ExcalidrawElement) {
        let stroke = (node.strokeColor ?? "#000000").trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        let bg = (node.backgroundColor ?? "transparent").trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        
        // Skip if bg is transparent — no contrast issue
        guard bg != "transparent" else { return }
        
        // If stroke == background, they're the same color → text invisible
        if stroke == bg {
            // Determine if the color is dark or light
            let brightness = hexBrightness(stroke)
            if brightness < 0.5 {
                // Dark color: keep it as stroke, use a light tinted version for background
                node.backgroundColor = lightenHex(stroke)
            } else {
                // Light color: keep it as background, use a dark version for stroke
                node.strokeColor = darkenHex(stroke)
            }
        }
    }
    
    /// Approximate perceived brightness (0=dark, 1=light) from a 6-char hex string.
    private func hexBrightness(_ hex: String) -> Double {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count >= 6 else { return 0.5 }
        let scanner = Scanner(string: clean)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return 0.299 * r + 0.587 * g + 0.114 * b
    }
    
    /// Creates a lighter tinted version of a hex color for backgrounds.
    private func lightenHex(_ hex: String) -> String {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count >= 6 else { return "#dbeafe" }
        let scanner = Scanner(string: clean)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        let r = min(255, Int((rgb >> 16) & 0xFF) + 160)
        let g = min(255, Int((rgb >> 8) & 0xFF) + 160)
        let b = min(255, Int(rgb & 0xFF) + 160)
        return String(format: "#%02X%02X%02X", r, g, b)
    }
    
    /// Creates a darker version of a hex color for strokes.
    private func darkenHex(_ hex: String) -> String {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count >= 6 else { return "#1e293b" }
        let scanner = Scanner(string: clean)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        let r = max(0, Int((rgb >> 16) & 0xFF) - 100)
        let g = max(0, Int((rgb >> 8) & 0xFF) - 100)
        let b = max(0, Int(rgb & 0xFF) - 100)
        return String(format: "#%02X%02X%02X", r, g, b)
    }
    
    /// Detects connections between nodes based on arrow positions.
    /// Returns array of (fromIndex, toIndex) pairs.
    func detectConnections(nodes: [ExcalidrawElement], arrows: [ExcalidrawElement]) -> [(from: Int, to: Int, label: String?)] {
        var connections: [(from: Int, to: Int, label: String?)] = []
        
        for arrow in arrows {
            guard let points = arrow.points, points.count >= 2 else { continue }
            
            let startX = (arrow.x ?? 0) + points[0][0]
            let startY = (arrow.y ?? 0) + points[0][1]
            let endX = (arrow.x ?? 0) + points.last![0]
            let endY = (arrow.y ?? 0) + points.last![1]
            
            // Find closest node to start point
            let fromIdx = closestNodeIndex(to: CGPoint(x: startX, y: startY), nodes: nodes)
            // Find closest node to end point
            let toIdx = closestNodeIndex(to: CGPoint(x: endX, y: endY), nodes: nodes)
            
            if let from = fromIdx, let to = toIdx, from != to {
                // Avoid duplicate connections
                if !connections.contains(where: { $0.from == from && $0.to == to }) {
                    connections.append((from: from, to: to, label: arrow.label))
                }
            }
        }
        
        return connections
    }
    
    /// Returns the index of the node closest to a given point.
    func closestNodeIndex(to point: CGPoint, nodes: [ExcalidrawElement]) -> Int? {
        var bestIdx: Int? = nil
        var bestDist = Double.infinity
        
        for (i, node) in nodes.enumerated() {
            let cx = (node.x ?? 0) + (node.width ?? 100) / 2
            let cy = (node.y ?? 0) + (node.height ?? 60) / 2
            let dist = hypot(point.x - cx, point.y - cy)
            if dist < bestDist {
                bestDist = dist
                bestIdx = i
            }
        }
        return bestIdx
    }
    
    /// Lays out nodes in a single centered vertical flow with proper spacing.
    private func layoutVerticalFlow(_ nodes: inout [ExcalidrawElement]) {
        // Sort by original Y to preserve LLM's intended order
        let sortedIndices = nodes.indices.sorted { (nodes[$0].y ?? 0) < (nodes[$1].y ?? 0) }
        
        // Find the widest node to center everything
        let maxWidth = nodes.map { $0.width ?? Self.minNodeWidth }.max() ?? Self.minNodeWidth
        let centerX = 200.0 // anchor X
        var currentY = 60.0 // start Y
        
        for idx in sortedIndices {
            let w = nodes[idx].width ?? Self.minNodeWidth
            nodes[idx].x = centerX + (maxWidth - w) / 2 // center-align
            nodes[idx].y = currentY
            currentY += (nodes[idx].height ?? Self.minNodeHeight) + Self.verticalGap
        }
    }
    
    /// Lays out nodes in a multi-column grid, using topology (connections) to
    /// assign tiers/rows. Root nodes (no incoming arrows) go in tier 0; nodes
    /// they point to go in tier 1, etc. Nodes within the same tier are placed
    /// side-by-side horizontally.
    private func layoutMultiColumn(_ nodes: inout [ExcalidrawElement], connections: [(from: Int, to: Int, label: String?)]) {
        guard nodes.count >= 2 else { return layoutVerticalFlow(&nodes) }
        
        // ── Build tier assignment from topology ──
        // tier[i] = row index for node i (0 = top row)
        var tier = Array(repeating: 0, count: nodes.count)
        
        if !connections.isEmpty {
            // BFS-style: root nodes (no incoming edge) start at tier 0
            var incoming = Array(repeating: false, count: nodes.count)
            var children: [[Int]] = Array(repeating: [], count: nodes.count)
            
            for c in connections {
                guard nodes.indices.contains(c.from), nodes.indices.contains(c.to) else { continue }
                incoming[c.to] = true
                children[c.from].append(c.to)
            }
            
            // Roots = nodes with no incoming edge
            var queue: [Int] = []
            for i in nodes.indices {
                if !incoming[i] { queue.append(i); tier[i] = 0 }
            }
            // If everything has incoming edges (cycle), just use first node
            if queue.isEmpty { queue.append(0) }
            
            var visited = Set(queue)
            var head = 0
            while head < queue.count {
                let node = queue[head]; head += 1
                for child in children[node] {
                    if !visited.contains(child) {
                        tier[child] = tier[node] + 1
                        visited.insert(child)
                        queue.append(child)
                    }
                }
            }
            // Any unreached nodes get placed in the last tier + 1
            let maxTier = tier.max() ?? 0
            for i in nodes.indices where !visited.contains(i) {
                tier[i] = maxTier + 1
            }
        } else {
            // No connections: fall back to row-of-3 grid based on Y sort
            let sorted = nodes.indices.sorted { (nodes[$0].y ?? 0) < (nodes[$1].y ?? 0) }
            for (pos, idx) in sorted.enumerated() {
                tier[idx] = pos / 3  // 3 per row
            }
        }
        
        // ── Group nodes by tier ──
        let maxTier = tier.max() ?? 0
        var tiers: [[Int]] = Array(repeating: [], count: maxTier + 1)
        for i in nodes.indices { tiers[tier[i]].append(i) }
        
        // ── Place each tier as a horizontal row ──
        let startX = 60.0
        var currentY = 60.0
        
        for row in tiers {
            guard !row.isEmpty else { continue }
            
            // Center this row: total width = sum of widths + gaps
            let totalWidth = row.reduce(0.0) { $0 + (nodes[$1].width ?? Self.minNodeWidth) }
                + Double(max(0, row.count - 1)) * Self.horizontalGap
            
            var curX = startX
            // If only 1 node in row, center it relative to a reasonable canvas width
            if row.count == 1 {
                curX = startX + max(0, (600 - totalWidth) / 2)
            }
            
            var rowMaxHeight: Double = 0
            
            for idx in row {
                let w = nodes[idx].width ?? Self.minNodeWidth
                let h = nodes[idx].height ?? Self.minNodeHeight
                nodes[idx].x = curX
                nodes[idx].y = currentY
                curX += w + Self.horizontalGap
                rowMaxHeight = max(rowMaxHeight, h)
            }
            
            currentY += rowMaxHeight + Self.verticalGap + 20 // extra breathing room between tiers
        }
    }
    
    /// Rebuilds arrows based on detected topology and new node positions.
    func rebuildArrows(nodes: [ExcalidrawElement], connections: [(from: Int, to: Int, label: String?)]) -> [ExcalidrawElement] {
        var arrows: [ExcalidrawElement] = []
        
        for conn in connections {
            guard nodes.indices.contains(conn.from), nodes.indices.contains(conn.to) else { continue }
            
            let fromNode = nodes[conn.from]
            let toNode = nodes[conn.to]
            
            // Calculate connection points
            let fromCX = (fromNode.x ?? 0) + (fromNode.width ?? Self.minNodeWidth) / 2
            let fromCY = (fromNode.y ?? 0) + (fromNode.height ?? Self.minNodeHeight) / 2
            let toCX = (toNode.x ?? 0) + (toNode.width ?? Self.minNodeWidth) / 2
            let toCY = (toNode.y ?? 0) + (toNode.height ?? Self.minNodeHeight) / 2
            
            // Determine best exit/entry edges
            let (startPt, endPt) = connectionEndpoints(from: fromNode, to: toNode)
            
            let arrow = ExcalidrawElement(
                type: "arrow",
                x: startPt.x,
                y: startPt.y,
                width: abs(endPt.x - startPt.x),
                height: abs(endPt.y - startPt.y),
                label: conn.label,
                strokeColor: "#64748b",
                strokeWidth: 2,
                points: [[0, 0], [endPt.x - startPt.x, endPt.y - startPt.y]]
            )
            arrows.append(arrow)
        }
        
        return arrows
    }
    
    /// Calculates the best start/end points for an arrow between two nodes.
    /// Exits from the edge of the source node closest to the target.
    private func connectionEndpoints(from: ExcalidrawElement, to: ExcalidrawElement) -> (start: CGPoint, end: CGPoint) {
        let fw = from.width ?? Self.minNodeWidth
        let fh = from.height ?? Self.minNodeHeight
        let fx = from.x ?? 0
        let fy = from.y ?? 0
        
        let tw = to.width ?? Self.minNodeWidth
        let th = to.height ?? Self.minNodeHeight
        let tx = to.x ?? 0
        let ty = to.y ?? 0
        
        let fromCenter = CGPoint(x: fx + fw / 2, y: fy + fh / 2)
        let toCenter = CGPoint(x: tx + tw / 2, y: ty + th / 2)
        
        let dx = toCenter.x - fromCenter.x
        let dy = toCenter.y - fromCenter.y
        
        var start: CGPoint
        var end: CGPoint
        
        if abs(dy) > abs(dx) {
            // Primarily vertical connection
            if dy > 0 {
                // Target is below: exit bottom, enter top
                start = CGPoint(x: fx + fw / 2, y: fy + fh)
                end = CGPoint(x: tx + tw / 2, y: ty)
            } else {
                // Target is above: exit top, enter bottom
                start = CGPoint(x: fx + fw / 2, y: fy)
                end = CGPoint(x: tx + tw / 2, y: ty + th)
            }
        } else {
            // Primarily horizontal connection
            if dx > 0 {
                // Target is right: exit right, enter left
                start = CGPoint(x: fx + fw, y: fy + fh / 2)
                end = CGPoint(x: tx, y: ty + th / 2)
            } else {
                // Target is left: exit left, enter right
                start = CGPoint(x: fx, y: fy + fh / 2)
                end = CGPoint(x: tx + tw, y: ty + th / 2)
            }
        }
        
        return (start, end)
    }
    
    /// Updates the native canvas with new elements, capping count to limit RAM.
    /// IMPORTANT: No DispatchQueue.main.async — Bridge is @MainActor so we are already on main.
    /// Using async dispatch here caused a race condition where canvasElements.count was read
    /// before the assignment completed, making L2/L3 fallback logic always fail.
    func updateScene(with elements: [ExcalidrawElement]) {
        // Cap elements to prevent unbounded memory growth
        if elements.count > Self.maxCanvasElements {
            self.canvasElements = Array(elements.suffix(Self.maxCanvasElements))
            LogManager.shared.addLog("Capped canvas to \(Self.maxCanvasElements) elements (was \(elements.count))", category: "Bridge", type: .warning)
        } else {
            self.canvasElements = elements
        }
        LogManager.shared.addLog("Updated Native Canvas with \(self.canvasElements.count) elements", category: "Bridge", type: .success)
    }
    
    // MARK: - Translation Logic
    
    // MARK: - Translation Logic
    
    // Generates a complex example matching the user's screenshot
    private func generateFlowchart(from text: String) {
        var elements: [ExcalidrawElement] = []
        
        // 1. User Input Node (Rectangle)
        let nodeInput = ExcalidrawElement(
            type: "rectangle",
            x: 400, y: 100, width: 150, height: 60,
            label: "User Input",
            backgroundColor: "#ffffff",
            fillStyle: "solid",
            strokeWidth: 2
        )
        
        // 2. Decision Node (Diamond)
        let nodeDecision = ExcalidrawElement(
            type: "diamond",
            x: 400, y: 220, width: 140, height: 140,
            label: "Is Valid?",
            backgroundColor: "#ffffff",
            fillStyle: "solid",
            strokeWidth: 2
        )
        
        // 3. Error Node (Red Rectangle)
        let nodeError = ExcalidrawElement(
            type: "rectangle",
            x: 650, y: 260, width: 140, height: 60,
            label: "Show Error",
            strokeColor: "#c92a2a",
            backgroundColor: "#ffe3e3",
            fillStyle: "solid",
            strokeWidth: 2
        )
        
        // 4. Success/Processing Node (Blue Rectangle with Glow effect simulated by color)
        let nodeProcess = ExcalidrawElement(
            type: "rectangle",
            x: 400, y: 420, width: 200, height: 60,
            label: "✨ Neural Processing",
            strokeColor: "#2b8a3e",
            backgroundColor: "#e6fcff",
            fillStyle: "solid",
            strokeWidth: 2
        )
        
        // Arrows
        // Input -> Decision (Dashed)
        let arrow1 = ExcalidrawElement(
            type: "arrow",
            x: 475, y: 160, width: 0, height: 60,
            strokeWidth: 2,
            strokeStyle: "dashed",
            points: [[0, 0], [0, 60]]
        )
        
        // Decision -> Error (Solid, "No" label implied by position for now)
        let arrowNo = ExcalidrawElement(
            type: "arrow",
            x: 540, y: 290, width: 110, height: 0,
            label: "No",
            strokeColor: "#c92a2a",
            strokeWidth: 2,
            strokeStyle: "dashed",
            points: [[0, 0], [110, 0]]
        )
        
        // Decision -> Process (Solid, "Yes" label)
        let arrowYes = ExcalidrawElement(
            type: "arrow",
            x: 475, y: 360, width: 0, height: 60,
            label: "Yes",
            strokeColor: "#2b8a3e",
            strokeWidth: 2,
            strokeStyle: "dashed",
            points: [[0, 0], [0, 60]]
        )
        
        elements = [nodeInput, nodeDecision, nodeError, nodeProcess, arrow1, arrowNo, arrowYes]
        updateScene(with: elements)
    }
}

// MARK: - Data Models

struct ExcalidrawElement: Codable {
    var id: String = UUID().uuidString
    var seed: Int = Int.random(in: 1..<1_000_000)
    let type: String
    var x: Double?
    var y: Double?
    var width: Double?
    var height: Double?
    var label: String? = nil
    var strokeColor: String? = "#000000"
    var backgroundColor: String? = "transparent"
    var fillStyle: String? = "hachure" 
    var strokeWidth: Int? = 1
    var strokeStyle: String? = "solid"
    var points: [[Double]]? = nil
    
    // Explicit init
    init(type: String, x: Double? = 0, y: Double? = 0, width: Double? = 100, height: Double? = 50, label: String? = nil, strokeColor: String? = "#000000", backgroundColor: String? = "transparent", fillStyle: String? = "hachure", strokeWidth: Int? = 1, strokeStyle: String? = "solid", points: [[Double]]? = nil) {
        self.type = type
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.label = label
        self.strokeColor = strokeColor
        self.backgroundColor = backgroundColor
        self.fillStyle = fillStyle
        self.strokeWidth = strokeWidth
        self.strokeStyle = strokeStyle
        self.points = points
    }
    
    // Safe decoding with smart defaults/calculations
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        
        // Decode optional fields
        var decodedX = try container.decodeIfPresent(Double.self, forKey: .x)
        var decodedY = try container.decodeIfPresent(Double.self, forKey: .y)
        var decodedW = try container.decodeIfPresent(Double.self, forKey: .width)
        var decodedH = try container.decodeIfPresent(Double.self, forKey: .height)
        var decodedPoints = try container.decodeIfPresent([[Double]].self, forKey: .points)
        
        // --- SMART RECOVERY FOR ARROWS ---
        // LLMs often output absolute points for arrows but omit x/y/width/height.
        // Excalidraw requires x/y to be the top-left of the bounding box, and points to be relative to that.
        if type == "arrow", let points = decodedPoints, points.count >= 2 {
            let xs = points.map { $0[0] }
            let ys = points.map { $0[1] }
            
            let minX = xs.min() ?? 0
            let minY = ys.min() ?? 0
            let maxX = xs.max() ?? 0
            let maxY = ys.max() ?? 0
            
            // If the LLM didn't provide X/Y, we assume the points are ABSOLUTE.
            // We must normalize them to be relative to (minX, minY).
            if decodedX == nil || decodedY == nil {
                decodedX = minX
                decodedY = minY
                decodedW = maxX - minX
                decodedH = maxY - minY
                
                // Rewrite points to be relative
                decodedPoints = points.map { [($0[0] - minX), ($0[1] - minY)] }
            }
        } else if type == "arrow" && (decodedPoints == nil || decodedPoints?.isEmpty == true) {
            // RECOVERY: Arrow with NO points (LLM error)
            // Generate a default arrow based on width/height
            let w = decodedW ?? 100
            let h = decodedH ?? 50
            // Create a simple line
            decodedPoints = [[0, 0], [w, h]]
        }
        
        // Assign final values (using defaults if still missing)
        x = decodedX ?? 0
        y = decodedY ?? 0
        width = decodedW ?? 100
        height = decodedH ?? 50
        points = decodedPoints
        
        label = try container.decodeIfPresent(String.self, forKey: .label)
        strokeColor = try container.decodeIfPresent(String.self, forKey: .strokeColor) ?? "#000000"
        backgroundColor = try container.decodeIfPresent(String.self, forKey: .backgroundColor) ?? "transparent"
        fillStyle = try container.decodeIfPresent(String.self, forKey: .fillStyle) ?? "hachure"
        strokeWidth = try container.decodeIfPresent(Int.self, forKey: .strokeWidth) ?? 1
        strokeStyle = try container.decodeIfPresent(String.self, forKey: .strokeStyle) ?? "solid"
        
        // Auto-generate ID/Seed
        id = UUID().uuidString
        seed = Int.random(in: 1..<1_000_000)
    }
}
