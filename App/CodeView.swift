import SwiftUI

/// 选验证码发到哪里，然后填验证码。
struct CodeView: View {
    let model: HomeModel
    let credentials: Credentials
    let challenge: CodeChallenge
    let onSuccess: () -> Void

    private static let wrongLimit = 3

    @State private var destinations: [CodeDestination] = []
    @State private var sentTo: CodeDestination?
    @State private var canResendAt = Date.distantPast
    @State private var code = ""
    @State private var wrongCodes = 0
    @State private var message: String?
    @State private var failure: FetchReport?

    var body: some View {
        Form {
            Section {
                ForEach(destinations) { destination in
                    Button {
                        Task { await send(to: destination) }
                    } label: {
                        HStack {
                            Text(destination.title)
                            Spacer()
                            Text(sentTo == destination ? "再发一次" : "发送")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if destinations.isEmpty {
                    if model.isBusy {
                        ProgressView()
                    } else {
                        Button("再试一次") { Task { await loadDestinations() } }
                    }
                }
            } header: {
                Text("验证码发到哪里")
            } footer: {
                Text("Pepephone 要确认是你本人。点一下才会发，不点不发。")
            }

            if let sentTo {
                Section {
                    TextField("6 位验证码", text: $code)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numberPad)
                        .font(.title2.monospacedDigit())
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if model.isBusy {
                                ProgressView()
                            } else {
                                Text("登录").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(answer == nil || wrongCodes >= Self.wrongLimit)
                } header: {
                    Text("已发到\(sentTo.title)")
                } footer: {
                    Text("验证码只填在这里，不要发给任何人。")
                }
            }

            if let message {
                Section {
                    Text(message)
                        .foregroundStyle(Theme.red)
                    if let failure {
                        NavigationLink("查看出错原因") { DiagnosticsContent(report: failure) }
                    }
                }
            }
        }
        .disabled(model.isBusy)
        .navigationTitle("填验证码")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.isBusy)
        .task {
            // 看完出错原因返回时会再次进来，已经有了就不用再查。
            if destinations.isEmpty { await loadDestinations() }
        }
    }

    private var answer: CodeAnswer? {
        CodeAnswer(code.filter { !$0.isWhitespace }, for: challenge)
    }

    private func loadDestinations() async {
        clearMessage()
        switch await model.codeDestinations(challenge) {
        case .success(let list):
            destinations = list
            #if DEBUG
            // 截图里也要看得到输入框。
            if model.isDemo { sentTo = list.first }
            #endif
        case .failure(let error): show(error.report)
        }
    }

    private func send(to destination: CodeDestination) async {
        clearMessage()
        let wait = canResendAt.timeIntervalSinceNow
        guard wait <= 0 else {
            message = "刚发过，再等 \(Int(wait.rounded(.up))) 秒。"
            return
        }
        switch await model.sendCode(challenge, to: destination) {
        case .success(let seconds):
            sentTo = destination
            canResendAt = Date().addingTimeInterval(seconds)
            code = ""
        case .failure(let error):
            show(error.report)
        }
    }

    private func submit() {
        guard let answer else { return }
        clearMessage()
        Task {
            switch await model.logIn(credentials, answer: answer) {
            case .done:
                onSuccess()
            case .codeNeeded:
                message = "验证码没有通过，请回上一页重新登录。"
            case .failed(let report):
                show(report)
                guard report.cause == .wrongCode else { return }
                wrongCodes += 1
                code = ""
                if wrongCodes >= Self.wrongLimit {
                    message = "验证码连续 \(Self.wrongLimit) 次不对，先停一下，免得账号被锁。过几分钟回上一页重新登录。"
                }
            }
        }
    }

    private func clearMessage() {
        message = nil
        failure = nil
    }

    private func show(_ report: FetchReport) {
        failure = report
        message = report.cause.explanation
    }
}

#if DEBUG
extension CodeView {
    /// 截图用，不联网。
    static func demo(_ model: HomeModel) -> some View {
        NavigationStack {
            CodeView(model: model, credentials: Credentials(email: "", password: "", phone: ""),
                     challenge: CodeChallenge(token: "", scope: ""), onSuccess: {})
        }
    }
}
#endif
