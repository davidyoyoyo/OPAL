import SwiftUI

private enum ResearchMode: String, CaseIterable, Identifiable {
    case quick = "Quick"
    case deep = "Deep"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .quick: "A focused scan of the most promising sources."
        case .deep: "A broader, multi-stage search with more evidence checks."
        }
    }

    var estimate: String {
        switch self {
        case .quick: "Usually under 2 minutes"
        case .deep: "Target: 5–10 minutes"
        }
    }
}

struct ContentView: View {
    @State private var question = ""
    @State private var mode: ResearchMode = .deep
    @State private var showingSetupNote = false

    private let ink = Color(red: 0.12, green: 0.16, blue: 0.22)
    private let muted = Color(red: 0.43, green: 0.48, blue: 0.55)
    private let accent = Color(red: 0.20, green: 0.40, blue: 0.76)

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            mainPanel
        }
        .background(Color(red: 0.965, green: 0.972, blue: 0.982))
        .foregroundStyle(ink)
        .alert("Research engine setup", isPresented: $showingSetupNote) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("The native interface is in place. Next, we'll connect it to OPAL's local Python research engine so searches run for real.")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(accent)
                        .frame(width: 34, height: 34)
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white)
                }
                Text("opal")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                Text(".")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.leading, -10)
            }

            VStack(alignment: .leading, spacing: 8) {
                sidebarItem("Research", icon: "magnifyingglass", selected: true)
                sidebarItem("Saved research", icon: "bookmark")
                sidebarItem("Sources", icon: "square.stack.3d.up")
            }

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Text("LOCAL ENGINE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(muted)
                HStack(spacing: 8) {
                    Circle().fill(Color.orange).frame(width: 7, height: 7)
                    Text("Not connected yet")
                        .font(.system(size: 12, weight: .medium))
                }
                Text("Your research stays on this Mac, while source data is retrieved from external providers.")
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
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

                HStack(spacing: 12) {
                    ForEach(ResearchMode.allCases) { option in
                        modeCard(option)
                    }
                }
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.estimate)
                        .font(.system(size: 12, weight: .semibold))
                    Text("An engineering target, not a guaranteed completion time.")
                        .font(.system(size: 10))
                        .foregroundStyle(muted)
                }
                Spacer()
                Button {
                    showingSetupNote = true
                } label: {
                    HStack(spacing: 9) {
                        Text("Start research")
                        Image(systemName: "arrow.right")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? muted : accent,
                                in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 22)

            Spacer(minLength: 25)

            HStack(spacing: 9) {
                Image(systemName: "info.circle")
                Text("Survey measurements, public discussions and supporting research will always be reported as separate evidence types.")
            }
            .font(.system(size: 11))
            .foregroundStyle(muted)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(34)
        .frame(maxWidth: 920, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
