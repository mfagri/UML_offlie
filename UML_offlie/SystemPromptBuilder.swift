//
//  SystemPromptBuilder.swift
//  UML_offlie
//
//  Constructs system prompts optimized for small on-device LLMs (1B–3B params).
//  Smaller models need SHORT, DIRECT instructions with concrete examples.
//

import Foundation

@MainActor
struct SystemPromptBuilder {
    
    // ──────────────────────────────────────────────
    // MARK: - Level 1: Agentic Prompt (tool-calling)
    // ──────────────────────────────────────────────
    
    /// Full agentic prompt with tool manifest.
    /// Used on first attempt — works well with 3B+ models.
    static func build() -> String {
        let manifest = ToolRegistry.shared.manifestJSON()
        
        return """
        You are a diagram drawing bot. Reply ONLY with JSON.

        TOOLS:
        \(manifest)

        FORMAT — reply with exactly ONE JSON object per turn:
        {"thought":"...","tool_call":{"name":"create_element","params":{...}}}

        When done:
        {"thought":"done","tool_call":null,"done":true}

        EXAMPLE — User says "Login flow":
        {"thought":"box","tool_call":{"name":"create_element","params":{"type":"rectangle","label":"Login Page","backgroundColor":"#dbeafe","strokeColor":"#1e40af"}}}

        NO explanations. NO markdown. ONLY JSON.
        """
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Level 2: Simple One-Shot Array Prompt
    // ──────────────────────────────────────────────
    
    /// Ultra-simple prompt that asks for a plain JSON array.
    /// Used as retry when the agentic format fails.
    /// Maximizes chance of getting parseable JSON from 1B models.
    static func buildSimple() -> String {
        return """
        Output a JSON array of diagram boxes and arrows. No explanation, no text, ONLY the JSON array.

        Example for "Login flow":
        [{"type":"rectangle","x":200,"y":100,"width":140,"height":60,"label":"Login Page","backgroundColor":"#dbeafe","strokeColor":"#1e40af"},{"type":"rectangle","x":200,"y":240,"width":140,"height":60,"label":"Validate","backgroundColor":"#fef9c3","strokeColor":"#854d0e"},{"type":"arrow","x":270,"y":160,"width":0,"height":80,"points":[[0,0],[0,80]],"strokeColor":"#94a3b8"},{"type":"rectangle","x":200,"y":380,"width":140,"height":60,"label":"Dashboard","backgroundColor":"#dcfce7","strokeColor":"#166534"},{"type":"arrow","x":270,"y":300,"width":0,"height":80,"points":[[0,0],[0,80]],"strokeColor":"#94a3b8"}]

        Types: "rectangle", "diamond", "arrow". Space boxes 140px apart vertically. Output ONLY the JSON array, nothing else.
        """
    }
    
    /// Builds the observation message fed back into the conversation after tool execution.
    static func observationMessage(_ result: ToolResult) -> String {
        return "Observation: \(result.message)"
    }
}
