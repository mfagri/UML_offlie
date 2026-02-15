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
        
        // 2. Parse JSON
        do {
            guard let jsonData = json.data(using: .utf8) else { return }
            let elements = try JSONDecoder().decode([ExcalidrawElement].self, from: jsonData)
            
            LogManager.shared.addLog("Parsed \(elements.count) elements", category: "Bridge", type: .success)
            
            // 3. Post-Process: Fix Layout Overlaps
            let fixedElements = resolveOverlaps(elements)
            
            // 4. Post-Process: Auto-Connect Sequential Nodes
            // If we have a vertical stack of nodes but no arrows, connect them!
            let finalElements = autoConnectNodes(fixedElements)
            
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
    
    /// A smart layout fixer that pushes overlapping elements down and moves their attached arrows.

    private func resolveOverlaps(_ elements: [ExcalidrawElement]) -> [ExcalidrawElement] {
        var processed = elements
        let padding: Double = 60.0
        
        // Separate nodes (rect/diamond) from arrows
        var nodesIndices = processed.indices.filter { ["rectangle", "diamond"].contains(processed[$0].type) }
        
        // Sort nodes by roughly Y position to process top-down
        nodesIndices.sort { (processed[$0].y ?? 0) < (processed[$1].y ?? 0) }
        
        for i in 0..<nodesIndices.count {
            let currentIndex = nodesIndices[i]
            
            // Compare with all previous processed nodes
            for j in 0..<i {
                let prevIndex = nodesIndices[j]
                
                let current = processed[currentIndex]
                let prev = processed[prevIndex]
                
                let prevMaxY = (prev.y ?? 0) + (prev.height ?? 0)
                let currentMinY = current.y ?? 0
                
                // If overlap in Y (and we'll assume loose X overlap or just force vertical stack for simplicity)
                // For a strict flowchart, let's just ensure NO node starts before the previous one ends + padding
                // This simplifies it to a single vertical column which is usually what users want for "Login Flow"
                
                if currentMinY < prevMaxY + padding {
                    let pushDown = (prevMaxY + padding) - currentMinY
                    
                    // Move the Node
                    processed[currentIndex].y = currentMinY + pushDown
                    
                    LogManager.shared.addLog("Auto-layout: Pushed element down by \(Int(pushDown))", category: "Layout")
                    
                    // Move associated Arrows (Geometric Binding)
                    // If an arrow point was inside/near this node originally, move it too.
                    let nodeFrame = CGRect(x: current.x ?? 0, y: currentMinY, width: current.width ?? 0, height: current.height ?? 0)
                    let expandedFrame = nodeFrame.insetBy(dx: -10, dy: -10) // generous hit test
                    
                    for k in 0..<processed.count {
                        if processed[k].type == "arrow", let points = processed[k].points {
                            var newPoints = points
                            var changed = false
                            
                            for p in 0..<points.count {
                                let absX = (processed[k].x ?? 0) + points[p][0]
                                let absY = (processed[k].y ?? 0) + points[p][1]
                                
                                if expandedFrame.contains(CGPoint(x: absX, y: absY)) {
                                    // This point belongs to the node we just moved. Move it!
                                    // Since arrow points are relative to arrow.x/y, we can just shift arrow.y?
                                    // No, an arrow might connect Node A (static) and Node B (moved).
                                    // We should move the specific point.
                                    
                                    // Easiest way: shift the point's relative Y
                                    newPoints[p][1] += pushDown
                                    changed = true
                                }
                            }
                            
                            if changed {
                                processed[k].points = newPoints
                            }
                        }
                    }
                }
            }
        }
        
        return processed
    }
    
    /// Maximum number of canvas elements to keep in memory
    private static let maxCanvasElements = 80
    
    /// Updates the native canvas with new elements, capping count to limit RAM
    func updateScene(with elements: [ExcalidrawElement]) {
        DispatchQueue.main.async {
            // Cap elements to prevent unbounded memory growth
            if elements.count > Self.maxCanvasElements {
                self.canvasElements = Array(elements.suffix(Self.maxCanvasElements))
                LogManager.shared.addLog("Capped canvas to \(Self.maxCanvasElements) elements (was \(elements.count))", category: "Bridge", type: .warning)
            } else {
                self.canvasElements = elements
            }
            LogManager.shared.addLog("Updated Native Canvas with \(self.canvasElements.count) elements", category: "Bridge", type: .success)
        }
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
