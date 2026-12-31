import SwiftUI

struct LoginView: View {
    let model: HomeModel

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var phone = ""
    @State private var message: String?
    @State private var failure: FetchReport?
    /// 账号密码通过了，等着填验证码。
    @State private var waiting: (credentials: Credentials, challenge: CodeChallenge)?
    @State private var asksForCode = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("邮箱", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(model.savedPassword(for: email) == nil ? "密码" : "密码（不填就用上次的）", text: $password)
                        .textContentType(.password)
                    TextField("手机号（9 位数字）", text: $phone)
                        .textContentType(.telephoneNumber)
                        .keyboardType(.phonePad)
                } header: {
                    Text("Pepephone 账号")
                } footer: {
                    Text("邮箱和密码跟 Pepephone 官网的一样。它们只存在这台手机的钥匙串里，只会发给 services.pepephone.com。")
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

                Section {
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
                } footer: {
                    Text("每点一次只登录一次。登录失败不会自动重试，免得账号被锁。Pepephone 要验证码时，下一页可以填。")
                }
            }
            .disabled(model.isBusy)
            .navigationTitle("登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(model.isBusy)
                }
            }
            .navigationDestination(isPresented: $asksForCode) {
                if let waiting {
                    CodeView(model: model, credentials: waiting.credentials, challenge: waiting.challenge) { dismiss() }
                }
            }
        }
        // 正在等验证码时，不小心往下划不能把这一页关掉。
        .interactiveDismissDisabled(model.isBusy || asksForCode)
        .onAppear {
            guard email.isEmpty, phone.isEmpty else { return }
            let saved = model.savedLogin()
            email = saved.email
            phone = saved.phone
        }
    }

    private func submit() {
        message = nil
        failure = nil
        let password = password.isEmpty ? model.savedPassword(for: email) ?? "" : password
        switch Credentials.normalized(email: email, password: password, phone: phone) {
        case .failure(let error):
            message = error.problem.message
        case .success(let credentials):
            Task {
                switch await model.logIn(credentials) {
                case .done:
                    dismiss()
                case .codeNeeded(let challenge):
                    waiting = (credentials, challenge)
                    asksForCode = true
                case .failed(let report):
                    failure = report
                    message = Self.message(for: report)
                }
            }
        }
    }

    private static func message(for report: FetchReport) -> String {
        if report.isWrongPassword {
            return "Pepephone 说邮箱或密码不对。先去官网试试能不能登录，再回来，连续输错可能会被锁。"
        }
        switch (report.cause, report.statusCode) {
        case (.badStatus, 400?), (.badStatus, 401?), (.badStatus, 403?), (.badStatus, 422?), (.badStatus, 423?):
            return "没登录成功。先去 Pepephone 官网试试这个邮箱和密码，确认能登录再回来，连续输错可能会被锁。"
        default:
            return "没登录成功。" + report.cause.explanation
        }
    }
}
