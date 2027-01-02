import SwiftUI
import Charts
import UniformTypeIdentifiers

private enum ResearchMode: String, CaseIterable, Identifiable {
    case quick = "Quick"
    case deep = "Deep"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .quick: "A smaller, faster scan of scholarly sources and public discussions."
        case .deep: "A broader search with larger source samples and more AI evidence reviews."
        }
    }

    var estimate: String {
        switch self {
        case .quick: "Up to 20 scholarly records per source"
        case .deep: "Up to 100 scholarly records per source"
        }
    }
}

enum EngineAPI {
    #if os(macOS)
    static let baseURL = URL(string: "http://127.0.0.1:8000")!
    static var isConfigured: Bool { true }
    #else
    static var configuredBaseURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "OPAL_API_BASE_URL") as? String,
              let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              url.host != nil else { return nil }
        return url
    }
    static var baseURL: URL {
        configuredBaseURL ?? URL(string: "https://api-not-configured.invalid")!
    }
    static var isConfigured: Bool { configuredBaseURL != nil }
    #endif

    static func checkHealth() async throws -> Bool {
        var request = URLRequest(url: baseURL.appendingPathComponent("health"))
        request.httpMethod = "GET"
        request.timeoutInterval = 5
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return false
        }
        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return payload?["status"] as? String == "ok"
    }

    static func runResearch(question: String, mode: String) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent("research"))
        request.httpMethod = "POST"
        request.timeoutInterval = 660
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["question": question, "mode": mode])
        return try await perform(request)
    }

    static func exportReport(rawResearchData: Data) async throws -> Data {
        let reportObject = try JSONSerialization.jsonObject(with: rawResearchData)
        let body = try JSONSerialization.data(withJSONObject: ["report": reportObject])
        var request = URLRequest(url: baseURL.appendingPathComponent("reports/export"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await perform(request)
    }

    private static func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw EngineError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let detail = payload?["detail"] as? String
            throw EngineError.server(detail ?? "The research engine returned HTTP \(http.statusCode).")
        }
        return data
    }
}

private enum EngineError: LocalizedError {
    case invalidResponse
    case server(String)
    case remoteNotConfigured

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The local engine returned an invalid response."
        case .server(let message):
            return message
        case .remoteNotConfigured:
            return "The iOS app needs an OPAL HTTPS research service. The Mac app runs the engine locally; the iOS service will be connected when the backend is deployed."
        }
    }
}

private struct ResearchPayload {
    let rawData: Data
    let status: String
    let sources: [SourceRow]
    let findings: [FindingRow]
    let discussions: [DiscussionRow]
    let opinions: [OpinionRow]
    let surveys: [SurveyRow]
    let sourceFailures: [String]
    let counts: [String: Int]
    let publicationYearCounts: [ReportCountRow]
    let evidenceTypeCounts: [ReportCountRow]
    let surveyMessage: String
    let discussionNote: String
    let discussionDistribution: [StanceRow]
    let synthesisOverview: String
    let synthesisPoints: [FindingRow]
    let coverageNote: String
    let aiStatus: String
    let aiDiagnostics: [String]
    let opinionReviewNote: String

    init(data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw EngineError.invalidResponse
        }

        func rows(_ key: String) -> [[String: Any]] {
            root[key] as? [[String: Any]] ?? []
        }

        func value(_ dictionary: [String: Any], _ key: String) -> String {
            if let string = dictionary[key] as? String { return string }
            if let number = dictionary[key] as? NSNumber { return number.stringValue }
            return ""
        }

        self.rawData = data
        self.status = value(root, "status").isEmpty ? "unknown" : value(root, "status")
        self.sources = rows("sources").map { item in
            SourceRow(
                id: value(item, "source_id").isEmpty ? value(item, "url") : value(item, "source_id"),
                title: value(item, "title"),
                url: value(item, "url"),
                sourceType: value(item, "source_type"),
                relevance: value(item, "topic_relevance"),
                opinionStatus: value(item, "opinion_status"),
                abstract: value(item, "abstract"),
                reviewedTextExcerpt: value(item, "reviewed_text_excerpt"),
                reviewedTextType: value(item, "reviewed_text_type"),
                contentStatus: value(item, "content_status"),
                accessStatus: value(item, "access_status"),
                license: value(item, "license"),
                pdfURL: value(item, "pdf_url")
            )
        }
        self.findings = rows("findings").map { item in
            FindingRow(
                id: value(item, "id").isEmpty ? UUID().uuidString : value(item, "id"),
                title: value(item, "title"),
                summary: value(item, "summary"),
                sourceTitle: value(item, "source_title"),
                sourceURL: value(item, "source_url"),
                evidenceType: value(item, "evidence_type")
            )
        }
        self.discussions = rows("discussion_results").map { item in
            DiscussionRow(
                id: value(item, "id").isEmpty ? UUID().uuidString : value(item, "id"),
                platform: value(item, "platform"),
                text: value(item, "text"),
                url: value(item, "source_url"),
                stance: value(item, "stance")
            )
        }
        self.opinions = rows("opinions").map { item in
            OpinionRow(
                id: value(item, "evidence_id").isEmpty ? UUID().uuidString : value(item, "evidence_id"),
                sourceTitle: value(item, "source_title"),
                sourceURL: value(item, "source_url"),
                text: value(item, "text"),
                stance: value(item, "stance"),
                target: value(item, "target"),
                confidence: (item["confidence"] as? NSNumber)?.doubleValue,
                evidenceUnit: value(item, "evidence_unit"),
                personCountStatus: value(item, "person_count_status"),
                context: value(item, "context")
            )
        }
        self.surveys = rows("survey_results").map { item in
            SurveyRow(
                id: UUID().uuidString,
                study: value(item, "study_title"),
                question: value(item, "question"),
                population: value(item, "population"),
                geography: value(item, "geography"),
                fieldDates: value(item, "field_dates"),
                sampleSize: (item["sample_size"] as? NSNumber)?.intValue,
                answer: value(item, "answer_option"),
                stance: value(item, "stance"),
                responseCount: (item["response_count"] as? NSNumber)?.intValue,
                reportedPercentage: (item["reported_percentage"] as? NSNumber)?.doubleValue,
                calculatedPercentage: (item["calculated_percentage"] as? NSNumber)?.doubleValue,
                baseN: (item["base_n"] as? NSNumber)?.intValue,
                sourceURL: value(item, "source_url"),
                methodNotes: value(item, "method_notes")
            )
        }

        var failures: [String] = []
        for key in ["source_failures", "survey_source_failures", "discussion_source_failures"] {
            for item in rows(key) {
                let source = value(item, "source")
                let error = value(item, "error")
                failures.append(error.isEmpty ? source : "\(source): \(error)")
            }
        }
        self.sourceFailures = failures

        let rawCounts = root["report_counts"] as? [String: Any] ?? [:]
        var parsedCounts: [String: Int] = [:]
        for key in [
            "sources_discovered", "sources_reviewed", "full_text_sources",
            "abstract_only_sources", "topic_relevant_sources",
            "uncertain_relevance_sources", "sources_with_opinions",
            "opinion_statements", "public_discussion_posts_reviewed",
            "public_discussion_opinions"
        ] {
            if let number = rawCounts[key] as? NSNumber {
                parsedCounts[key] = number.intValue
            }
        }
        self.counts = parsedCounts
        self.publicationYearCounts = rows("publication_year_distribution").compactMap { item in
            guard let year = item["year"] as? NSNumber,
                  let count = item["count"] as? NSNumber else { return nil }
            return ReportCountRow(label: year.stringValue, count: count.intValue)
        }.sorted { (Int($0.label) ?? 0) < (Int($1.label) ?? 0) }
        self.evidenceTypeCounts = rows("evidence_type_distribution").compactMap { item in
            let label = value(item, "evidence_type")
            guard !label.isEmpty,
                  let count = item["count"] as? NSNumber else { return nil }
            return ReportCountRow(
                label: label.replacingOccurrences(of: "_", with: " ").capitalized,
                count: count.intValue
            )
        }.sorted { $0.label < $1.label }

        let metadata = root["metadata"] as? [String: Any] ?? [:]
        self.coverageNote = metadata["coverage_note"] as? String ?? ""
        let survey = root["survey_data_status"] as? [String: Any] ?? [:]
        self.surveyMessage = survey["message"] as? String ?? "No survey summary was returned."
        let discussion = root["discussion_analysis"] as? [String: Any] ?? [:]
        self.discussionNote = discussion["note"] as? String ?? "Discussion classification was not returned."
        let distribution = discussion["stance_distribution"] as? [[String: Any]] ?? []
        self.discussionDistribution = distribution.map { item in
            StanceRow(
                id: value(item, "stance"),
                stance: value(item, "stance"),
                count: (item["count"] as? NSNumber)?.intValue ?? 0,
                percentage: (item["percentage"] as? NSNumber)?.doubleValue
            )
        }
        let synthesis = root["evidence_synthesis"] as? [String: Any] ?? [:]
        self.synthesisOverview = synthesis["overview"] as? String ?? ""
        let points = synthesis["key_points"] as? [[String: Any]] ?? []
        self.synthesisPoints = points.map { item in
            FindingRow(
                id: value(item, "source_title") + value(item, "text"),
                title: "Key finding",
                summary: value(item, "text"),
                sourceTitle: value(item, "source_title"),
                sourceURL: value(item, "source_url"),
                evidenceType: "abstract"
            )
        }
        let ai = root["ai_processing"] as? [String: Any] ?? [:]
        self.aiStatus = ai["status"] as? String ?? "unknown"
        let scholarlyErrors = ai["scholarly_batch_errors"] as? [String] ?? []
        let discussionErrors = ai["discussion_batch_errors"] as? [String] ?? []
        self.aiDiagnostics = scholarlyErrors.map { "Scholarly review: \($0)" }
            + discussionErrors.map { "Public discussion review: \($0)" }
        let review = root["source_opinion_review"] as? [String: Any] ?? [:]
        self.opinionReviewNote = review["note"] as? String ?? "No opinion review details were returned."
    }
}

private struct ReportCountRow: Identifiable {
    let label: String
    let count: Int
    var id: String { label }
}

private struct SourceRow: Identifiable {
    let id: String
    let title: String
    let url: String
    let sourceType: String
    let relevance: String
    let opinionStatus: String
    let abstract: String
    let reviewedTextExcerpt: String
    let reviewedTextType: String
    let contentStatus: String
    let accessStatus: String
    let license: String
    let pdfURL: String
}

private struct FindingRow: Identifiable {
    let id: String
    let title: String
    let summary: String
    let sourceTitle: String
    let sourceURL: String
    let evidenceType: String
}

private struct DiscussionRow: Identifiable {
    let id: String
    let platform: String
    let text: String
    let url: String
    let stance: String
}

private struct OpinionRow: Identifiable {
    let id: String
    let sourceTitle: String
    let sourceURL: String
    let text: String
    let stance: String
    let target: String
    let confidence: Double?
    let evidenceUnit: String
    let personCountStatus: String
    let context: String
}

private struct StanceRow: Identifiable {
    let id: String
    let stance: String
    let count: Int
    let percentage: Double?
}

private struct SurveyRow: Identifiable {
    let id: String
    let study: String
    let question: String
    let population: String
    let geography: String
    let fieldDates: String
    let sampleSize: Int?
    let answer: String
    let stance: String
    let responseCount: Int?
    let reportedPercentage: Double?
    let calculatedPercentage: Double?
    let baseN: Int?
    let sourceURL: String
    let methodNotes: String
}

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var question = ""
    @State private var mode: ResearchMode = .deep
    @State private var engineConnected = false
    @State private var isSearching = false
    @State private var isExporting = false
    @State private var engineMessage = "Checking local engine…"
    @State private var requestError: String?
    @State private var research: ResearchPayload?
    @State private var exportDocument: ExcelReportDocument?
    @State private var showingFileExporter = false
    @StateObject private var modelDownloadStatus = OPALModelDownloadStatus.shared

    private let ink = Color(red: 0.12, green: 0.16, blue: 0.22)
    private let muted = Color(red: 0.43, green: 0.48, blue: 0.55)
    private let accent = Color(red: 0.20, green: 0.40, blue: 0.76)

    private var exportContentType: UTType {
        #if os(macOS)
        UTType(filenameExtension: "xlsx") ?? .data
        #else
        .json
        #endif
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                ScrollView { mainPanel }
            } else {
                HStack(spacing: 0) {
                    sidebar
                    ScrollView { mainPanel }
                }
            }
        }
        .background(Color(red: 0.965, green: 0.972, blue: 0.982))
        .foregroundStyle(ink)
        .fileExporter(
            isPresented: $showingFileExporter,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: "opal-research-report"
        ) { result in
            if case .failure(let error) = result {
                requestError = "Excel export failed: \(error.localizedDescription)"
            }
            exportDocument = nil
        }
        .task {
            await startEngineAutomatically()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("OPAL")
                .font(.system(size: 22, weight: .semibold, design: .rounded))

            VStack(alignment: .leading, spacing: 8) {
                sidebarItem("Research", icon: "magnifyingglass", selected: true)
                sidebarItem("Saved research", icon: "bookmark")
                sidebarItem("Sources", icon: "square.stack.3d.up")
            }

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Text("RESEARCH CONNECTION")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(muted)
                HStack(spacing: 8) {
                    Circle()
                        .fill(engineConnected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(engineConnected ? "Connected" : "Not connected")
                        .font(.system(size: 12, weight: .medium))
                }
                Text(engineConnected ? connectionReadyMessage : engineMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Check connection") {
                    Task { await refreshEngineStatus() }
                }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(accent)
            }
            .padding(13)
            .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(22)
        .frame(width: 238)
        .background(Color(red: 0.94, green: 0.953, blue: 0.97))
        .overlay(alignment: .trailing) {
            Rectangle().fill(ink.opacity(0.07)).frame(width: 1)
        }
    }

    private func sidebarItem(_ title: String, icon: String, selected: Bool = false) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).frame(width: 17)
            Text(title)
            Spacer()
        }
        .font(.system(size: 13, weight: selected ? .semibold : .medium))
        .foregroundStyle(selected ? accent : muted)
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(selected ? accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 9))
    }

    private var mainPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if horizontalSizeClass == .compact {
                VStack(alignment: .leading, spacing: 10) {
                    Text("RESEARCH WORKSPACE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(muted)
                    Text("Start with a question.")
                        .font(.system(size: 27, weight: .semibold, design: .rounded))
                    HStack(spacing: 7) {
                        Image(systemName: "lock.shield")
                        Text("Private · No account")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(muted)
                    HStack(alignment: .top, spacing: 7) {
                        Circle()
                            .fill(engineConnected ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                            .padding(.top, 4)
                        Text(engineConnected ? connectionReadyMessage : engineMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button("Retry") {
                            Task { await refreshEngineStatus() }
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(accent)
                    }
                }
                .padding(.bottom, 22)
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RESEARCH WORKSPACE")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(muted)
                        Text("Start with a question.")
                            .font(.system(size: 27, weight: .semibold, design: .rounded))
                    }
                    Spacer()
                    HStack(spacing: 7) {
                        Image(systemName: "lock.shield")
                        Text("Private · No account")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(muted)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(.white, in: Capsule())
                }
                .padding(.bottom, 28)
            }

            VStack(alignment: .leading, spacing: 13) {
                Text("WHAT DO YOU WANT TO UNDERSTAND?")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(muted)

                TextEditor(text: $question)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 105, maxHeight: 145)
                    .padding(10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(ink.opacity(0.10), lineWidth: 1)
                    }
                    .overlay(alignment: .topLeading) {
                        if question.isEmpty {
                            Text("e.g. What do people think about a four-day working week?")
                                .font(.system(size: 15))
                                .foregroundStyle(muted.opacity(0.75))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }

                HStack(spacing: 8) {
                    exampleQuestion("Four-day work week")
                    exampleQuestion("Trust in public institutions")
                    exampleQuestion("University preferences")
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("RESEARCH DEPTH")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(muted)
                    .padding(.top, 25)

                if horizontalSizeClass == .compact {
                    VStack(spacing: 10) {
                        ForEach(ResearchMode.allCases) { option in
                            modeCard(option)
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        ForEach(ResearchMode.allCases) { option in
                            modeCard(option)
                        }
                    }
                }
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isSearching ? "Research is running…" : mode.estimate)
                        .font(.system(size: 12, weight: .semibold))
                    Text("Search times depend on the connected sources and their response times.")
                        .font(.system(size: 10))
                        .foregroundStyle(muted)
                }
                Spacer()
                Button {
                    Task { await startResearch() }
                } label: {
                    HStack(spacing: 9) {
                        if isSearching {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Text("Start research")
                            Image(systemName: "arrow.right")
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(canStartResearch ? accent : muted,
                                in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!canStartResearch)
            }
            .padding(.top, 22)

            if let requestError {
                Label(requestError, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                    .padding(.top, 14)
            }

            if let modelProgress = modelDownloadStatus.progress {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Downloading on-device AI model")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("\(Int(modelProgress * 100))%")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    ProgressView(value: modelProgress)
                    Text("This is a one-time download. OPAL verifies the file before using it.")
                        .font(.system(size: 10))
                        .foregroundStyle(muted)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                .padding(.top, 14)
            }

            if let research {
                resultsPanel(research)
                    .padding(.top, 28)
            }

            HStack(spacing: 9) {
                Image(systemName: "info.circle")
                Text("Survey measurements, public discussions and supporting research are reported as separate evidence types.")
            }
            .font(.system(size: 11))
            .foregroundStyle(muted)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 25)
        }
        .padding(horizontalSizeClass == .compact ? 18 : 34)
        .frame(maxWidth: 920, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var connectionReadyMessage: String {
        #if os(macOS)
        "Local research engine ready. AI analysis stays on this device; a fallback model may download automatically on first use."
        #else
        "Connected to the OPAL research service."
        #endif
    }

    private var canStartResearch: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && engineConnected
            && !isSearching
    }

    private func resultsPanel(_ result: ResearchPayload) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RESEARCH RESULTS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.3)
                        .foregroundStyle(muted)
                    Text(result.status.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                }
                Spacer()
                Button {
                    Task { await exportReport(result) }
                } label: {
                    HStack(spacing: 7) {
                        if isExporting { ProgressView().controlSize(.small) }
                        else { Image(systemName: "tablecells") }
                        #if os(macOS)
                        Text("Export Excel")
                        #else
                        Text("Export JSON")
                        #endif
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 10)], spacing: 10) {
                metricCard("Sources discovered", value: result.counts["sources_discovered"])
                metricCard("Sources reviewed", value: result.counts["sources_reviewed"])
                metricCard("Reviewed, no opinion", value: result.counts["scholarly_sources_reviewed_without_opinion"])
                metricCard("Full-text sources", value: result.counts["full_text_sources"])
                metricCard("Abstract-only", value: result.counts["abstract_only_sources"])
                metricCard("Topic-relevant", value: result.counts["topic_relevant_sources"])
                metricCard("Uncertain relevance", value: result.counts["uncertain_relevance_sources"])
                metricCard("Opinion sources", value: result.counts["sources_with_opinions"])
                metricCard("Opinion statements", value: result.counts["opinion_statements"])
                metricCard("Discussion posts reviewed", value: result.counts["public_discussion_posts_reviewed"])
                metricCard("Public discussion opinions", value: result.counts["public_discussion_opinions"])
            }

            if !result.publicationYearCounts.isEmpty {
                resultSection("Studies by publication year", count: result.publicationYearCounts.reduce(0) { $0 + $1.count }) {
                    Chart(result.publicationYearCounts) { item in
                        BarMark(
                            x: .value("Year", item.label),
                            y: .value("Studies", item.count)
                        )
                    }
                    .frame(height: 170)
                    .chartYAxisLabel("Studies")
                    .accessibilityLabel("Number of retrieved studies by publication year")
                }
            }

            if !result.evidenceTypeCounts.isEmpty {
                resultSection("Verified evidence by type", count: result.evidenceTypeCounts.reduce(0) { $0 + $1.count }) {
                    Chart(result.evidenceTypeCounts) { item in
                        BarMark(
                            x: .value("Verified sources", item.count),
                            y: .value("Evidence type", item.label)
                        )
                    }
                    .frame(height: max(130, CGFloat(result.evidenceTypeCounts.count) * 34))
                    .chartXAxisLabel("Verified source passages")
                    .accessibilityLabel("Verified evidence passages by evidence type")
                }
            }

            if !result.coverageNote.isEmpty {
                Text(result.coverageNote)
                    .font(.system(size: 10))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !result.synthesisOverview.isEmpty || !result.synthesisPoints.isEmpty {
                resultSection("Research brief", count: result.synthesisPoints.count) {
                    if !result.synthesisOverview.isEmpty {
                        Text(result.synthesisOverview)
                            .font(.system(size: 12))
                    }
                    ForEach(result.synthesisPoints) { point in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(point.summary)
                                .font(.system(size: 12))
                            if let url = URL(string: point.sourceURL), !point.sourceURL.isEmpty {
                                Link(point.sourceTitle.isEmpty ? "Open source" : point.sourceTitle, destination: url)
                                    .font(.system(size: 10, weight: .medium))
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }

            resultSection("Opinion evidence", count: result.opinions.count) {
                if result.opinions.isEmpty {
                    Text("No verified opinion excerpts were returned for this search.")
                        .font(.system(size: 11))
                        .foregroundStyle(muted)
                }
                ForEach(result.opinions) { opinion in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(opinion.stance.isEmpty ? "Opinion identified" : opinion.stance.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.system(size: 11, weight: .semibold))
                                Spacer()
                                if let confidence = opinion.confidence {
                                    Text("\(Int(confidence * 100))% confidence")
                                        .font(.system(size: 10))
                                        .foregroundStyle(muted)
                                }
                            }
                            Text("“\(opinion.text)”")
                                .font(.system(size: 12))
                            if !opinion.target.isEmpty {
                                Text("Topic: \(opinion.target)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(muted)
                            }
                            if !opinion.context.isEmpty {
                                Text(opinion.context)
                                    .font(.system(size: 11))
                                    .foregroundStyle(muted)
                            }
                            Text("Evidence: \(opinion.evidenceUnit) · Person count: \(opinion.personCountStatus)")
                                .font(.system(size: 9))
                                .foregroundStyle(muted)
                            if let url = URL(string: opinion.sourceURL), !opinion.sourceURL.isEmpty {
                                Link(opinion.sourceTitle.isEmpty ? "Open source" : opinion.sourceTitle, destination: url)
                                    .font(.system(size: 10, weight: .medium))
                            }
                        }
                        .padding(.vertical, 8)
                    }
                Text(result.opinionReviewNote)
                    .font(.system(size: 10))
                    .foregroundStyle(muted)
                if !result.aiDiagnostics.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI review diagnostics")
                            .font(.system(size: 10, weight: .semibold))
                        ForEach(Array(result.aiDiagnostics.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.top, 5)
                }
            }

            if !result.findings.isEmpty {
                resultSection("Supporting research", count: result.findings.count) {
                    ForEach(result.findings) { finding in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(finding.sourceTitle.isEmpty ? finding.title : finding.sourceTitle)
                                .font(.system(size: 13, weight: .semibold))
                            Text(finding.summary)
                                .font(.system(size: 12))
                                .foregroundStyle(muted)
                            if let url = URL(string: finding.sourceURL), !finding.sourceURL.isEmpty {
                                Link("Open source", destination: url)
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }

            resultSection("Sources reviewed", count: result.sources.count) {
                ForEach(result.sources.prefix(40)) { source in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            if let url = URL(string: source.url), !source.url.isEmpty {
                                Link(source.title.isEmpty ? source.url : source.title, destination: url)
                                    .font(.system(size: 12, weight: .semibold))
                            } else {
                                Text(source.title.isEmpty ? "Untitled source" : source.title)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Spacer()
                            Text(source.opinionStatus.replacingOccurrences(of: "_", with: " "))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(muted)
                        }
                        Text("\(source.sourceType) · \(source.relevance.replacingOccurrences(of: "_", with: " ")) · \(source.contentStatus)")
                            .font(.system(size: 10))
                            .foregroundStyle(muted)
                        if !source.accessStatus.isEmpty {
                            Text([source.accessStatus, source.license].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 9))
                                .foregroundStyle(muted)
                        }
                        if let pdf = URL(string: source.pdfURL), !source.pdfURL.isEmpty {
                            Link("Open available PDF", destination: pdf)
                                .font(.system(size: 10, weight: .medium))
                        }
                        if !source.reviewedTextExcerpt.isEmpty {
                            Text(source.reviewedTextType == "open_access_pdf_text"
                                 ? "Reviewed full-text excerpt"
                                 : "Reviewed abstract excerpt")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(muted)
                            Text(source.reviewedTextExcerpt)
                                .font(.system(size: 11))
                                .foregroundStyle(muted)
                                .lineLimit(6)
                        } else if !source.abstract.isEmpty {
                            Text(source.abstract)
                                .font(.system(size: 11))
                                .foregroundStyle(muted)
                                .lineLimit(4)
                        }
                    }
                    .padding(.vertical, 7)
                }
                if result.sources.count > 40 {
                    Text("Showing 40 of \(result.sources.count) source records. The Excel export contains the full report payload.")
                        .font(.system(size: 10))
                        .foregroundStyle(muted)
                }
            }

            resultSection("Public discussion posts", count: result.discussions.count) {
                if !result.discussionDistribution.isEmpty {
                    ForEach(result.discussionDistribution) { item in
                        HStack {
                            Text(item.stance.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.system(size: 11, weight: .medium))
                            Spacer()
                            Text("\(item.count) posts")
                                .font(.system(size: 10))
                                .foregroundStyle(muted)
                            if let percentage = item.percentage {
                                Text(String(format: "%.1f%%", percentage))
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                    }
                }
                ForEach(result.discussions.prefix(80)) { post in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(post.platform.isEmpty ? "Public post" : post.platform)
                                .font(.system(size: 11, weight: .semibold))
                            Spacer()
                            Text(post.stance.isEmpty ? "Not classified" : post.stance)
                                .font(.system(size: 10))
                                .foregroundStyle(muted)
                        }
                        Text(post.text)
                            .font(.system(size: 12))
                        if let url = URL(string: post.url), !post.url.isEmpty {
                            Link("View post", destination: url)
                                .font(.system(size: 10, weight: .medium))
                        }
                    }
                    .padding(.vertical, 7)
                }
                Text(result.discussionNote)
                    .font(.system(size: 10))
                    .foregroundStyle(muted)
            }

            resultSection("Survey measurements", count: result.surveys.count) {
                if result.surveys.isEmpty {
                    Text(result.surveyMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(muted)
                } else {
                    ForEach(result.surveys) { survey in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(survey.study.isEmpty ? "Survey result" : survey.study)
                                .font(.system(size: 12, weight: .semibold))
                            Text(survey.question)
                                .font(.system(size: 11))
                            Text([survey.population, survey.geography, survey.fieldDates].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 10))
                                .foregroundStyle(muted)
                            HStack {
                                Text(survey.answer.isEmpty ? survey.stance : survey.answer)
                                    .font(.system(size: 11, weight: .medium))
                                Spacer()
                                if let percentage = survey.reportedPercentage ?? survey.calculatedPercentage {
                                    Text(String(format: "%.1f%%", percentage))
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                } else if let count = survey.responseCount {
                                    Text("\(count) responses")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                            }
                            Text("Base n: \(survey.baseN.map(String.init) ?? "not reported") · Sample size: \(survey.sampleSize.map(String.init) ?? "not reported")")
                                .font(.system(size: 9))
                                .foregroundStyle(muted)
                            if !survey.methodNotes.isEmpty {
                                Text(survey.methodNotes)
                                    .font(.system(size: 10))
                                    .foregroundStyle(muted)
                            }
                            if let url = URL(string: survey.sourceURL), !survey.sourceURL.isEmpty {
                                Link("Open survey source", destination: url)
                                    .font(.system(size: 10, weight: .medium))
                            }
                        }
                        .padding(.vertical, 7)
                    }
                }
            }

            Text("AI processing: \(result.aiStatus.replacingOccurrences(of: "_", with: " "))")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(muted)

            if !result.sourceFailures.isEmpty {
                resultSection("Source warnings", count: result.sourceFailures.count) {
                    ForEach(Array(result.sourceFailures.enumerated()), id: \.offset) { item in
                        Text(item.element)
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(18)
        .background(.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).stroke(ink.opacity(0.08), lineWidth: 1)
        }
    }

    private func metricCard(_ title: String, value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value.map { String($0) } ?? "—")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(red: 0.965, green: 0.972, blue: 0.982), in: RoundedRectangle(cornerRadius: 9))
    }

    private func resultSection<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(String(count)).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
            }
            content()
        }
        .padding(.top, 5)
    }

    private func restartEngineAfterSettingsChange() async {
        #if os(macOS)
        engineMessage = "Restarting the research engine with updated AI settings…"
        do {
            try await EngineRuntime.shared.restartWithCurrentSettings()
            engineConnected = true
            let configured = (try? AISettingsKeychain.load()) != nil
            engineMessage = configured
                ? "Research engine ready. AI interpretation is configured."
                : "Research engine ready. AI interpretation is disabled."
        } catch {
            engineConnected = false
            requestError = error.localizedDescription
            engineMessage = error.localizedDescription
        }
        #endif
    }

    private func startEngineAutomatically() async {
        #if os(macOS)
        engineMessage = "Starting the local research engine…"
        do {
            try await EngineRuntime.shared.ensureRunning()
            engineConnected = true
            engineMessage = "Local research engine ready. AI analysis stays on this device; a fallback model may download automatically on first use."
        } catch {
            engineConnected = false
            engineMessage = error.localizedDescription
            requestError = error.localizedDescription
        }
        #else
        engineConnected = true
        engineMessage = "On-device research is ready. Scholarly records are retrieved online; AI analysis stays on this iPhone. A fallback model may download automatically on first use."
        #endif
    }

    private func refreshEngineStatus() async {
        #if os(macOS)
        do {
            try await EngineRuntime.shared.ensureRunning()
            engineConnected = true
            engineMessage = "Local research engine ready. AI analysis stays on this device; a fallback model may download automatically on first use."
        } catch {
            engineConnected = false
            engineMessage = error.localizedDescription
        }
        #else
        engineConnected = true
        engineMessage = "On-device research is ready. Scholarly records are retrieved online; AI analysis stays on this iPhone. A fallback model may download automatically on first use."
        #endif
    }

    private func startResearch() async {
        let trimmedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuestion.isEmpty, !isSearching else { return }

        isSearching = true
        requestError = nil
        research = nil
        do {
            #if os(macOS)
            try await EngineRuntime.shared.ensureRunning()
            #endif
            engineConnected = true
            let data: Data
            #if os(macOS)
            data = try await EngineAPI.runResearch(question: trimmedQuestion, mode: mode.rawValue.lowercased())
            #else
            data = try await OPALNativeIOSResearchEngine.shared.runResearch(
                question: trimmedQuestion,
                mode: mode.rawValue.lowercased()
            )
            #endif
            research = try ResearchPayload(data: data)
            engineConnected = true
            engineMessage = connectionReadyMessage
        } catch {
            requestError = error.localizedDescription
            await refreshEngineStatus()
        }
        isSearching = false
    }

    private func exportReport(_ result: ResearchPayload) async {
        isExporting = true
        requestError = nil
        do {
            #if os(macOS)
            let data = try await EngineAPI.exportReport(rawResearchData: result.rawData)
            #else
            let data = result.rawData
            #endif
            exportDocument = ExcelReportDocument(data: data)
            showingFileExporter = true
        } catch {
            requestError = "Excel export failed: \(error.localizedDescription)"
        }
        isExporting = false
    }

    private func exampleQuestion(_ title: String) -> some View {
        Button(title) {
            switch title {
            case "Four-day work week":
                question = "Do people support a four-day working week?"
            case "Trust in public institutions":
                question = "How much do people trust public institutions?"
            default:
                question = "What matters most to people when choosing a university?"
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(muted)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white, in: Capsule())
        .buttonStyle(.plain)
    }

    private func modeCard(_ option: ResearchMode) -> some View {
        let selected = mode == option
        return Button {
            mode = option
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(option.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(selected ? accent : muted.opacity(0.55))
                }
                Text(option.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(option.estimate)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(selected ? accent : muted)
            }
            .padding(15)
            .frame(maxWidth: .infinity, minHeight: 105, alignment: .topLeading)
            .background(selected ? accent.opacity(0.055) : .white, in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .stroke(selected ? accent.opacity(0.55) : ink.opacity(0.09), lineWidth: selected ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
    }
}


private struct ExcelReportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [UTType(filenameExtension: "xlsx") ?? .data, .json] }
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
