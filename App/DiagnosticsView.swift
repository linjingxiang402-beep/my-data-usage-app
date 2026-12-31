import SwiftUI

/// 「查看出错原因」。只有步骤、状态码和字段名，可以放心截图。
struct DiagnosticsView: View {
    let report: FetchReport?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DiagnosticsContent(report: report)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                    }
                }
        }
    }
}

struct DiagnosticsContent: View {
    let report: FetchReport?

    var body: some View {
        List {
            if let report {
                Section {
                    Text(report.cause.explanation)
                }
                Section {
                    row(report.isSuccess ? "最后完成的步骤" : "失败的步骤", report.step.title)
                    row("状态码", report.statusText)
                    if let code = report.serverCode {
                        row("Pepephone 的错误编号", String(code))
                    }
                }
                if !report.missingFields.isEmpty {
                    fields("找不到的字段", report.missingFields)
                }
                if !report.malformedFields.isEmpty {
                    fields("内容不对的字段", report.malformedFields)
                }
                fields("服务器返回的字段名", report.receivedFields)
            } else {
                Text("还没有读取过，没有出错记录。")
            }
            Section {
            } footer: {
                Text("这一页没有邮箱、手机号、密码和登录凭证，可以放心截图发出去。")
            }
        }
        .navigationTitle("出错原因")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(value)
        }
    }

    private func fields(_ title: String, _ names: [String]) -> some View {
        Section(title) {
            Text(names.isEmpty ? "没有" : names.joined(separator: "\n"))
                .font(.system(.footnote, design: .monospaced))
        }
    }
}
