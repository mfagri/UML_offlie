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

// MARK: - MCP Controller

@MainActor
final class MCPController: ObservableObject {
    
    // MARK: Published State
    
    @Published var state: AgentState = .idle
    @Published var turnCount: Int = 0
    @Published var agentThoughts: [String] = []
    @Published var fallbackLevel: Int = 0  // 0 = not started, 1/2/3 = which level succeeded
    
    // MARK: Dependencies
    
    private let modelManager = ModelManager.shared
    private let toolRegistry = ToolRegistry.shared
    private let logger = LogManager.shared
    
    private let maxTurns = 8
    private let tokensPerTurn = 384
    
    // MARK: - Public API
    
    /// Runs the 3-level fallback chain. The user ALWAYS gets a diagram.
    func run(prompt: String, on bridge: Bridge) async {
        guard state == .idle || state == .done || isErrorState else {
            logger.addLog("Agent already running", category: "MCP", type: .warning)
            return
        }
        
        state = .thinking
        turnCount = 0
        agentThoughts = []
        fallbackLevel = 0
        
        logger.addLog("Agent started for: \"\(prompt)\"", category: "MCP")
        
        // ═══ Level 1: Agentic Loop ═══
        logger.addLog("Trying Level 1 — Agentic tool-calling…", category: "MCP")
        let level1Success = await tryAgenticLoop(prompt: prompt, on: bridge)
        
        if level1Success && bridge.canvasElements.count > 0 {
            fallbackLevel = 1
            logger.addLog("Level 1 succeeded with \(bridge.canvasElements.count) elements.", category: "MCP", type: .success)
            state = .done
            return
        }
        
        // ═══ Level 2: Simple One-Shot JSON Array ═══
        logger.addLog("Level 1 failed — trying Level 2 (simple JSON array)…", category: "MCP", type: .warning)
        let level2Success = await trySimpleOneShot(prompt: prompt, on: bridge)
        
        if level2Success && bridge.canvasElements.count > 0 {
            fallbackLevel = 2
            logger.addLog("Level 2 succeeded with \(bridge.canvasElements.count) elements.", category: "MCP", type: .success)
            state = .done
            return
        }
        
        // ═══ Level 3: Deterministic Template ═══
        logger.addLog("Level 2 failed — using Level 3 (deterministic template).", category: "MCP", type: .warning)
        let elements = DiagramTemplates.shared.generate(for: prompt)
        bridge.updateScene(with: elements)
        fallbackLevel = 3
        logger.addLog("Level 3 generated \(elements.count) elements from template.", category: "MCP", type: .success)
        agentThoughts.append("[Template] Generated diagram for: \(prompt)")
        state = .done
    }
    
    /// Resets the controller to idle.
    func reset() {
        state = .idle
        turnCount = 0
        agentThoughts = []
        fallbackLevel = 0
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
                maxTokens: 512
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
