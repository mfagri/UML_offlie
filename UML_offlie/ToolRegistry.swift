//
//  ToolRegistry.swift
//  UML_offlie
//
//  Local MCP Tool Registry — defines every "skill" the on-device LLM can invoke.
//  Each tool mirrors Excalidraw-MCP capabilities while staying fully offline.
//

import Foundation

// MARK: - Tool Definitions

/// A single tool the LLM may call.
struct MCPTool: Identifiable {
    let id: String          // e.g. "create_element"
    let description: String // shown in the system prompt
    let parameters: [ToolParameter]
}

struct ToolParameter {
    let name: String
    let type: String        // "string" | "number" | "object" | "array"
    let required: Bool
    let description: String
    let enumValues: [String]?
    
    init(name: String, type: String, required: Bool = true, description: String, enumValues: [String]? = nil) {
        self.name = name
        self.type = type
        self.required = required
        self.description = description
        self.enumValues = enumValues
    }
}

// MARK: - Parsed Tool Call (from LLM output)

/// Represents a single tool invocation extracted from LLM JSON output.
struct ToolCall: Codable {
    let name: String
    let params: [String: ToolValue]
}

/// Lightweight JSON value that can be a string, number, bool, array, or dict.
enum ToolValue: Codable, CustomStringConvertible {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([ToolValue])
    case object([String: ToolValue])
    case null
    
    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
    
    var doubleValue: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    
    var intValue: Int? {
        doubleValue.map { Int($0) }
    }
    
    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }
    
    var arrayValue: [ToolValue]? {
        if case .array(let a) = self { return a }
        return nil
    }
    
    var objectValue: [String: ToolValue]? {
        if case .object(let o) = self { return o }
        return nil
    }
    
    var description: String {
        switch self {
        case .string(let s): return "\"\(s)\""
        case .number(let n): return n.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(n))" : "\(n)"
        case .bool(let b): return b ? "true" : "false"
        case .array(let a): return "[\(a.map(\.description).joined(separator: ", "))]"
        case .object(let o): return "{\(o.map { "\"\($0.key)\": \($0.value.description)" }.joined(separator: ", "))}"
        case .null: return "null"
        }
    }
    
    // MARK: Codable
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([ToolValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: ToolValue].self) {
            self = .object(o)
        } else {
            self = .null
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null: try container.encodeNil()
        }
    }
}

// MARK: - LLM Response Envelope

/// The expected JSON structure the LLM must emit on every turn.
struct AgentResponse: Codable {
    let thought: String?
    let tool_call: ToolCall?
    let done: Bool?         // If true the agent signals it's finished
}

// MARK: - Tool Execution Result

struct ToolResult {
    let success: Bool
    let message: String     // Fed back to the LLM as the observation
    let elementId: String?  // The id of the element that was created / updated
}

// MARK: - Registry

/// Central catalogue of all MCP tools available to the local LLM agent.
@MainActor
final class ToolRegistry {
    
    static let shared = ToolRegistry()
    private init() {}
    
    // ──────────────────────────────────────────────
    // MARK: Tool Definitions
    // ──────────────────────────────────────────────
    
    let tools: [MCPTool] = [
        
        // 1. create_element
        MCPTool(
            id: "create_element",
            description: "Create a new diagram element (rectangle, diamond, or text node) on the canvas.",
            parameters: [
                .init(name: "type", type: "string", description: "Element type.", enumValues: ["rectangle", "diamond"]),
                .init(name: "x", type: "number", required: false, description: "X position. Omit to auto-place."),
                .init(name: "y", type: "number", required: false, description: "Y position. Omit to auto-place."),
                .init(name: "width", type: "number", required: false, description: "Width in px. Default 140."),
                .init(name: "height", type: "number", required: false, description: "Height in px. Default 60."),
                .init(name: "label", type: "string", description: "Text label displayed inside the element."),
                .init(name: "backgroundColor", type: "string", required: false, description: "Fill hex color. Default #dbeafe."),
                .init(name: "strokeColor", type: "string", required: false, description: "Border hex color. Default #1e40af."),
            ]
        ),
        
        // 2. update_element
        MCPTool(
            id: "update_element",
            description: "Update properties of an existing element by its id. Use for animation, repositioning, or recoloring.",
            parameters: [
                .init(name: "id", type: "string", description: "The id of the element to update (returned by create_element)."),
                .init(name: "x", type: "number", required: false, description: "New X position."),
                .init(name: "y", type: "number", required: false, description: "New Y position."),
                .init(name: "width", type: "number", required: false, description: "New width."),
                .init(name: "height", type: "number", required: false, description: "New height."),
                .init(name: "label", type: "string", required: false, description: "New label text."),
                .init(name: "backgroundColor", type: "string", required: false, description: "New fill color."),
                .init(name: "strokeColor", type: "string", required: false, description: "New stroke color."),
            ]
        ),
        
        // 3. connect_nodes
        MCPTool(
            id: "connect_nodes",
            description: "Draw an arrow connecting two existing elements by their ids.",
            parameters: [
                .init(name: "from_id", type: "string", description: "Source element id."),
                .init(name: "to_id", type: "string", description: "Target element id."),
                .init(name: "label", type: "string", required: false, description: "Optional label on the arrow."),
                .init(name: "strokeColor", type: "string", required: false, description: "Arrow color. Default #94a3b8."),
                .init(name: "strokeStyle", type: "string", required: false, description: "solid or dashed. Default solid.", enumValues: ["solid", "dashed"]),
            ]
        ),
        
        // 4. bulk_draw
        MCPTool(
            id: "bulk_draw",
            description: "Draw many elements at once. Each item in the array is a create_element or connect_nodes call.",
            parameters: [
                .init(name: "elements", type: "array", description: "Array of tool calls: [{\"name\": \"create_element\", \"params\": {...}}, ...]"),
            ]
        ),
    ]
    
    // ──────────────────────────────────────────────
    // MARK: Manifest for System Prompt (JSON Schema)
    // ──────────────────────────────────────────────
    
    /// Returns a compact JSON-schema-style description suitable for injection into the system prompt.
    func manifestJSON() -> String {
        var lines: [String] = []
        lines.append("[")
        for (i, tool) in tools.enumerated() {
            let comma = (i < tools.count - 1) ? "," : ""
            var paramLines: [String] = []
            for p in tool.parameters {
                var pStr = "      \"\(p.name)\": { \"type\": \"\(p.type)\", \"required\": \(p.required), \"description\": \"\(p.description)\""
                if let ev = p.enumValues {
                    pStr += ", \"enum\": [\(ev.map { "\"\($0)\"" }.joined(separator: ", "))]"
                }
                pStr += " }"
                paramLines.append(pStr)
            }
            lines.append("""
              {
                "name": "\(tool.id)",
                "description": "\(tool.description)",
                "parameters": {
            \(paramLines.joined(separator: ",\n"))
                }
              }\(comma)
            """)
        }
        lines.append("]")
        return lines.joined(separator: "\n")
    }
    
    // ──────────────────────────────────────────────
    // MARK: Execute
    // ──────────────────────────────────────────────
    
    /// Executes a parsed tool call against the given Bridge, returning an observation string.
    func execute(_ call: ToolCall, on bridge: Bridge) -> ToolResult {
        switch call.name {
            
        case "create_element":
            return executeCreateElement(call.params, on: bridge)
            
        case "update_element":
            return executeUpdateElement(call.params, on: bridge)
            
        case "connect_nodes":
            return executeConnectNodes(call.params, on: bridge)
            
        case "bulk_draw":
            return executeBulkDraw(call.params, on: bridge)
            
        default:
            return ToolResult(success: false, message: "Unknown tool '\(call.name)'.", elementId: nil)
        }
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Individual Executors
    // ──────────────────────────────────────────────
    
    private func executeCreateElement(_ params: [String: ToolValue], on bridge: Bridge) -> ToolResult {
        let type = params["type"]?.stringValue ?? "rectangle"
        let label = params["label"]?.stringValue ?? ""
        let bgColor = params["backgroundColor"]?.stringValue ?? "#dbeafe"
        let strokeColor = params["strokeColor"]?.stringValue ?? "#1e40af"
        let w = params["width"]?.doubleValue ?? 140
        let h = params["height"]?.doubleValue ?? 60

        // SmartPlacement handles missing x/y
        let hasExplicitPosition = params["x"]?.doubleValue != nil && params["y"]?.doubleValue != nil
        let rawX = params["x"]?.doubleValue ?? 0
        let rawY = params["y"]?.doubleValue ?? 0
        
        let position: CGPoint
        if hasExplicitPosition {
            position = CGPoint(x: rawX, y: rawY)
        } else {
            position = SmartPlacement.shared.nextPosition(
                for: CGSize(width: w, height: h),
                existingElements: bridge.canvasElements
            )
        }
        
        let element = ExcalidrawElement(
            type: type,
            x: position.x,
            y: position.y,
            width: w,
            height: h,
            label: label,
            strokeColor: strokeColor,
            backgroundColor: bgColor,
            fillStyle: "solid",
            strokeWidth: 2
        )
        
        bridge.addElement(element)
        
        return ToolResult(
            success: true,
            message: "\(type) '\(label)' created at (\(Int(position.x)), \(Int(position.y))) with id=\(element.id).",
            elementId: element.id
        )
    }
    
    private func executeUpdateElement(_ params: [String: ToolValue], on bridge: Bridge) -> ToolResult {
        guard let id = params["id"]?.stringValue else {
            return ToolResult(success: false, message: "Missing required parameter 'id'.", elementId: nil)
        }
        guard let index = bridge.canvasElements.firstIndex(where: { $0.id == id }) else {
            return ToolResult(success: false, message: "Element with id '\(id)' not found.", elementId: nil)
        }
        
        var el = bridge.canvasElements[index]
        if let x = params["x"]?.doubleValue { el.x = x }
        if let y = params["y"]?.doubleValue { el.y = y }
        if let w = params["width"]?.doubleValue { el.width = w }
        if let h = params["height"]?.doubleValue { el.height = h }
        if let label = params["label"]?.stringValue { el.label = label }
        if let bg = params["backgroundColor"]?.stringValue { el.backgroundColor = bg }
        if let sc = params["strokeColor"]?.stringValue { el.strokeColor = sc }
        
        bridge.replaceElement(at: index, with: el)
        
        return ToolResult(
            success: true,
            message: "Element '\(el.label ?? id)' updated.",
            elementId: id
        )
    }
    
    private func executeConnectNodes(_ params: [String: ToolValue], on bridge: Bridge) -> ToolResult {
        guard let fromId = params["from_id"]?.stringValue,
              let toId = params["to_id"]?.stringValue else {
            return ToolResult(success: false, message: "Missing 'from_id' or 'to_id'.", elementId: nil)
        }
        
        guard let fromEl = bridge.canvasElements.first(where: { $0.id == fromId }),
              let toEl = bridge.canvasElements.first(where: { $0.id == toId }) else {
            return ToolResult(success: false, message: "One or both nodes not found (from=\(fromId), to=\(toId)).", elementId: nil)
        }
        
        let label = params["label"]?.stringValue
        let color = params["strokeColor"]?.stringValue ?? "#94a3b8"
        let style = params["strokeStyle"]?.stringValue ?? "solid"
        
        // Compute arrow start (bottom-center of source) -> end (top-center of target)
        let startX = (fromEl.x ?? 0) + (fromEl.width ?? 140) / 2
        let startY = (fromEl.y ?? 0) + (fromEl.height ?? 60)
        let endX = (toEl.x ?? 0) + (toEl.width ?? 140) / 2
        let endY = toEl.y ?? 0
        
        let arrow = ExcalidrawElement(
            type: "arrow",
            x: startX,
            y: startY,
            width: abs(endX - startX),
            height: abs(endY - startY),
            label: label,
            strokeColor: color,
            strokeWidth: 2,
            strokeStyle: style,
            points: [[0, 0], [endX - startX, endY - startY]]
        )
        
        bridge.addElement(arrow)
        
        let fromLabel = fromEl.label ?? fromId
        let toLabel = toEl.label ?? toId
        return ToolResult(
            success: true,
            message: "Arrow from '\(fromLabel)' to '\(toLabel)' created with id=\(arrow.id).",
            elementId: arrow.id
        )
    }
    
    private func executeBulkDraw(_ params: [String: ToolValue], on bridge: Bridge) -> ToolResult {
        guard let elements = params["elements"]?.arrayValue else {
            return ToolResult(success: false, message: "Missing or invalid 'elements' array.", elementId: nil)
        }
        
        var results: [String] = []
        
        for item in elements {
            guard let obj = item.objectValue,
                  let nameVal = obj["name"]?.stringValue,
                  let paramsObj = obj["params"]?.objectValue else {
                results.append("Skipped invalid entry.")
                continue
            }
            
            let subCall = ToolCall(name: nameVal, params: paramsObj)
            let result = execute(subCall, on: bridge)
            results.append(result.message)
        }
        
        return ToolResult(
            success: true,
            message: "Bulk draw completed (\(results.count) operations): " + results.joined(separator: " | "),
            elementId: nil
        )
    }
}
