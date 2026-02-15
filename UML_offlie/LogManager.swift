//
//  LogManager.swift
//  UML_offlie
//
//  Created on October 14, 2025.
//

import Foundation
import SwiftUI

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp = Date()
    let category: String
    let message: String
    let type: LogType
    
    enum LogType {
        case info
        case warning
        case error
        case success
        
        var color: Color {
            switch self {
            case .info: return .gray
            case .warning: return .orange
            case .error: return .red
            case .success: return .green
            }
        }
    }
}

@MainActor
class LogManager: ObservableObject {
    static let shared = LogManager()
    
    @Published var logs: [LogEntry] = []
    
    private init() {}
    
    func addLog(_ message: String, category: String = "General", type: LogEntry.LogType = .info) {
        let entry = LogEntry(category: category, message: message, type: type)
        print("[\(category.uppercased())] \(message)") // Keep console print
        
        // Keep UI logs reasonable size (reduced from 100 to 50)
        if logs.count > 50 {
            logs.removeFirst(logs.count - 50)
        }
        logs.append(entry)
    }
    
    func clear() {
        logs.removeAll()
    }
}
