//
//  ModelManager.swift
//  UML_offlie
//
//  Created on October 14, 2025.
//

import Foundation
import Hub
import MLXLLM
import MLXLMCommon
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Thread-safe Cancellation State
nonisolated(unsafe) final class CancellationState {
    private var _isCancelled: Bool = false
    private let lock = NSLock()
    
    var isCancelled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _isCancelled
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _isCancelled = newValue
        }
    }
    
    func reset() {
        lock.lock()
        defer { lock.unlock() }
        _isCancelled = false
    }
}

// MARK: - Available Models
enum AvailableModel: String, CaseIterable, Identifiable {
    // 🏆 FREE - Optimized for older iPads (iPad 9th gen, iPad Air 2, etc.)
    case llama3_2_1B_4bit = "mlx-community/Llama-3.2-1B-Instruct-4bit"
    case qwen2_5_0_5B_4bit = "mlx-community/Qwen2.5-0.5B-Instruct-4bit"  // NEW: Ultra-lightweight
    case smollm_135M_4bit = "mlx-community/SmolLM-135M-Instruct-4bit"   // NEW: Smallest model
    
    // 💎 PRO - Better quality for newer devices
    case llama3_2_1B_8bit = "mlx-community/Llama-3.2-1B-Instruct-8bit"
    case llama3_2_3B_4bit = "mlx-community/Llama-3.2-3B-Instruct-4bit"
    
    // 💎 PRO - Original models (require 4GB+ RAM)
    case phi3_5_mini = "mlx-community/Phi-3.5-mini-instruct-4bit"
    case qwen2_5_1_5B = "mlx-community/Qwen2.5-1.5B-Instruct-4bit"
    case qwen2_5_3B = "mlx-community/Qwen2.5-3B-Instruct-4bit"
    case gemma2_2B = "mlx-community/gemma-2-2b-it-4bit"
    
    // 💎 PRO - DeepSeek R1 (Advanced reasoning models)
    case deepseek_r1_qwen3_8B_4bit = "mlx-community/DeepSeek-R1-0528-Qwen3-8B-4bit"
    case deepseek_r1_qwen3_8B_8bit = "mlx-community/DeepSeek-R1-0528-Qwen3-8B-8bit"
    
    var id: String { rawValue }
    
    var isPro: Bool {
        switch self {
        case .llama3_2_1B_4bit, .qwen2_5_0_5B_4bit, .smollm_135M_4bit:
            return false
        default:
            return true
        }
    }
    
    var modelDescription: String {
        switch self {
        case .llama3_2_1B_4bit: return "Best for older devices. Good balance of speed and quality."
        case .qwen2_5_0_5B_4bit: return "Ultra-lightweight model for maximum speed."
        case .smollm_135M_4bit: return "Tiny model, extremely fast but limited capability."
        case .llama3_2_1B_8bit: return "Higher precision version of Llama 3.2 1B."
        case .llama3_2_3B_4bit: return "High quality model, requires more RAM."
        case .phi3_5_mini: return "Microsoft's efficient small model."
        case .qwen2_5_1_5B: return "Fast and capable model from Alibaba."
        case .qwen2_5_3B: return "Strong performance, requires good hardware."
        case .gemma2_2B: return "Google's open model, good reasoning."
        case .deepseek_r1_qwen3_8B_4bit: return "Advanced reasoning model (DeepSeek)."
        case .deepseek_r1_qwen3_8B_8bit: return "Premium reasoning model, high RAM usage."
        }
    }

    var displayName: String {
        switch self {
        case .llama3_2_1B_4bit: return "Llama 3.2 1B (Recommended)"
        case .qwen2_5_0_5B_4bit: return "Qwen 0.5B (Ultra Fast)"
        case .smollm_135M_4bit: return "SmolLM 135M (Fastest)"
        case .llama3_2_1B_8bit: return "Llama 3.2 1B 8-bit (Better Quality)"
        case .llama3_2_3B_4bit: return "Llama 3.2 3B (Best Quality)"
        case .phi3_5_mini: return "Phi 3.5 Mini (Efficient)"
        case .qwen2_5_1_5B: return "Qwen 2.5 1.5B (Fast)"
        case .qwen2_5_3B: return "Qwen 2.5 3B (Quality)"
        case .gemma2_2B: return "Gemma 2 2B (Google)"
        case .deepseek_r1_qwen3_8B_4bit: return "DeepSeek R1 8B (Reasoning)"
        case .deepseek_r1_qwen3_8B_8bit: return "DeepSeek R1 8B 8-bit (Premium)"
        }
    }
    
    var modelSize: String {
        switch self {
        case .smollm_135M_4bit: return "~70MB"
        case .qwen2_5_0_5B_4bit: return "~150MB"
        case .llama3_2_1B_4bit: return "~200MB"
        case .llama3_2_1B_8bit: return "~300MB"
        case .qwen2_5_1_5B: return "~400MB"
        case .llama3_2_3B_4bit: return "~500MB"
        case .gemma2_2B: return "~800MB"
        case .deepseek_r1_qwen3_8B_4bit: return "~1.0GB"
        case .phi3_5_mini, .qwen2_5_3B: return "~1.2GB"
        case .deepseek_r1_qwen3_8B_8bit: return "~2.0GB"
        }
    }
    
    // Minimum RAM required at runtime (MB)
    var minimumRAM: Int {
        switch self {
        case .smollm_135M_4bit: return 400      // ~400MB runtime
        case .qwen2_5_0_5B_4bit: return 600     // ~600MB runtime
        case .llama3_2_1B_4bit: return 1000     // ~1GB runtime
        case .llama3_2_1B_8bit: return 1500     // ~1.5GB runtime
        case .qwen2_5_1_5B: return 1800         // ~1.8GB runtime
        case .llama3_2_3B_4bit, .gemma2_2B: return 2300  // ~2.3GB runtime (iPad 9 can't handle)
        case .deepseek_r1_qwen3_8B_4bit: return 2500     // ~2.5GB runtime
        case .phi3_5_mini, .qwen2_5_3B: return 2800      // ~2.8GB runtime
        case .deepseek_r1_qwen3_8B_8bit: return 3200     // ~3.2GB runtime (high-end devices only)
        }
    }
    
    var configuration: ModelConfiguration {
        let config: ModelConfiguration
        switch self {
        case .llama3_2_1B_4bit, .llama3_2_1B_8bit:
            config = LLMRegistry.llama3_2_1B_4bit
        case .llama3_2_3B_4bit:
            config = LLMRegistry.llama3_2_3B_4bit
        case .phi3_5_mini:
            config = LLMRegistry.phi3_5_4bit
        default:
            config = .init(id: rawValue)
        }
        return config
    }
}

// MARK: - Model Manager
/// Manages loading and lifecycle of the local LLM model using MLX
@MainActor
class ModelManager: ObservableObject {
    static let shared = ModelManager()
    static let defaultSystemPrompt = "You are a helpful, concise assistant. Use provided conversation history and memory to answer. If unsure, ask a clarifying question." 
    
    @Published var isModelLoaded: Bool = false
    @Published var isLoading: Bool = false
    @Published var downloadProgress: Progress?
    @Published var downloadProgressValue: Double = 0  // Observable value for UI updates
    @Published var modelInfo: ModelInfo?
    @Published var error: ModelError?
    @Published var isGenerating: Bool = false
    @Published var selectedModel: AvailableModel = .llama3_2_1B_4bit
    
    private var modelContainer: ModelContainer?
    private lazy var hub = HubApi(downloadBase: URL.documentsDirectory.appending(path: "huggingface"))
    private var loadModelTask: Task<Void, Never>?  // Track the download task for cancellation
    
    // Use an actor for thread-safe cancellation flag
    private nonisolated let cancellationState = CancellationState()
    
    // Model configuration based on selection
    private var modelConfiguration: ModelConfiguration {
        selectedModel.configuration
    }
    
    /// Timer to auto-unload the model after a period of inactivity
    private var idleTimer: Timer?
    /// Idle timeout before auto-unloading model (seconds)
    private static let idleTimeout: TimeInterval = 120 // 2 minutes
    
    private init() {
        print("🚀 ModelManager initialized")
        registerForMemoryWarnings()
    }
    
    // MARK: - Memory Pressure Handling
    
    /// Registers for system memory pressure notifications to unload the model when RAM is low
    private func registerForMemoryWarnings() {
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                if !self.isGenerating {
                    print("⚠️ [MEMORY WARNING] Auto-unloading model to free RAM")
                    LogManager.shared.addLog("Memory warning — unloading model", category: "Memory", type: .warning)
                    self.unloadModel()
                }
            }
        }
        #endif
    }
    
    /// Resets the idle timer. Call after each generation completes.
    private func resetIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: Self.idleTimeout, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                if !self.isGenerating && self.isModelLoaded {
                    print("💤 [IDLE] Auto-unloading model after \(Int(Self.idleTimeout))s of inactivity")
                    LogManager.shared.addLog("Idle timeout — unloading model to free RAM", category: "Memory", type: .warning)
                    self.unloadModel()
                }
            }
        }
    }
    
    // MARK: - Memory Management
    
    /// Check available memory before loading model
    private func checkMemoryAvailability(for model: AvailableModel) throws {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        
        guard result == KERN_SUCCESS else {
            print("⚠️ [MEMORY] Failed to get memory info")
            return
        }
        
        let usedMemoryMB = Int(info.resident_size) / 1024 / 1024
        let requiredMemoryMB = model.minimumRAM
        
        let totalRAM = ProcessInfo.processInfo.physicalMemory / 1024 / 1024
        
        // Dynamic threshold based on device RAM
        let dynamicThreshold = min(6000, max(1800, Int(Double(totalRAM) * 0.7)))
        
        #if os(macOS)
        let safeThresholdMB = 6000
        #else
        let safeThresholdMB = dynamicThreshold
        #endif
        
        print("💾 [MEMORY CHECK]")
        print("   Total RAM: \(totalRAM) MB")
        print("   Current usage: \(usedMemoryMB) MB")
        print("   Model requires: \(requiredMemoryMB) MB")
        
        if usedMemoryMB > safeThresholdMB {
            print("❌ [MEMORY] Current memory usage exceeds safe threshold")
            throw ModelError.insufficientMemory("Your device is running low on memory. Please close other apps and try again.")
        }
        
        let projectedUsageMB = usedMemoryMB + requiredMemoryMB
        if projectedUsageMB > safeThresholdMB {
            print("❌ [MEMORY] Projected usage would exceed safe threshold")
            throw ModelError.insufficientMemory("This model requires \(requiredMemoryMB) MB but only \(safeThresholdMB - usedMemoryMB) MB is available.")
        }
        
        print("✅ [MEMORY] Sufficient memory available")
    }
    
    // MARK: - Cancel Download
    func cancelDownload() {
        print("🛑 User cancelled model download - cancelling download task")
        cancellationState.isCancelled = true
        loadModelTask?.cancel()
        loadModelTask = nil
        downloadProgress = nil
        downloadProgressValue = 0
        isLoading = false
        modelContainer = nil
        
        let modelPath = getModelPath(for: selectedModel)
        if FileManager.default.fileExists(atPath: modelPath) {
            try? FileManager.default.removeItem(atPath: modelPath)
        }
    }
    
    // MARK: - Load Model
    func loadModel() async throws {
        try checkMemoryAvailability(for: selectedModel)
        
        if cancellationState.isCancelled {
            throw ModelError.loadingFailed("Download was cancelled by user")
        }
        
        guard modelContainer == nil else { return }
        
        await MainActor.run {
            isLoading = true
            downloadProgress = nil
        }
        
        try await Task.sleep(nanoseconds: 500_000_000)
        
        do {
            LogManager.shared.addLog("Starting model download/load...", category: "ModelManager")
            
            modelContainer = try await LLMModelFactory.shared.loadContainer(
                hub: hub,
                configuration: modelConfiguration
            ) { [weak self] progress in
                guard let self = self else { return }
                if self.cancellationState.isCancelled { return }
                
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if !self.cancellationState.isCancelled {
                        self.downloadProgress = progress
                        self.downloadProgressValue = progress.fractionCompleted
                        // Log 10% increments to avoid spamming
                        if Int(progress.fractionCompleted * 100) % 10 == 0 {
                             print("📊 Download progress: \(Int(progress.fractionCompleted * 100))%")
                        }
                    }
                }
            }
            
             if cancellationState.isCancelled {
                modelContainer = nil
                await MainActor.run {
                    self.downloadProgress = nil
                    self.downloadProgressValue = 0
                    self.isLoading = false
                    LogManager.shared.addLog("Download Cancelled", category: "ModelManager", type: .warning)
                }
                throw ModelError.loadingFailed("Download was cancelled by user")
            }
            
            self.modelInfo = ModelInfo(
                name: modelConfiguration.name,
                size: "1B",
                quantization: "4-bit",
                contextLength: 2048
            )
            
            await MainActor.run {
                self.downloadProgress = nil
                self.downloadProgressValue = 0
                self.isLoading = false
                self.isModelLoaded = true
                LogManager.shared.addLog("Model loaded successfully", category: "ModelManager", type: .success)
            }
            
        } catch {
            await MainActor.run {
                self.isLoading = false
                self.downloadProgress = nil
                self.downloadProgressValue = 0
                LogManager.shared.addLog("Load failed: \(error.localizedDescription)", category: "ModelManager", type: .error)
            }
            self.error = .loadingFailed(error.localizedDescription)
            throw error
        }
    }
    
    // MARK: - Generate
    func generate(
        prompt: String,
        maxTokens: Int = 512,
        onToken: ((String) -> Void)? = nil
    ) async throws -> String {
        guard !prompt.isEmpty else { throw ModelError.generationFailed("Prompt cannot be empty") }
        
        if modelContainer == nil {
            try await loadModel()
        }
        
        guard let modelContainer = modelContainer else { throw ModelError.modelNotLoaded }
        
        isGenerating = true
        defer {
            isGenerating = false
            resetIdleTimer()
        }
        
        var fullOutput = ""
        
        // Use a simpler approach for MVP: just formatting the prompt if it's a simple string
        // For the chat context, we will use the processor's prepare logic in the container perform block
        
        let result = try await modelContainer.perform { context in
            let userInput = UserInput(prompt: prompt)
            let input = try await context.processor.prepare(input: userInput)
            
            return try MLXLMCommon.generate(
                input: input,
                parameters: .init(maxTokens: maxTokens),
                context: context
            ) { tokens in
                if tokens.isEmpty { return .more }
                
                let text = context.tokenizer.decode(tokens: tokens)
                if !text.isEmpty {
                    Task { @MainActor in
                        fullOutput = text
                        onToken?(text)
                    }
                }
                return .more
            }
        }
        
        return fullOutput
    }
    
    // MARK: - Context-aware generation
    /// Simple MVP implementation of context-aware generation
    /// Maximum number of recent messages to include in the prompt to limit RAM usage
    private static let maxHistoryMessages = 4
    
    func generateWithContext(
        systemPrompt: String,
        sessionId: UUID? = nil,
        messages: [ChatMessage],
        memorySummary: String? = nil,
        maxTokens: Int = 512,
        onToken: ((String) -> Void)? = nil
    ) async throws -> String {
        // Build prompt with limited history to reduce memory footprint
        var parts: [String] = []
        parts.reserveCapacity(messages.count + 3)
        
        // System
        parts.append("<|begin_of_text|><|start_header_id|>system<|end_header_id|>\n\n\(systemPrompt)<|eot_id|>")
        
        // Memory (if any)
        if let memory = memorySummary, !memory.isEmpty {
            parts.append("<|start_header_id|>user<|end_header_id|>\n\nMemory: \(memory)<|eot_id|>")
        }
        
        // Only keep the last N messages to cap prompt size & RAM
        let recentMessages = messages.suffix(Self.maxHistoryMessages)
        for msg in recentMessages {
            let role = msg.role == .user ? "user" : "assistant"
            parts.append("<|start_header_id|>\(role)<|end_header_id|>\n\n\(msg.content)<|eot_id|>")
        }
        
        // Assistant trigger
        parts.append("<|start_header_id|>assistant<|end_header_id|>\n\n")
        
        let fullPrompt = parts.joined()
        parts = [] // release intermediate array
        
        return try await generate(prompt: fullPrompt, maxTokens: maxTokens, onToken: onToken)
    }
    
    // MARK: - Unload Model
    func unloadModel() {
        idleTimer?.invalidate()
        idleTimer = nil
        modelContainer = nil
        isModelLoaded = false
        isLoading = false
        modelInfo = nil
        downloadProgress = nil
        downloadProgressValue = 0
    }
    
    // MARK: - Get Model Path
    private func getModelPath(for model: AvailableModel) -> String {
        let downloadBase = URL.documentsDirectory.appending(path: "huggingface")
        return downloadBase.appending(path: "models").appending(path: model.rawValue).path
    }
    
    // MARK: - Check if Model is Downloaded
    func isModelDownloaded(_ model: AvailableModel) -> Bool {
        let modelPath = getModelPath(for: model)
        return FileManager.default.fileExists(atPath: modelPath)
    }
}

// MARK: - Model Info
struct ModelInfo {
    let name: String
    let size: String
    let quantization: String
    let contextLength: Int
}

// MARK: - Chat Message
struct ChatMessage: Identifiable, Equatable {
    let id: UUID
    let role: Role
    let content: String
    
    enum Role {
        case user
        case assistant
    }
    
    init(id: UUID = UUID(), role: Role, content: String) {
        self.id = id
        self.role = role
        self.content = content
    }
}

// MARK: - Model Error
enum ModelError: LocalizedError {
    case modelNotFound
    case modelNotLoaded
    case loadingFailed(String)
    case generationFailed(String)
    case downloadFailed(String)
    case insufficientMemory(String)
    case unsupportedFormat
    
    var errorDescription: String? {
        switch self {
        case .modelNotFound: return "Model file not found. Please download the model first."
        case .modelNotLoaded: return "Model is not loaded. Please load the model first."
        case .loadingFailed(let reason): return "Failed to load model: \(reason)"
        case .generationFailed(let reason): return "Failed to generate response: \(reason)"
        case .downloadFailed(let reason): return "Failed to download model: \(reason)"
        case .insufficientMemory(let reason): return "Not enough memory: \(reason)"
        case .unsupportedFormat: return "Unsupported model format."
        }
    }
}
