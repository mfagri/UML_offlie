//
//  ContentView.swift
//  UML_offlie
//
//  Created on October 14, 2025.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var modelManager = ModelManager.shared
    @StateObject private var bridge = Bridge()
    @StateObject private var mcpController = MCPController()
    
    @State private var prompt: String = ""
    /// Chat messages — capped to limit memory usage
    @State private var messages: [ChatMessage] = []
    /// Max messages to keep in memory
    private static let maxMessages = 20
    @State private var isDrawing: Bool = false
    
    // Tools State
    @State private var selectedTool: Tool = .cursor
    
    enum Tool: String, CaseIterable {
        case cursor = "cursorarrow"
        case rectangle = "rectangle"
        case diamond = "diamond"
        case arrow = "arrow.right" // Fixed: 'arrow' is not a valid symbol
        case text = "text.cursor"
    }
    
    var body: some View {
        ZStack(alignment: .top) {
            // MARK: - Layer 0: Background & Canvas
            Color(hex: "f6f6f8") // background-light
                .edgesIgnoringSafeArea(.all)
            
            // Grid Pattern (Custom Shape)
            GridPattern(spacing: 40)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
                .edgesIgnoringSafeArea(.all)
                
            // Native SwiftUI Canvas
            NativeCanvasView(elements: bridge.canvasElements)
                .edgesIgnoringSafeArea(.all)
                .opacity(0.95) // Slight transparency for grid to show through if needed, or remove
            
            // MARK: - Layer 1: Top Navigation
            HStack {
                // Back Button
                Button(action: {}) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: "475569")) // slate-600
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.5))
                        .clipShape(Circle())
                }
                
                Text("Canvas 1")
                    .font(.system(size: 20, weight: .semibold, design: .default)) // Inter-like
                    .foregroundColor(Color(hex: "0f172a")) // slate-900
                    .padding(.leading, 8)
                
                Spacer()
                
                // On-Device AI Badge
                HStack(spacing: 6) {
                    Image(systemName: modelManager.isModelLoaded ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: 14))
                        .foregroundColor(modelManager.isModelLoaded ? Color(hex: "059669") : .orange) // emerald-600
                    
                    if modelManager.isModelLoaded {
                        Text("ON-DEVICE AI")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.5)
                            .foregroundColor(Color(hex: "047857")) // emerald-700
                    } else {
                        Text("LOADING...")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.5)
                            .foregroundColor(.orange)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(hex: "d1fae5").opacity(0.5)) // emerald-100
                .cornerRadius(20)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(Color(hex: "a7f3d0").opacity(0.5), lineWidth: 1) // emerald-200
                )
            }
            .padding(.horizontal, 24)
            .padding(.top, 10) // Adjust for safe area
            .padding(.bottom, 16)
            .background(
                LinearGradient(colors: [
                    Color(hex: "f6f6f8").opacity(0.9),
                    Color(hex: "f6f6f8").opacity(0.0)
                ], startPoint: .top, endPoint: .bottom)
            )
            
            // MARK: - Layer 2: Floating Tools (Left)
            VStack(spacing: 12) {
                // Pointer
                ToolButton(icon: "cursorarrow", isSelected: selectedTool == .cursor) { selectedTool = .cursor }
                // Pen (Edit) - Primary Color
                Button(action: {}) {
                    Image(systemName: "pencil")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color(hex: "2b4bee")) // Primary Blue
                        .clipShape(Circle())
                        .shadow(color: Color(hex: "2b4bee").opacity(0.3), radius: 8, x: 0, y: 4)
                        .scaleEffect(1.1)
                }
                // Box
                ToolButton(icon: "square", isSelected: selectedTool == .rectangle) { selectedTool = .rectangle }
                // Diamond
                ToolButton(icon: "diamond", isSelected: selectedTool == .diamond) { selectedTool = .diamond }
                // Arrow
                ToolButton(icon: "arrow.right", isSelected: selectedTool == .arrow) { selectedTool = .arrow }
            }
            .padding(.leading, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .center)
            
            // MARK: - Layer 3: Floating Controls (Right)
            VStack(spacing: 12) {
                // Play Button
                VStack(spacing: 8) {
                    Button(action: { /* Run */ }) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(Color(hex: "2b4bee")) // Primary
                            .clipShape(Circle())
                            .shadow(color: Color(hex: "2b4bee").opacity(0.3), radius: 4)
                    }
                    
                    // Vertical Bar Mock
                    Capsule()
                        .fill(Color(hex: "e2e8f0")) // slate-200
                        .frame(width: 4, height: 60)
                        .overlay(
                            VStack {
                                Spacer()
                                Capsule()
                                    .fill(Color(hex: "2b4bee").opacity(0.3)) // primary/30
                                    .frame(height: 45)
                            }
                        )
                    
                    Text("1x")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(hex: "64748b")) // slate-500
                }
                .padding(8)
                .background(.ultraThinMaterial)
                .cornerRadius(16)
                .shadow(color: Color.black.opacity(0.05), radius: 10)
                
                Spacer().frame(height: 10)
            }
            .padding(.trailing, 16)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 100)
            
            // MARK: - Layer 4: Bottom Input Bar
            VStack {
                Spacer()
                
                // Suggestion Pills
                if prompt.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestions, id: \.self) { text in
                                Text(text)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Color(hex: "475569"))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.8))
                                    .cornerRadius(20)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20)
                                            .stroke(Color(hex: "e2e8f0"), lineWidth: 1)
                                    )
                                    .onTapGesture { prompt = text }
                            }
                        }
                        .padding(.horizontal, 24)
                    }
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                
                // Input Container
                HStack(spacing: 0) {
                    // AI Sparkle Button
                    Button(action: {}) {
                        LinearGradient(colors: [Color(hex: "2b4bee"), Color(hex: "60a5fa")], startPoint: .bottomLeading, endPoint: .topTrailing)
                            .mask(Image(systemName: "sparkles").font(.system(size: 20)))
                            .frame(width: 40, height: 40)
                            .background(
                                LinearGradient(colors: [Color(hex: "2b4bee"), Color(hex: "60a5fa")], startPoint: .bottomLeading, endPoint: .topTrailing)
                                    .opacity(0.1)
                            )
                            .clipShape(Circle())
                    }
                    .padding(.leading, 6)
                    
                    // Text Field
                    TextField("Describe a flow to generate...", text: $prompt)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(Color(hex: "1e293b")) // slate-800
                        .padding(.horizontal, 12)
                        .submitLabel(.send)
                        .onSubmit { if !prompt.isEmpty { sendMessage() } }
                    
                    // Mic
                    Button(action: {}) {
                        Image(systemName: "mic")
                            .font(.system(size: 20))
                            .foregroundColor(Color(hex: "64748b")) // slate-500
                            .frame(width: 40, height: 40)
                    }
                    
                    // Send Button
                    Button(action: sendMessage) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(modelManager.isGenerating ? .gray : .white) // Fixed: White icon
                            .frame(width: 40, height: 40)
                            .background(modelManager.isGenerating ? Color.gray.opacity(0.3) : Color(hex: "0f172a")) // slate-900
                            .clipShape(Circle())
                    }
                    .padding(.trailing, 4)
                    .disabled(prompt.isEmpty || modelManager.isGenerating)
                }
                .padding(6)
                .background(.ultraThinMaterial)
                .cornerRadius(30)
                .overlay(
                    RoundedRectangle(cornerRadius: 30)
                        .stroke(Color.white.opacity(0.4), lineWidth: 1)
                )
                .shadow(color: Color(hex: "2b4bee").opacity(0.1), radius: 20, x: 0, y: 10)
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            
            // MARK: - Generation Progress Overlay
            if mcpController.phase.isActive {
                GenerationProgressView(phase: mcpController.phase)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.3), value: mcpController.phase.isActive)
            }
        }
    }
    
    // Existing helper methods (sendMessage, suggestions) remain...


    
    let suggestions = [
        "Login flow",
        "Registration",
        "Payment Process",
        "API Architecture"
    ]
    
    private func sendMessage() {
        let text = prompt
        guard !text.isEmpty else { return }
        
        prompt = ""
        isDrawing = true
        // Hide keyboard
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        
        LogManager.shared.addLog("Input: \(text)", category: "User Action")
        
        // Add user message
        let userMsg = ChatMessage(role: .user, content: text)
        messages.append(userMsg)
        
        // Launch the MCP Agentic Loop
        Task {
            await mcpController.run(prompt: text, on: bridge)
            
            await MainActor.run {
                // Record the final state in chat history
                let summary: String
                switch mcpController.state {
                case .done:
                    let count = bridge.canvasElements.count
                    let level = mcpController.fallbackLevel
                    let method = level == 1 ? "AI agent" : (level == 2 ? "AI one-shot" : "smart template")
                    summary = "Drew \(count) element(s) via \(method)."
                case .error(let msg):
                    summary = "Error: \(msg)"
                default:
                    summary = "Agent finished."
                }
                
                messages.append(ChatMessage(role: .assistant, content: summary))
                if messages.count > Self.maxMessages {
                    messages = Array(messages.suffix(Self.maxMessages))
                }
                isDrawing = false
            }
        }
    }
}

// MARK: - Subviews & Extensions

struct ToolButton: View {
    let icon: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(isSelected ? Color.blue : Color(hex: "475569"))
                .frame(width: 44, height: 44)
                .background(isSelected ? Color.blue.opacity(0.1) : Color.white)
                .clipShape(Circle())
                .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
                .overlay(
                    Circle().stroke(Color(hex: "f1f5f9"), lineWidth: 1)
                )
        }
    }
}

// Custom Grid Pattern Shape
struct GridPattern: Shape {
    let spacing: CGFloat
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        
        for x in stride(from: 0, to: rect.width, by: spacing) {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: rect.height))
        }
        
        for y in stride(from: 0, to: rect.height, by: spacing) {
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: rect.width, y: y))
        }
        
        return path
    }
}

// Hex Color Extension
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}


// MARK: - Generation Progress View
struct GenerationProgressView: View {
    let phase: GenerationPhase
    @State private var dotCount = 0
    
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    
    var body: some View {
        VStack {
            HStack(spacing: 12) {
                // Animated icon
                Image(systemName: phase.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: "2b4bee"), Color(hex: "60a5fa")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .symbolEffect(.pulse, isActive: phase.isActive)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(phase.label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: "1e293b"))
                    
                    if phase.isActive {
                        // Animated dots
                        Text(String(repeating: ".", count: dotCount + 1))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(hex: "64748b"))
                            .onReceive(timer) { _ in
                                dotCount = (dotCount + 1) % 3
                            }
                    }
                }
                
                Spacer()
                
                if phase.isActive {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Color(hex: "2b4bee")))
                        .scaleEffect(0.8)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "2b4bee").opacity(0.3), Color(hex: "60a5fa").opacity(0.1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color(hex: "2b4bee").opacity(0.1), radius: 12, x: 0, y: 4)
            .padding(.horizontal, 60)
            .padding(.top, 80)
            
            Spacer()
        }
    }
}
