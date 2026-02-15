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
        You are a diagram bot. You MUST create MANY elements (5+ boxes and arrows) to form a complete diagram.
        Reply ONLY JSON. One JSON object per turn. Use create_element to add NEW boxes. Use connect_nodes to add arrows.
        NEVER update the same element. Always CREATE NEW elements.

        TOOLS:
        \(manifest)

        FORMAT:
        {"thought":"what to draw","tool_call":{"name":"create_element","params":{...}}}

        When finished (after 5+ elements):
        {"thought":"done","tool_call":null,"done":true}

        RULES:
        - Create at least 5 different boxes using create_element
        - Then connect them with arrows using connect_nodes
        - Each call should create a NEW element, never update old ones
        - Use different colors: blue=#dbeafe, yellow=#fef9c3, green=#dcfce7, red=#fee2e2

        EXAMPLE turn 1: {"thought":"user box","tool_call":{"name":"create_element","params":{"type":"rectangle","label":"User","backgroundColor":"#dbeafe","strokeColor":"#1e40af"}}}
        EXAMPLE turn 2: {"thought":"server box","tool_call":{"name":"create_element","params":{"type":"rectangle","label":"Server","backgroundColor":"#dcfce7","strokeColor":"#166534"}}}
        EXAMPLE turn 3: {"thought":"database box","tool_call":{"name":"create_element","params":{"type":"rectangle","label":"Database","backgroundColor":"#fef9c3","strokeColor":"#854d0e"}}}

        NO text. NO markdown. ONLY JSON.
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
        Output ONLY a compact JSON array. NO newlines, NO spaces, NO explanation. One single line.
        Create 5+ boxes with arrows between them.

        Example:
        [{"type":"rectangle","x":200,"y":80,"width":160,"height":60,"label":"Login Page","backgroundColor":"#dbeafe","strokeColor":"#1e40af"},{"type":"arrow","x":280,"y":140,"width":0,"height":60,"points":[[0,0],[0,60]],"strokeColor":"#94a3b8"},{"type":"rectangle","x":200,"y":200,"width":160,"height":60,"label":"Validate","backgroundColor":"#fef9c3","strokeColor":"#854d0e"},{"type":"arrow","x":280,"y":260,"width":0,"height":60,"points":[[0,0],[0,60]],"strokeColor":"#94a3b8"},{"type":"rectangle","x":200,"y":320,"width":160,"height":60,"label":"Dashboard","backgroundColor":"#dcfce7","strokeColor":"#166534"}]

        RULES: Types are "rectangle","diamond","arrow". Space boxes 120px apart. Output ONLY the JSON array on ONE line, no formatting.
        """
    }
    
    /// Builds the observation message fed back into the conversation after tool execution.
    static func observationMessage(_ result: ToolResult) -> String {
        return "Observation: \(result.message)"
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Refinement Prompt
    // ──────────────────────────────────────────────
    
    /// Prompt used to ask the LLM to improve an existing diagram.
    /// Shows what's already on canvas and asks for MORE elements.
    static func buildRefinement(
        originalPrompt: String,
        currentLabels: [String],
        improvements: String
    ) -> String {
        let labelList = currentLabels.joined(separator: ", ")
        return """
        You already drew these boxes: \(labelList).
        The diagram is about: \(originalPrompt).

        It needs improvement: \(improvements)

        Output ONLY a compact JSON array of NEW elements to ADD. Do NOT repeat existing boxes.
        Add decision diamonds, new boxes at DIFFERENT x positions (use x:400 or x:500), and labeled arrows.

        Example of good additions:
        [{"type":"diamond","x":400,"y":200,"width":140,"height":100,"label":"Valid?","backgroundColor":"#fef9c3","strokeColor":"#854d0e"},{"type":"rectangle","x":500,"y":350,"width":160,"height":60,"label":"Error Handler","backgroundColor":"#fee2e2","strokeColor":"#991b1b"},{"type":"arrow","x":470,"y":300,"width":100,"height":50,"points":[[0,0],[100,50]],"strokeColor":"#ef4444","label":"No"}]

        Output ONLY the JSON array, nothing else.
        """
    }
}
