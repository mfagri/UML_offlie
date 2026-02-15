//
//  MCPController.swift
//  UML_offlie
//
//  The Agentic Loop with a 3-level fallback chain that GUARANTEES
//  the user always sees a diagram, even if the LLM can't produce JSON.
//
//  Fallback chain:
//    Level 1: Agentic tool-calling loop (best for 3B+ models)
//    Level 2: Simple one-shot JSON array (best for 1B models)
//    Level 3: Deterministic template generator (always works)
//

import Foundation
import SwiftUI

// MARK: - Agent State

enum AgentState: Equatable {
    case idle
    case thinking           // LLM is generating
    case executing          // Tool call is being executed
    case observing          // Result is being fed back
    case done               // Agent declared done
    case error(String)
}

// MARK: - Generation Phase (user-facing)

enum GenerationPhase: Equatable {
    case idle
    case loadingModel
    case analyzing
    case creatingDiagram(level: Int)   // 1, 2, or 3
    case parsingResult
    case refining(pass: Int, total: Int)
    case finishing
    case done(elementCount: Int)
    case failed(String)
    
    var label: String {
        switch self {
        case .idle:                      return ""
        case .loadingModel:              return "Loading AI model…"
        case .analyzing:                 return "Analyzing your request…"
        case .creatingDiagram(let l):    return l == 1 ? "Creating diagram (agentic)…" : l == 2 ? "Creating diagram…" : "Building from template…"
        case .parsingResult:             return "Parsing diagram data…"
        case .refining(let p, let t):    return "Improving diagram (\(p)/\(t))…"
        case .finishing:                 return "Finalizing layout…"
        case .done(let n):               return "Done — \(n) elements"
        case .failed(let msg):           return "Error: \(msg)"
        }
    }
    
    var icon: String {
        switch self {
        case .idle:              return "circle"
        case .loadingModel:      return "arrow.down.circle"
        case .analyzing:         return "brain"
        case .creatingDiagram:   return "wand.and.stars"
        case .parsingResult:     return "doc.text.magnifyingglass"
        case .refining:          return "arrow.triangle.2.circlepath"
        case .finishing:         return "checkmark.circle"
        case .done:              return "checkmark.seal.fill"
        case .failed:            return "exclamationmark.triangle"
        }
    }
    
    var isActive: Bool {
        switch self { case .idle, .done, .failed: return false; default: return true }
    }
}

// MARK: - MCP Controller

@MainActor
final class MCPController: ObservableObject {
    
    // MARK: Published State
    
    @Published var state: AgentState = .idle
    @Published var phase: GenerationPhase = .idle
    @Published var turnCount: Int = 0
    @Published var agentThoughts: [String] = []
    @Published var fallbackLevel: Int = 0  // 0 = not started, 1/2/3 = which level succeeded
    
    /// The last prompt used to generate — needed for "Improve" button
    @Published private(set) var lastPrompt: String = ""
    
    // MARK: Dependencies
    
    private let modelManager = ModelManager.shared
    private let toolRegistry = ToolRegistry.shared
    private let logger = LogManager.shared
    
    private let maxTurns = 8
    private let tokensPerTurn = 384
    /// Minimum elements for L1/L2 to be considered a real diagram (not just 1 box)
    private let minDiagramElements = 4
    /// Maximum refinement passes to improve diagram quality
    private let maxRefinements = 2
    /// Minimum quality score (0-100) to accept without refinement
    private let qualityThreshold = 40
    
    // MARK: - Public API
    
    /// Runs the 3-level fallback chain. The user ALWAYS gets a diagram.
    func run(prompt: String, on bridge: Bridge) async {
        guard state == .idle || state == .done || isErrorState else {
            logger.addLog("Agent already running", category: "MCP", type: .warning)
            return
        }
        
        state = .thinking
        phase = .loadingModel
        turnCount = 0
        agentThoughts = []
        fallbackLevel = 0
        
        logger.addLog("Agent started for: \"\(prompt)\"", category: "MCP")
        lastPrompt = prompt
        
        // ═══ Level 1: Agentic Loop ═══
        phase = .analyzing
        logger.addLog("Trying Level 1 — Agentic tool-calling…", category: "MCP")
        let level1Success = await tryAgenticLoop(prompt: prompt, on: bridge)
        
        if level1Success && bridge.canvasElements.count >= minDiagramElements {
            fallbackLevel = 1
            phase = .finishing
            logger.addLog("Level 1 succeeded with \(bridge.canvasElements.count) elements.", category: "MCP", type: .success)
            state = .done
            phase = .done(elementCount: bridge.canvasElements.count)
            return
        }
        
        // L1 produced too few elements — clear and try next level
        if bridge.canvasElements.count > 0 && bridge.canvasElements.count < minDiagramElements {
            logger.addLog("Level 1 only made \(bridge.canvasElements.count) element(s) — not enough for a diagram, clearing.", category: "MCP", type: .warning)
            bridge.clearCanvas()
        }
        
        // ═══ Level 2: Simple One-Shot JSON Array ═══
        phase = .creatingDiagram(level: 2)
        logger.addLog("Level 1 failed — trying Level 2 (simple JSON array)…", category: "MCP", type: .warning)
        bridge.clearCanvas()  // ensure clean slate before L2
        let level2Success = await trySimpleOneShot(prompt: prompt, on: bridge)
        
        if level2Success && bridge.canvasElements.count >= minDiagramElements {
            // ── Refinement loop: keep improving until quality is good enough ──
            phase = .parsingResult
            let score = diagramQualityScore(bridge.canvasElements)
            logger.addLog("Level 2 initial quality: \(score)/100", category: "MCP")
            
            if score < qualityThreshold {
                await refineCurrentDiagram(prompt: prompt, on: bridge)
            }
            
            phase = .finishing
            fallbackLevel = 2
            logger.addLog("Level 2 succeeded with \(bridge.canvasElements.count) elements.", category: "MCP", type: .success)
            state = .done
            phase = .done(elementCount: bridge.canvasElements.count)
            return
        }
        
        // L2 produced too few elements — clear and use templates
        if bridge.canvasElements.count > 0 && bridge.canvasElements.count < minDiagramElements {
            logger.addLog("Level 2 only made \(bridge.canvasElements.count) element(s) — not enough, clearing.", category: "MCP", type: .warning)
            bridge.clearCanvas()
        }
        
        // ═══ Level 3: Deterministic Template ═══
        phase = .creatingDiagram(level: 3)
        logger.addLog("Level 2 failed — using Level 3 (deterministic template).", category: "MCP", type: .warning)
        bridge.clearCanvas()  // ensure clean slate before L3
        let elements = DiagramTemplates.shared.generate(for: prompt)
        bridge.updateScene(with: elements)
        fallbackLevel = 3
        logger.addLog("Level 3 generated \(elements.count) elements from template.", category: "MCP", type: .success)
        agentThoughts.append("[Template] Generated diagram for: \(prompt)")
        state = .done
        phase = .done(elementCount: elements.count)
    }
    
    /// Resets the controller to idle.
    func reset() {
        state = .idle
        phase = .idle
        turnCount = 0
        agentThoughts = []
        fallbackLevel = 0
    }
    
    /// User-triggered improvement: runs refinement on the current diagram.
    func improve(on bridge: Bridge) async {
        guard !lastPrompt.isEmpty, bridge.canvasElements.count >= minDiagramElements else {
            logger.addLog("Nothing to improve — generate a diagram first.", category: "MCP", type: .warning)
            return
        }
        guard state == .idle || state == .done || isErrorState else {
            logger.addLog("Agent already running", category: "MCP", type: .warning)
            return
        }
        
        state = .thinking
        let scoreBefore = diagramQualityScore(bridge.canvasElements)
        logger.addLog("User requested improvement (current score: \(scoreBefore)/100)", category: "MCP")
        
        // Force refinement regardless of current quality threshold
        let savedThreshold = qualityThreshold
        // We temporarily use 100 so refinement always runs
        await forceRefine(prompt: lastPrompt, on: bridge, passes: 2)
        
        let scoreAfter = diagramQualityScore(bridge.canvasElements)
        phase = .done(elementCount: bridge.canvasElements.count)
        state = .done
        logger.addLog("Improvement done: \(scoreBefore) → \(scoreAfter)/100, \(bridge.canvasElements.count) elements", category: "MCP", type: .success)
    }
    
    /// Runs refinement unconditionally for the given number of passes.
    private func forceRefine(prompt: String, on bridge: Bridge, passes: Int) async {
        for pass in 1...passes {
            phase = .refining(pass: pass, total: passes)
            agentThoughts.append("[Improve-\(pass)] User-requested refinement")
            
            let currentNodes = bridge.canvasElements
                .filter { ["rectangle", "diamond"].contains($0.type) }
                .compactMap { $0.label }
            
            let improvements = suggestImprovements(bridge.canvasElements)
            let refinementPrompt = SystemPromptBuilder.buildRefinement(
                originalPrompt: prompt,
                currentLabels: currentNodes,
                improvements: improvements
            )
            
            do {
                let rawOutput = try await modelManager.generateWithContext(
                    systemPrompt: refinementPrompt,
                    messages: [ChatMessage(role: .user, content: "Add more detail to this \(prompt) diagram. \(improvements)")],
                    maxTokens: 1024
                )
                
                let tempBridge = Bridge()
                tempBridge.handleLLMOutput(rawOutput)
                
                if tempBridge.canvasElements.count >= 2 {
                    var merged = bridge.canvasElements
                    let existingLabels = Set(merged.compactMap { $0.label?.lowercased() })
                    
                    for newEl in tempBridge.canvasElements {
                        // Skip duplicates (same label already exists)
                        if let label = newEl.label?.lowercased(), existingLabels.contains(label) { continue }
                        // Skip arrows — reLayoutAll will rebuild them from topology
                        if newEl.type == "arrow" { continue }
                        merged.append(newEl)
                    }
                    // Also grab new arrows so topology detection can use them
                    let newArrows = tempBridge.canvasElements.filter { $0.type == "arrow" }
                    merged.append(contentsOf: newArrows)
                    
                    if merged.count > 80 { merged = Array(merged.prefix(80)) }
                    bridge.updateScene(with: merged)
                    bridge.reLayoutAll()
                    logger.addLog("Improve pass \(pass): merged to \(bridge.canvasElements.count) elements (re-laid out)", category: "MCP", type: .success)
                }
            } catch {
                logger.addLog("Improve pass \(pass) error: \(error.localizedDescription)", category: "MCP", type: .error)
                return
            }
        }
    }
    
    // MARK: - Level 1: Agentic Loop
    
    /// Attempts the multi-turn agentic tool-calling loop.
    /// Returns true if at least one tool call was successfully executed.
    private func tryAgenticLoop(prompt: String, on bridge: Bridge) async -> Bool {
        var conversation: [ChatMessage] = [
            ChatMessage(role: .user, content: prompt)
        ]
        let systemPrompt = SystemPromptBuilder.build()
        var successfulCalls = 0
        
        while turnCount < maxTurns {
            turnCount += 1
            state = .thinking
            phase = .creatingDiagram(level: 1)
            
            do {
                let rawOutput = try await modelManager.generateWithContext(
                    systemPrompt: systemPrompt,
                    messages: conversation,
                    maxTokens: tokensPerTurn
                )
                
                logger.addLog("L1 Turn \(turnCount) — \(rawOutput.count) chars", category: "MCP")
                
                guard let response = parseAgentResponse(rawOutput) else {
                    // If first turn fails to parse, abort Level 1 immediately
                    if turnCount == 1 {
                        logger.addLog("L1: First turn not JSON — aborting Level 1", category: "MCP", type: .warning)
                        return false
                    }
                    // If later turns fail, we may have already drawn some elements
                    break
                }
                
                if let thought = response.thought, !thought.isEmpty {
                    agentThoughts.append("[L1-\(turnCount)] \(thought)")
                    logger.addLog("Thought: \(thought)", category: "MCP")
                }
                
                if response.done == true || response.tool_call == nil {
                    // Final layout pass
                    var elements = bridge.canvasElements
                    SmartPlacement.shared.resolveOverlaps(&elements)
                    SmartPlacement.shared.autoConnect(&elements)
                    bridge.updateScene(with: elements)
                    return successfulCalls > 0
                }
                
                guard let toolCall = response.tool_call else { break }
                
                state = .executing
                let result = toolRegistry.execute(toolCall, on: bridge)
                logger.addLog(result.message, category: "MCP", type: result.success ? .success : .error)
                
                if result.success { successfulCalls += 1 }
                
                state = .observing
                conversation.append(ChatMessage(role: .assistant, content: rawOutput))
                conversation.append(ChatMessage(role: .user, content: SystemPromptBuilder.observationMessage(result)))
                
                if conversation.count > 12 {
                    let first = conversation[0]
                    conversation = [first] + Array(conversation.suffix(8))
                }
                
            } catch {
                logger.addLog("L1 error: \(error.localizedDescription)", category: "MCP", type: .error)
                return successfulCalls > 0
            }
        }
        
        return successfulCalls > 0
    }
    
    // MARK: - Level 2: Simple One-Shot
    
    /// Attempts a single LLM call with a much simpler "output a JSON array" prompt.
    /// Returns true if valid elements were parsed.
    private func trySimpleOneShot(prompt: String, on bridge: Bridge) async -> Bool {
        let systemPrompt = SystemPromptBuilder.buildSimple()
        let messages = [ChatMessage(role: .user, content: prompt)]
        
        do {
            let rawOutput = try await modelManager.generateWithContext(
                systemPrompt: systemPrompt,
                messages: messages,
                maxTokens: 1024
            )
            
            logger.addLog("L2: Got \(rawOutput.count) chars", category: "MCP")
            
            // Try to parse as JSON array via the legacy Bridge parser
            bridge.handleLLMOutput(rawOutput)
            
            return bridge.canvasElements.count > 0
            
        } catch {
            logger.addLog("L2 error: \(error.localizedDescription)", category: "MCP", type: .error)
            return false
        }
    }
    
    // MARK: - Helpers
    
    private var isErrorState: Bool {
        if case .error = state { return true }
        return false
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Diagram Quality Scoring
    // ──────────────────────────────────────────────
    
    /// Scores a diagram 0-100 based on richness, variety, and structure.
    /// Higher = better. Used to decide if refinement is needed.
    private func diagramQualityScore(_ elements: [ExcalidrawElement]) -> Int {
        var score = 0
        
        let nodes = elements.filter { ["rectangle", "diamond"].contains($0.type) }
        let arrows = elements.filter { $0.type == "arrow" }
        let diamonds = elements.filter { $0.type == "diamond" }
        let labeledArrows = arrows.filter { $0.label != nil && !($0.label?.isEmpty ?? true) }
        
        // 1. Node count (0-25 pts): 6+ nodes is great
        score += min(25, nodes.count * 4)
        
        // 2. Arrow count (0-15 pts): good diagrams have connections
        score += min(15, arrows.count * 3)
        
        // 3. Has diamonds / decision nodes (0-15 pts): branching = better
        score += min(15, diamonds.count * 8)
        
        // 4. Labeled arrows (0-10 pts): arrows with labels ("yes", "no", etc.) show detail
        score += min(10, labeledArrows.count * 5)
        
        // 5. Horizontal variety (0-15 pts): not just a single vertical column
        let uniqueX = Set(nodes.compactMap { $0.x.map { Int($0 / 80) } })
        score += min(15, (uniqueX.count - 1) * 8) // 1 column = 0pts, 2+ = points
        
        // 6. Color variety (0-10 pts): using different colors
        let uniqueColors = Set(nodes.compactMap { $0.backgroundColor })
        score += min(10, (uniqueColors.count - 1) * 4)
        
        // 7. Label length (0-10 pts): descriptive labels are better
        let avgLabelLen = nodes.compactMap { $0.label?.count }.reduce(0, +) / max(1, nodes.count)
        score += min(10, avgLabelLen / 2)
        
        return min(100, max(0, score))
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Iterative Refinement
    // ──────────────────────────────────────────────
    
    /// Takes the current diagram and asks the LLM to add more elements to improve it.
    /// Runs up to maxRefinements passes, each time showing the LLM what's on canvas.
    private func refineCurrentDiagram(prompt: String, on bridge: Bridge) async {
        for pass in 1...maxRefinements {
            let currentScore = diagramQualityScore(bridge.canvasElements)
            if currentScore >= qualityThreshold {
                logger.addLog("Refinement pass \(pass): quality \(currentScore)/100 ≥ threshold — done.", category: "MCP", type: .success)
                return
            }
            
            logger.addLog("Refinement pass \(pass)/\(maxRefinements): quality \(currentScore)/100 — asking LLM to improve…", category: "MCP")
            state = .thinking
            phase = .refining(pass: pass, total: maxRefinements)
            agentThoughts.append("[Refine-\(pass)] Improving diagram (score: \(currentScore)/100)")
            
            // Build a description of what's currently on canvas
            let currentNodes = bridge.canvasElements
                .filter { ["rectangle", "diamond"].contains($0.type) }
                .compactMap { $0.label }
            
            let improvements = suggestImprovements(bridge.canvasElements)
            let refinementPrompt = SystemPromptBuilder.buildRefinement(
                originalPrompt: prompt,
                currentLabels: currentNodes,
                improvements: improvements
            )
            
            do {
                let rawOutput = try await modelManager.generateWithContext(
                    systemPrompt: refinementPrompt,
                    messages: [ChatMessage(role: .user, content: "Add more detail to this \(prompt) diagram. \(improvements)")],
                    maxTokens: 1024
                )
                
                logger.addLog("Refine pass \(pass): got \(rawOutput.count) chars", category: "MCP")
                
                // Parse the new elements
                let tempBridge = Bridge()
                tempBridge.handleLLMOutput(rawOutput)
                
                if tempBridge.canvasElements.count >= 2 {
                    // Merge: keep existing elements + add new ones
                    var merged = bridge.canvasElements
                    let existingLabels = Set(merged.compactMap { $0.label?.lowercased() })
                    
                    for newEl in tempBridge.canvasElements {
                        // Skip duplicates (same label already exists)
                        if let label = newEl.label?.lowercased(), existingLabels.contains(label) {
                            continue
                        }
                        // Skip arrows — reLayoutAll will rebuild from topology
                        if newEl.type == "arrow" { continue }
                        merged.append(newEl)
                    }
                    // Also grab new arrows for topology detection
                    let newArrows = tempBridge.canvasElements.filter { $0.type == "arrow" }
                    merged.append(contentsOf: newArrows)
                    
                    // Cap at max elements
                    if merged.count > 80 { merged = Array(merged.prefix(80)) }
                    
                    bridge.updateScene(with: merged)
                    bridge.reLayoutAll()
                    logger.addLog("Refine pass \(pass): merged to \(bridge.canvasElements.count) elements (re-laid out)", category: "MCP", type: .success)
                } else {
                    logger.addLog("Refine pass \(pass): LLM returned too few new elements — skipping", category: "MCP", type: .warning)
                }
                
            } catch {
                logger.addLog("Refine pass \(pass) error: \(error.localizedDescription)", category: "MCP", type: .error)
                return
            }
        }
    }
    
    /// Analyzes current diagram and suggests what's missing.
    private func suggestImprovements(_ elements: [ExcalidrawElement]) -> String {
        var suggestions: [String] = []
        
        let nodes = elements.filter { ["rectangle", "diamond"].contains($0.type) }
        let diamonds = elements.filter { $0.type == "diamond" }
        let arrows = elements.filter { $0.type == "arrow" }
        let labeledArrows = arrows.filter { $0.label != nil && !($0.label?.isEmpty ?? true) }
        let uniqueX = Set(nodes.compactMap { $0.x.map { Int($0 / 80) } })
        
        if diamonds.isEmpty {
            suggestions.append("Add diamond decision nodes with Yes/No branches")
        }
        if labeledArrows.isEmpty {
            suggestions.append("Add labels on arrows like 'request', 'response', 'sends data'")
        }
        if uniqueX.count <= 1 {
            suggestions.append("Add nodes at different x positions to create branching")
        }
        if nodes.count < 6 {
            suggestions.append("Add more boxes for sub-components")
        }
        
        return suggestions.isEmpty ? "Add more detail and structure." : suggestions.joined(separator: ". ") + "."
    }
    
    // ──────────────────────────────────────────────
    // MARK: Parse Agent Response
    // ──────────────────────────────────────────────
    
    private func parseAgentResponse(_ raw: String) -> AgentResponse? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Quick check: if it doesn't contain a { at all, it's definitely not JSON
        guard trimmed.contains("{") else { return nil }
        
        // Strategy 1: Direct decode
        if let data = trimmed.data(using: .utf8),
           let resp = try? JSONDecoder().decode(AgentResponse.self, from: data) {
            return resp
        }
        
        // Strategy 2: Extract from markdown fences
        let fencePattern = "```(?:json)?\\s*(\\{.*?\\})\\s*```"
        if let regex = try? NSRegularExpression(pattern: fencePattern, options: .dotMatchesLineSeparators),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw) {
            let jsonStr = String(raw[range])
            if let data = jsonStr.data(using: .utf8),
               let resp = try? JSONDecoder().decode(AgentResponse.self, from: data) {
                return resp
            }
        }
        
        // Strategy 3: First { to last }
        if let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}") {
            var jsonStr = String(raw[start...end])
            jsonStr = jsonStr.replacingOccurrences(of: ",\\s*\\}", with: "}", options: .regularExpression)
            jsonStr = jsonStr.replacingOccurrences(of: ",\\s*\\]", with: "]", options: .regularExpression)
            
            if let data = jsonStr.data(using: .utf8),
               let resp = try? JSONDecoder().decode(AgentResponse.self, from: data) {
                return resp
            }
        }
        
        return nil
    }
}
