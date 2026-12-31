import SwiftUI

struct LoginView: View {
    let model: HomeModel

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var phone = ""
    @State private var message: String?
    @State private var failure: FetchReport?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("邮箱", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码", text: $password)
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
                    Text("每点一次只登录一次。登录失败不会自动重试，免得账号被锁。")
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
        }
        .interactiveDismissDisabled(model.isBusy)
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
        switch Credentials.normalized(email: email, password: password, phone: phone) {
        case .failure(let error):
            message = error.problem.message
        case .success(let credentials):
            Task {
                if let report = await model.logIn(credentials) {
                    failure = report
                    message = Self.message(for: report)
                } else {
                    dismiss()
                }
            }
        }
    }

    private static func message(for report: FetchReport) -> String {
        switch (report.cause, report.statusCode) {
        case (.badStatus, 400?), (.badStatus, 401?), (.badStatus, 403?), (.badStatus, 422?), (.badStatus, 423?):
            return "没登录成功。先去 Pepephone 官网试试这个邮箱和密码，确认能登录再回来，连续输错可能会被锁。"
        default:
            return "没登录成功。" + report.cause.explanation
        }
    }
}
