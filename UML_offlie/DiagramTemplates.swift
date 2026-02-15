//
//  DiagramTemplates.swift
//  UML_offlie
//
//  Deterministic fallback diagram generator.
//  When the local LLM fails to produce valid JSON, this module
//  guarantees the user ALWAYS sees a diagram by generating one
//  from keyword extraction + pre-built templates.
//

import Foundation

@MainActor
final class DiagramTemplates {
    
    static let shared = DiagramTemplates()
    private init() {}
    
    // ──────────────────────────────────────────────
    // MARK: - Public API
    // ──────────────────────────────────────────────
    
    /// Generates a diagram from the user's prompt using keyword matching.
    /// Returns an array of ExcalidrawElements ready to render.
    func generate(for prompt: String) -> [ExcalidrawElement] {
        let lower = prompt.lowercased()
        
        // Match against known templates
        if lower.contains("api") || lower.contains("architecture") || lower.contains("microservice") || lower.contains("backend") || lower.contains("server") {
            return apiArchitecture(topic: extractTopic(prompt))
        }
        if lower.contains("login") || lower.contains("auth") || lower.contains("sign in") || lower.contains("signin") {
            return loginFlow()
        }
        if lower.contains("register") || lower.contains("signup") || lower.contains("sign up") || lower.contains("onboard") {
            return registrationFlow()
        }
        if lower.contains("payment") || lower.contains("checkout") || lower.contains("billing") || lower.contains("purchase") {
            return paymentFlow()
        }
        if lower.contains("order") || lower.contains("e-commerce") || lower.contains("ecommerce") || lower.contains("shop") {
            return orderFlow()
        }
        if lower.contains("ci/cd") || lower.contains("deploy") || lower.contains("pipeline") || lower.contains("devops") {
            return cicdPipeline()
        }
        if lower.contains("database") || lower.contains("schema") || lower.contains("data model") || lower.contains("erd") {
            return databaseSchema(topic: extractTopic(prompt))
        }
        
        // Generic: extract nouns and build a flowchart
        return genericFlow(from: prompt)
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Keyword Extraction
    // ──────────────────────────────────────────────
    
    private func extractTopic(_ prompt: String) -> String {
        // Try to extract the main subject (first capitalized word sequence)
        let words = prompt.components(separatedBy: .whitespacesAndNewlines)
        let meaningful = words.filter { w in
            let low = w.lowercased()
            return !["draw", "create", "make", "generate", "show", "build", "a", "an", "the", "for", "of", "me", "flow", "diagram", "chart", "architecture", "process"].contains(low) && w.count > 1
        }
        return meaningful.prefix(3).joined(separator: " ").capitalized
    }
    
    /// Extracts nodes from a free-form prompt by splitting on common connectors.
    private func extractSteps(_ prompt: String) -> [String] {
        let lower = prompt.lowercased()
        
        // Try common separators: "->", "→", ",", "then", "and then", "to"
        let separators = ["->", "→", " then ", " and then "]
        for sep in separators {
            if lower.contains(sep) {
                let parts = prompt.components(separatedBy: sep)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if parts.count >= 2 { return parts }
            }
        }
        
        // Fallback: split by commas
        if prompt.contains(",") {
            let parts = prompt.components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count > 1 }
            if parts.count >= 2 { return parts }
        }
        
        // Last resort: generate generic steps from topic
        let topic = extractTopic(prompt)
        if topic.isEmpty {
            return ["Start", "Process", "Decision", "Result", "End"]
        }
        return ["User", topic, "Process", "Validate", "Response"]
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: API Architecture
    // ──────────────────────────────────────────────
    
    private func apiArchitecture(topic: String) -> [ExcalidrawElement] {
        let title = topic.isEmpty ? "API" : topic
        let cx: Double = 300  // center X
        var elements: [ExcalidrawElement] = []
        
        // Row 1: Clients
        let mobile = makeRect(label: "📱 Mobile App", x: 100, y: 80, bg: "#dbeafe", stroke: "#1e40af")
        let web = makeRect(label: "🌐 Web App", x: 340, y: 80, bg: "#dbeafe", stroke: "#1e40af")
        let thirdParty = makeRect(label: "🔌 3rd Party", x: 580, y: 80, bg: "#e0e7ff", stroke: "#3730a3")
        
        // Row 2: API Gateway
        let gateway = makeRect(label: "🔒 API Gateway", x: cx - 10, y: 240, w: 200, h: 60, bg: "#fef9c3", stroke: "#854d0e")
        
        // Row 3: Services
        let authSvc = makeRect(label: "🔑 Auth Service", x: 60, y: 400, w: 150, bg: "#dcfce7", stroke: "#166534")
        let coreSvc = makeRect(label: "⚙️ \(title) Service", x: cx - 25, y: 400, w: 170, bg: "#dcfce7", stroke: "#166534")
        let notifSvc = makeRect(label: "📨 Notification", x: 560, y: 400, w: 150, bg: "#dcfce7", stroke: "#166534")
        
        // Row 4: Data
        let db = makeRect(label: "🗄️ Database", x: 160, y: 560, w: 150, bg: "#f1f5f9", stroke: "#334155")
        let cache = makeRect(label: "⚡ Cache / Redis", x: 420, y: 560, w: 160, bg: "#fef9c3", stroke: "#854d0e")
        
        elements += [mobile, web, thirdParty, gateway, authSvc, coreSvc, notifSvc, db, cache]
        
        // Arrows
        elements.append(makeArrow(from: mobile, to: gateway, label: "REST"))
        elements.append(makeArrow(from: web, to: gateway, label: "REST"))
        elements.append(makeArrow(from: thirdParty, to: gateway, label: "OAuth"))
        elements.append(makeArrow(from: gateway, to: authSvc, label: "JWT"))
        elements.append(makeArrow(from: gateway, to: coreSvc))
        elements.append(makeArrow(from: gateway, to: notifSvc, label: "Events"))
        elements.append(makeArrow(from: coreSvc, to: db, label: "SQL"))
        elements.append(makeArrow(from: coreSvc, to: cache, label: "Read"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Login Flow
    // ──────────────────────────────────────────────
    
    private func loginFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let start = makeRect(label: "👤 Open Login Page", x: cx, y: 80, bg: "#dbeafe", stroke: "#1e40af")
        let input = makeRect(label: "📝 Enter Credentials", x: cx, y: 220, bg: "#f1f5f9", stroke: "#334155")
        let validate = makeDiamond(label: "Valid?", x: cx - 10, y: 360, bg: "#fef9c3", stroke: "#854d0e")
        let error = makeRect(label: "❌ Show Error", x: 540, y: 380, bg: "#fee2e2", stroke: "#991b1b")
        let twoFA = makeDiamond(label: "2FA?", x: cx - 10, y: 520, bg: "#fef9c3", stroke: "#854d0e")
        let otp = makeRect(label: "📲 Enter OTP", x: 540, y: 540, bg: "#e0e7ff", stroke: "#3730a3")
        let success = makeRect(label: "✅ Dashboard", x: cx, y: 680, bg: "#dcfce7", stroke: "#166534")
        
        elements += [start, input, validate, error, twoFA, otp, success]
        
        elements.append(makeArrow(from: start, to: input))
        elements.append(makeArrow(from: input, to: validate))
        elements.append(makeSideArrow(from: validate, to: error, label: "No"))
        elements.append(makeArrow(from: validate, to: twoFA, label: "Yes"))
        elements.append(makeSideArrow(from: twoFA, to: otp, label: "Yes"))
        elements.append(makeArrow(from: twoFA, to: success, label: "No"))
        elements.append(makeArrow(from: otp, to: success, label: "Verified"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Registration Flow
    // ──────────────────────────────────────────────
    
    private func registrationFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let start = makeRect(label: "📋 Registration Page", x: cx, y: 80, bg: "#dbeafe", stroke: "#1e40af")
        let form = makeRect(label: "📝 Fill Form", x: cx, y: 220, bg: "#f1f5f9", stroke: "#334155")
        let validate = makeDiamond(label: "Valid Input?", x: cx - 20, y: 360, bg: "#fef9c3", stroke: "#854d0e")
        let error = makeRect(label: "❌ Validation Error", x: 540, y: 380, bg: "#fee2e2", stroke: "#991b1b")
        let save = makeRect(label: "💾 Create Account", x: cx, y: 520, bg: "#dcfce7", stroke: "#166534")
        let email = makeRect(label: "📧 Send Verification", x: cx, y: 660, bg: "#e0e7ff", stroke: "#3730a3")
        let done = makeRect(label: "✅ Welcome!", x: cx, y: 800, bg: "#dcfce7", stroke: "#166534")
        
        elements += [start, form, validate, error, save, email, done]
        
        elements.append(makeArrow(from: start, to: form))
        elements.append(makeArrow(from: form, to: validate))
        elements.append(makeSideArrow(from: validate, to: error, label: "Invalid"))
        elements.append(makeArrow(from: validate, to: save, label: "Valid"))
        elements.append(makeArrow(from: save, to: email))
        elements.append(makeArrow(from: email, to: done))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Payment Flow
    // ──────────────────────────────────────────────
    
    private func paymentFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let cart = makeRect(label: "🛒 Cart / Checkout", x: cx, y: 80, bg: "#dbeafe", stroke: "#1e40af")
        let method = makeRect(label: "💳 Select Payment", x: cx, y: 220, bg: "#f1f5f9", stroke: "#334155")
        let process = makeRect(label: "🔄 Process Payment", x: cx, y: 360, bg: "#fef9c3", stroke: "#854d0e")
        let gateway = makeDiamond(label: "Approved?", x: cx - 10, y: 500, bg: "#fef9c3", stroke: "#854d0e")
        let fail = makeRect(label: "❌ Payment Failed", x: 540, y: 520, bg: "#fee2e2", stroke: "#991b1b")
        let confirm = makeRect(label: "✅ Confirmation", x: cx, y: 660, bg: "#dcfce7", stroke: "#166534")
        let receipt = makeRect(label: "📧 Send Receipt", x: cx, y: 800, bg: "#e0e7ff", stroke: "#3730a3")
        
        elements += [cart, method, process, gateway, fail, confirm, receipt]
        
        elements.append(makeArrow(from: cart, to: method))
        elements.append(makeArrow(from: method, to: process))
        elements.append(makeArrow(from: process, to: gateway))
        elements.append(makeSideArrow(from: gateway, to: fail, label: "Declined"))
        elements.append(makeArrow(from: gateway, to: confirm, label: "Approved"))
        elements.append(makeArrow(from: confirm, to: receipt))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Order Flow
    // ──────────────────────────────────────────────
    
    private func orderFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let browse = makeRect(label: "🔍 Browse Products", x: cx, y: 80, bg: "#dbeafe", stroke: "#1e40af")
        let cart = makeRect(label: "🛒 Add to Cart", x: cx, y: 220, bg: "#f1f5f9", stroke: "#334155")
        let checkout = makeRect(label: "💳 Checkout", x: cx, y: 360, bg: "#fef9c3", stroke: "#854d0e")
        let payment = makeDiamond(label: "Payment OK?", x: cx - 20, y: 500, bg: "#fef9c3", stroke: "#854d0e")
        let error = makeRect(label: "❌ Retry", x: 540, y: 520, bg: "#fee2e2", stroke: "#991b1b")
        let ship = makeRect(label: "📦 Shipping", x: cx, y: 660, bg: "#dcfce7", stroke: "#166534")
        let deliver = makeRect(label: "✅ Delivered", x: cx, y: 800, bg: "#dcfce7", stroke: "#166534")
        
        elements += [browse, cart, checkout, payment, error, ship, deliver]
        
        elements.append(makeArrow(from: browse, to: cart))
        elements.append(makeArrow(from: cart, to: checkout))
        elements.append(makeArrow(from: checkout, to: payment))
        elements.append(makeSideArrow(from: payment, to: error, label: "Failed"))
        elements.append(makeArrow(from: payment, to: ship, label: "Success"))
        elements.append(makeArrow(from: ship, to: deliver))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: CI/CD Pipeline
    // ──────────────────────────────────────────────
    
    private func cicdPipeline() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        // Horizontal layout
        let y: Double = 200
        let gap: Double = 200
        
        let commit = makeRect(label: "📝 Commit", x: 60, y: y, bg: "#dbeafe", stroke: "#1e40af")
        let build = makeRect(label: "🔨 Build", x: 60 + gap, y: y, bg: "#fef9c3", stroke: "#854d0e")
        let test = makeRect(label: "🧪 Test", x: 60 + gap * 2, y: y, bg: "#fef9c3", stroke: "#854d0e")
        let deploy = makeDiamond(label: "Pass?", x: 60 + gap * 3 - 20, y: y - 10, bg: "#fef9c3", stroke: "#854d0e")
        let staging = makeRect(label: "🚀 Staging", x: 60 + gap * 4, y: y, bg: "#dcfce7", stroke: "#166534")
        let prod = makeRect(label: "✅ Production", x: 60 + gap * 5, y: y, bg: "#dcfce7", stroke: "#166534")
        let fail = makeRect(label: "❌ Fix & Retry", x: 60 + gap * 3, y: y + 160, bg: "#fee2e2", stroke: "#991b1b")
        
        elements += [commit, build, test, deploy, staging, prod, fail]
        
        elements.append(makeHArrow(from: commit, to: build))
        elements.append(makeHArrow(from: build, to: test))
        elements.append(makeHArrow(from: test, to: deploy))
        elements.append(makeHArrow(from: deploy, to: staging, label: "Yes"))
        elements.append(makeHArrow(from: staging, to: prod))
        elements.append(makeArrow(from: deploy, to: fail, label: "No"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Database Schema
    // ──────────────────────────────────────────────
    
    private func databaseSchema(topic: String) -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let title = topic.isEmpty ? "App" : topic
        
        let users = makeRect(label: "👤 Users\n─────\nid, name, email", x: 100, y: 100, w: 160, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let items = makeRect(label: "📦 \(title)\n─────\nid, title, status", x: 380, y: 100, w: 160, h: 80, bg: "#dcfce7", stroke: "#166534")
        let orders = makeRect(label: "📋 Orders\n─────\nid, user_id, date", x: 100, y: 320, w: 160, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        let payments = makeRect(label: "💳 Payments\n─────\nid, order_id, amount", x: 380, y: 320, w: 180, h: 80, bg: "#fee2e2", stroke: "#991b1b")
        
        elements += [users, items, orders, payments]
        
        elements.append(makeArrow(from: users, to: orders, label: "1:N"))
        elements.append(makeHArrow(from: orders, to: payments, label: "1:1"))
        elements.append(makeHArrow(from: users, to: items, label: "N:M"))
        elements.append(makeArrow(from: items, to: payments, label: "ref"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Generic Flow (from keyword extraction)
    // ──────────────────────────────────────────────
    
    private func genericFlow(from prompt: String) -> [ExcalidrawElement] {
        let steps = extractSteps(prompt)
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        let startY: Double = 100
        let gap: Double = 140
        
        // Alternate colors for visual variety
        let colors: [(bg: String, stroke: String)] = [
            ("#dbeafe", "#1e40af"),  // blue
            ("#f1f5f9", "#334155"),  // slate
            ("#fef9c3", "#854d0e"),  // yellow
            ("#dcfce7", "#166534"),  // green
            ("#e0e7ff", "#3730a3"),  // indigo
            ("#fee2e2", "#991b1b"),  // red
        ]
        
        var nodes: [ExcalidrawElement] = []
        for (i, step) in steps.enumerated() {
            let y = startY + Double(i) * gap
            let c = colors[i % colors.count]
            let node = makeRect(label: step, x: cx, y: y, bg: c.bg, stroke: c.stroke)
            nodes.append(node)
        }
        
        elements.append(contentsOf: nodes)
        
        // Connect sequentially
        for i in 0..<(nodes.count - 1) {
            elements.append(makeArrow(from: nodes[i], to: nodes[i + 1]))
        }
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Element Builders
    // ──────────────────────────────────────────────
    
    private func makeRect(
        label: String,
        x: Double,
        y: Double,
        w: Double = 160,
        h: Double = 60,
        bg: String = "#dbeafe",
        stroke: String = "#1e40af"
    ) -> ExcalidrawElement {
        ExcalidrawElement(
            type: "rectangle",
            x: x, y: y, width: w, height: h,
            label: label,
            strokeColor: stroke,
            backgroundColor: bg,
            fillStyle: "solid",
            strokeWidth: 2
        )
    }
    
    private func makeDiamond(
        label: String,
        x: Double,
        y: Double,
        w: Double = 140,
        h: Double = 100,
        bg: String = "#fef9c3",
        stroke: String = "#854d0e"
    ) -> ExcalidrawElement {
        ExcalidrawElement(
            type: "diamond",
            x: x, y: y, width: w, height: h,
            label: label,
            strokeColor: stroke,
            backgroundColor: bg,
            fillStyle: "solid",
            strokeWidth: 2
        )
    }
    
    /// Vertical arrow: bottom-center of source → top-center of target
    private func makeArrow(
        from source: ExcalidrawElement,
        to target: ExcalidrawElement,
        label: String? = nil,
        color: String = "#94a3b8"
    ) -> ExcalidrawElement {
        let sx = (source.x ?? 0) + (source.width ?? 140) / 2
        let sy = (source.y ?? 0) + (source.height ?? 60)
        let ex = (target.x ?? 0) + (target.width ?? 140) / 2
        let ey = target.y ?? 0
        
        return ExcalidrawElement(
            type: "arrow",
            x: sx, y: sy,
            width: abs(ex - sx),
            height: abs(ey - sy),
            label: label,
            strokeColor: color,
            strokeWidth: 2,
            points: [[0, 0], [ex - sx, ey - sy]]
        )
    }
    
    /// Horizontal arrow: right-center of source → left-center of target
    private func makeHArrow(
        from source: ExcalidrawElement,
        to target: ExcalidrawElement,
        label: String? = nil,
        color: String = "#94a3b8"
    ) -> ExcalidrawElement {
        let sx = (source.x ?? 0) + (source.width ?? 140)
        let sy = (source.y ?? 0) + (source.height ?? 60) / 2
        let ex = target.x ?? 0
        let ey = (target.y ?? 0) + (target.height ?? 60) / 2
        
        return ExcalidrawElement(
            type: "arrow",
            x: sx, y: sy,
            width: abs(ex - sx),
            height: abs(ey - sy),
            label: label,
            strokeColor: color,
            strokeWidth: 2,
            points: [[0, 0], [ex - sx, ey - sy]]
        )
    }
    
    /// Side arrow: right-center of source → left-center of target (for branching off a diamond)
    private func makeSideArrow(
        from source: ExcalidrawElement,
        to target: ExcalidrawElement,
        label: String? = nil,
        color: String = "#ef4444"
    ) -> ExcalidrawElement {
        let sx = (source.x ?? 0) + (source.width ?? 140)
        let sy = (source.y ?? 0) + (source.height ?? 100) / 2
        let ex = target.x ?? 0
        let ey = (target.y ?? 0) + (target.height ?? 60) / 2
        
        return ExcalidrawElement(
            type: "arrow",
            x: sx, y: sy,
            width: abs(ex - sx),
            height: abs(ey - sy),
            label: label,
            strokeColor: color,
            strokeWidth: 2,
            strokeStyle: "dashed",
            points: [[0, 0], [ex - sx, ey - sy]]
        )
    }
}
