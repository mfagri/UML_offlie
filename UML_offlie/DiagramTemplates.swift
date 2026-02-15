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
            return ["Start Here", "Gather Information", "Make a Decision", "Process the Work", "Show the Result", "Done!"]
        }
        return ["User Opens App", "\(topic) Begins", "Processing \(topic)", "Check if OK", "Show Results to User"]
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: API Architecture
    // ──────────────────────────────────────────────
    
    private func apiArchitecture(topic: String) -> [ExcalidrawElement] {
        let title = topic.isEmpty ? "API" : topic
        var elements: [ExcalidrawElement] = []
        
        // Row 1: Clients (who uses the system)
        let mobile = makeRect(label: "📱 Mobile App\n─────\nWhat you see on\nyour phone", x: 60, y: 60, w: 180, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let web = makeRect(label: "🌐 Web Browser\n─────\nWhat you see on\nyour computer", x: 300, y: 60, w: 180, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let thirdParty = makeRect(label: "🔌 3rd Party App\n─────\nOther apps that\nconnect to us", x: 540, y: 60, w: 180, h: 80, bg: "#e0e7ff", stroke: "#3730a3")
        
        // Row 2: API Gateway (the front door)
        let gateway = makeRect(label: "🔒 API Gateway\n─────\nThe front door — checks\nwho you are before entering", x: 220, y: 220, w: 220, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        
        // Row 3: Services (the workers)
        let authSvc = makeRect(label: "🔑 Auth Service\n─────\nChecks passwords\n& permissions", x: 40, y: 400, w: 180, h: 80, bg: "#dcfce7", stroke: "#166534")
        let coreSvc = makeRect(label: "⚙️ \(title) Service\n─────\nDoes the main work\n(business logic)", x: 260, y: 400, w: 180, h: 80, bg: "#dcfce7", stroke: "#166534")
        let notifSvc = makeRect(label: "📨 Notifications\n─────\nSends emails, SMS\n& push alerts", x: 480, y: 400, w: 180, h: 80, bg: "#dcfce7", stroke: "#166534")
        
        // Row 4: Data (where things are stored)
        let db = makeRect(label: "🗄️ Database\n─────\nStores all data\nsafely on disk", x: 120, y: 580, w: 180, h: 80, bg: "#f1f5f9", stroke: "#334155")
        let cache = makeRect(label: "⚡ Cache (Redis)\n─────\nFast memory store\nfor quick lookups", x: 380, y: 580, w: 180, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        
        // Monitoring
        let monitor = makeRect(label: "📊 Monitoring\n─────\nWatches for errors\n& slow responses", x: 560, y: 260, w: 170, h: 70, bg: "#fee2e2", stroke: "#991b1b")
        
        elements += [mobile, web, thirdParty, gateway, authSvc, coreSvc, notifSvc, db, cache, monitor]
        
        // Arrows with descriptive labels
        elements.append(makeArrow(from: mobile, to: gateway, label: "sends request"))
        elements.append(makeArrow(from: web, to: gateway, label: "sends request"))
        elements.append(makeArrow(from: thirdParty, to: gateway, label: "API key"))
        elements.append(makeArrow(from: gateway, to: authSvc, label: "verify user"))
        elements.append(makeArrow(from: gateway, to: coreSvc, label: "forward"))
        elements.append(makeArrow(from: gateway, to: notifSvc, label: "events"))
        elements.append(makeArrow(from: coreSvc, to: db, label: "save & read"))
        elements.append(makeArrow(from: coreSvc, to: cache, label: "quick read"))
        elements.append(makeHArrow(from: gateway, to: monitor, label: "logs"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Login Flow
    // ──────────────────────────────────────────────
    
    private func loginFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let start = makeRect(label: "👤 Open Login Page\n─────\nUser opens the app\nand sees the login screen", x: cx, y: 60, w: 200, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let input = makeRect(label: "📝 Enter Email & Password\n─────\nType your username\nand secret password", x: cx, y: 220, w: 200, h: 80, bg: "#f1f5f9", stroke: "#334155")
        let validate = makeDiamond(label: "Correct\npassword?", x: cx - 10, y: 380, w: 150, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let error = makeRect(label: "❌ Wrong Password!\n─────\nShow error message\ntry again", x: 540, y: 380, w: 180, h: 80, bg: "#fee2e2", stroke: "#991b1b")
        let twoFA = makeDiamond(label: "Need\nextra code?", x: cx - 10, y: 560, w: 150, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let otp = makeRect(label: "📲 Enter Code (OTP)\n─────\nCheck your phone\nfor the secret code", x: 540, y: 560, w: 180, h: 80, bg: "#e0e7ff", stroke: "#3730a3")
        let success = makeRect(label: "✅ Welcome! Dashboard\n─────\nYou're logged in!\nEnjoy the app", x: cx, y: 740, w: 200, h: 80, bg: "#dcfce7", stroke: "#166534")
        
        elements += [start, input, validate, error, twoFA, otp, success]
        
        elements.append(makeArrow(from: start, to: input, label: "click login"))
        elements.append(makeArrow(from: input, to: validate, label: "submit"))
        elements.append(makeSideArrow(from: validate, to: error, label: "Wrong"))
        elements.append(makeArrow(from: validate, to: twoFA, label: "Correct"))
        elements.append(makeSideArrow(from: twoFA, to: otp, label: "Yes"))
        elements.append(makeArrow(from: twoFA, to: success, label: "No 2FA needed"))
        elements.append(makeArrow(from: otp, to: success, label: "Code OK"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Registration Flow
    // ──────────────────────────────────────────────
    
    private func registrationFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let start = makeRect(label: "📋 Registration Page\n─────\nNew user opens\nthe signup screen", x: cx, y: 60, w: 200, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let form = makeRect(label: "📝 Fill Out Form\n─────\nEnter name, email\n& choose a password", x: cx, y: 220, w: 200, h: 80, bg: "#f1f5f9", stroke: "#334155")
        let validate = makeDiamond(label: "Info\nlooks OK?", x: cx - 20, y: 380, w: 150, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let error = makeRect(label: "❌ Fix Errors\n─────\nSomething is wrong\n(bad email, short password)", x: 540, y: 380, w: 200, h: 80, bg: "#fee2e2", stroke: "#991b1b")
        let save = makeRect(label: "💾 Create Account\n─────\nSave your info\nin the database", x: cx, y: 540, w: 200, h: 80, bg: "#dcfce7", stroke: "#166534")
        let email = makeRect(label: "📧 Send Verification\n─────\nCheck your email inbox\nfor a confirmation link", x: cx, y: 700, w: 200, h: 80, bg: "#e0e7ff", stroke: "#3730a3")
        let done = makeRect(label: "✅ Welcome!\n─────\nAccount is ready\nstart using the app!", x: cx, y: 860, w: 200, h: 80, bg: "#dcfce7", stroke: "#166534")
        
        elements += [start, form, validate, error, save, email, done]
        
        elements.append(makeArrow(from: start, to: form, label: "click signup"))
        elements.append(makeArrow(from: form, to: validate, label: "submit"))
        elements.append(makeSideArrow(from: validate, to: error, label: "Invalid"))
        elements.append(makeArrow(from: validate, to: save, label: "All good"))
        elements.append(makeArrow(from: save, to: email, label: "send email"))
        elements.append(makeArrow(from: email, to: done, label: "confirmed"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Payment Flow
    // ──────────────────────────────────────────────
    
    private func paymentFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let cart = makeRect(label: "🛒 Shopping Cart\n─────\nReview what you\nwant to buy", x: cx, y: 60, w: 200, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let method = makeRect(label: "💳 Choose Payment\n─────\nPick: credit card,\nPayPal, Apple Pay...", x: cx, y: 220, w: 200, h: 80, bg: "#f1f5f9", stroke: "#334155")
        let process = makeRect(label: "🔄 Processing...\n─────\nThe bank checks\nif you have enough money", x: cx, y: 380, w: 200, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        let gateway = makeDiamond(label: "Payment\napproved?", x: cx - 10, y: 540, w: 150, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let fail = makeRect(label: "❌ Payment Failed\n─────\nCard declined or\nnot enough funds", x: 540, y: 540, w: 200, h: 80, bg: "#fee2e2", stroke: "#991b1b")
        let confirm = makeRect(label: "✅ Order Confirmed!\n─────\nPayment went through\nyour order is placed", x: cx, y: 720, w: 200, h: 80, bg: "#dcfce7", stroke: "#166534")
        let receipt = makeRect(label: "📧 Email Receipt\n─────\nCheck your email\nfor the receipt", x: cx, y: 880, w: 200, h: 80, bg: "#e0e7ff", stroke: "#3730a3")
        
        elements += [cart, method, process, gateway, fail, confirm, receipt]
        
        elements.append(makeArrow(from: cart, to: method, label: "checkout"))
        elements.append(makeArrow(from: method, to: process, label: "pay now"))
        elements.append(makeArrow(from: process, to: gateway, label: "wait..."))
        elements.append(makeSideArrow(from: gateway, to: fail, label: "Declined"))
        elements.append(makeArrow(from: gateway, to: confirm, label: "Approved"))
        elements.append(makeArrow(from: confirm, to: receipt, label: "send"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Order Flow
    // ──────────────────────────────────────────────
    
    private func orderFlow() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        let browse = makeRect(label: "🔍 Browse Products\n─────\nLook through the store\nand find what you like", x: cx, y: 60, w: 200, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let cart = makeRect(label: "🛒 Add to Cart\n─────\nPick items and put\nthem in your basket", x: cx, y: 220, w: 200, h: 80, bg: "#f1f5f9", stroke: "#334155")
        let checkout = makeRect(label: "💳 Checkout & Pay\n─────\nEnter your address\nand payment info", x: cx, y: 380, w: 200, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        let payment = makeDiamond(label: "Payment\nOK?", x: cx - 20, y: 540, w: 150, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let error = makeRect(label: "❌ Try Again\n─────\nSomething went wrong\ncheck your card info", x: 540, y: 540, w: 200, h: 80, bg: "#fee2e2", stroke: "#991b1b")
        let prepare = makeRect(label: "📦 Packing Order\n─────\nWarehouse picks and\npacks your items", x: cx, y: 720, w: 200, h: 80, bg: "#e0e7ff", stroke: "#3730a3")
        let ship = makeRect(label: "🚚 Shipping\n─────\nYour package is on\nits way to you!", x: cx, y: 880, w: 200, h: 80, bg: "#dcfce7", stroke: "#166534")
        let deliver = makeRect(label: "✅ Delivered!\n─────\nPackage arrived\nenjoy your order!", x: cx, y: 1040, w: 200, h: 80, bg: "#dcfce7", stroke: "#166534")
        
        elements += [browse, cart, checkout, payment, error, prepare, ship, deliver]
        
        elements.append(makeArrow(from: browse, to: cart, label: "add item"))
        elements.append(makeArrow(from: cart, to: checkout, label: "checkout"))
        elements.append(makeArrow(from: checkout, to: payment, label: "pay"))
        elements.append(makeSideArrow(from: payment, to: error, label: "Failed"))
        elements.append(makeArrow(from: payment, to: prepare, label: "Success"))
        elements.append(makeArrow(from: prepare, to: ship, label: "ready"))
        elements.append(makeArrow(from: ship, to: deliver, label: "arrived"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: CI/CD Pipeline
    // ──────────────────────────────────────────────
    
    private func cicdPipeline() -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        
        // Vertical layout for better readability with multi-line labels
        let commit = makeRect(label: "📝 Developer Writes Code\n─────\nWrite new features\nor fix bugs", x: cx, y: 60, w: 220, h: 80, bg: "#dbeafe", stroke: "#1e40af")
        let push = makeRect(label: "⬆️ Push to Git\n─────\nUpload code changes\nto the repository", x: cx, y: 220, w: 220, h: 80, bg: "#f1f5f9", stroke: "#334155")
        let build = makeRect(label: "🔨 Build\n─────\nCompile all the code\ninto a runnable app", x: cx, y: 380, w: 220, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        let test = makeRect(label: "🧪 Run Tests\n─────\nAutomatically check\nnothing is broken", x: cx, y: 540, w: 220, h: 80, bg: "#fef9c3", stroke: "#854d0e")
        let pass = makeDiamond(label: "All tests\npassed?", x: cx - 10, y: 700, w: 150, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let fail = makeRect(label: "❌ Fix & Retry\n─────\nSomething broke!\nGo back and fix it", x: 540, y: 700, w: 200, h: 80, bg: "#fee2e2", stroke: "#991b1b")
        let staging = makeRect(label: "🚀 Deploy to Staging\n─────\nTest on a fake server\nbefore going live", x: cx, y: 880, w: 220, h: 80, bg: "#dcfce7", stroke: "#166534")
        let prod = makeRect(label: "✅ Deploy to Production\n─────\nLive for real users!\nEveryone can use it", x: cx, y: 1040, w: 220, h: 80, bg: "#dcfce7", stroke: "#166534")
        
        elements += [commit, push, build, test, pass, fail, staging, prod]
        
        elements.append(makeArrow(from: commit, to: push, label: "save"))
        elements.append(makeArrow(from: push, to: build, label: "trigger"))
        elements.append(makeArrow(from: build, to: test, label: "run"))
        elements.append(makeArrow(from: test, to: pass, label: "results"))
        elements.append(makeSideArrow(from: pass, to: fail, label: "Failed"))
        elements.append(makeArrow(from: pass, to: staging, label: "Passed"))
        elements.append(makeArrow(from: staging, to: prod, label: "approved"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Template: Database Schema
    // ──────────────────────────────────────────────
    
    private func databaseSchema(topic: String) -> [ExcalidrawElement] {
        var elements: [ExcalidrawElement] = []
        let title = topic.isEmpty ? "App" : topic
        
        let users = makeRect(label: "👤 Users Table\n═════\nid (unique number)\nname (your name)\nemail (your email)\npassword (secret)", x: 60, y: 80, w: 200, h: 110, bg: "#dbeafe", stroke: "#1e40af")
        let items = makeRect(label: "📦 \(title) Items\n═════\nid (unique number)\ntitle (item name)\nstatus (active/done)\ncreated_at (when made)", x: 340, y: 80, w: 200, h: 110, bg: "#dcfce7", stroke: "#166534")
        let orders = makeRect(label: "📋 Orders Table\n═════\nid (unique number)\nuser_id (who ordered)\ntotal (price)\ndate (when ordered)", x: 60, y: 320, w: 200, h: 110, bg: "#fef9c3", stroke: "#854d0e")
        let payments = makeRect(label: "💳 Payments Table\n═════\nid (unique number)\norder_id (which order)\namount (how much $)\nmethod (card/paypal)", x: 340, y: 320, w: 200, h: 110, bg: "#fee2e2", stroke: "#991b1b")
        let reviews = makeRect(label: "⭐ Reviews Table\n═════\nid (unique number)\nuser_id (who wrote it)\nitem_id (about what)\nrating (1-5 stars)", x: 200, y: 560, w: 200, h: 110, bg: "#e0e7ff", stroke: "#3730a3")
        
        elements += [users, items, orders, payments, reviews]
        
        elements.append(makeArrow(from: users, to: orders, label: "1 user → many orders"))
        elements.append(makeHArrow(from: orders, to: payments, label: "1 order → 1 payment"))
        elements.append(makeHArrow(from: users, to: items, label: "users create items"))
        elements.append(makeArrow(from: items, to: payments, label: "items in order"))
        elements.append(makeArrow(from: users, to: reviews, label: "users write reviews"))
        elements.append(makeArrow(from: items, to: reviews, label: "items get reviews"))
        
        return elements
    }
    
    // ──────────────────────────────────────────────
    // MARK: - Generic Flow (from keyword extraction)
    // ──────────────────────────────────────────────
    
    private func genericFlow(from prompt: String) -> [ExcalidrawElement] {
        let steps = extractSteps(prompt)
        var elements: [ExcalidrawElement] = []
        let cx: Double = 280
        let startY: Double = 80
        let gap: Double = 160  // more space for taller boxes
        
        // Alternate colors for visual variety
        let colors: [(bg: String, stroke: String)] = [
            ("#dbeafe", "#1e40af"),  // blue
            ("#f1f5f9", "#334155"),  // slate
            ("#fef9c3", "#854d0e"),  // yellow
            ("#dcfce7", "#166534"),  // green
            ("#e0e7ff", "#3730a3"),  // indigo
            ("#fee2e2", "#991b1b"),  // red
        ]
        
        // Emojis to add visual interest per step
        let emojis = ["🟢", "📋", "⚙️", "🔍", "💡", "🔄", "📦", "✅", "🚀", "📊"]
        
        var nodes: [ExcalidrawElement] = []
        for (i, step) in steps.enumerated() {
            let y = startY + Double(i) * gap
            let c = colors[i % colors.count]
            let emoji = emojis[i % emojis.count]
            let cleanStep = step.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = "\(emoji) \(cleanStep)"
            let node = makeRect(label: label, x: cx, y: y, w: 200, h: 70, bg: c.bg, stroke: c.stroke)
            nodes.append(node)
        }
        
        elements.append(contentsOf: nodes)
        
        // Connect sequentially with descriptive labels
        let connectorLabels = ["then", "next", "leads to", "followed by", "then", "next"]
        for i in 0..<(nodes.count - 1) {
            let lbl = connectorLabels[i % connectorLabels.count]
            elements.append(makeArrow(from: nodes[i], to: nodes[i + 1], label: lbl))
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
        w: Double = 220,
        h: Double = 80,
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
        w: Double = 180,
        h: Double = 120,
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
