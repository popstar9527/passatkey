import SwiftUI

/// 执行记录与采样字节，从原来的第三页搬到设置里的高级设置。
struct LogView: View {
    let items: [ApiResult]
    let samples: [String]
    var onClear: () -> Void

    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("采样记录（\(samples.count)）")) {
                    if samples.isEmpty {
                        Text("点一次「刷新车况」，这里就出现一行当前车身字节。\n车况查失败也会记一行，带错误码。")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    ForEach(samples, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("执行记录（\(items.count)）")) {
                    if items.isEmpty {
                        Text("按下按钮，这里会记录服务器返回的结果。")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.summary)
                                .font(.caption).bold()
                                .foregroundColor(item.ok ? .green : .red)
                            Text(item.body)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("执行记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { onClear() }
                        .foregroundColor(.red)
                        .disabled(items.isEmpty && samples.isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
