import AppKit
import SwiftUI

struct OperationDetailsView: View {
    @ObservedObject var model: RepositoryModel
    @State private var selectedID: UUID?

    private var selected: GitOperation? {
        model.operations.first(where: { $0.id == selectedID }) ?? model.operations.last
    }

    var body: some View {
        HSplitView {
            List(selection: $selectedID) {
                ForEach(model.operations.reversed()) { operation in
                    HStack(alignment: .top, spacing: 8) {
                        if operation.isRunning {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: operation.exitCode == 0 ? "checkmark.circle" : "exclamationmark.circle")
                                .foregroundStyle(operation.exitCode == 0 ? .green : .red)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(operation.title).fontWeight(.semibold)
                            Text(operation.isRunning ? "Running" : operation.exitCode == 0 ? "Completed" : "Failed")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(operation.started, style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(operation.id)
                }
            }
            .frame(minWidth: 220, idealWidth: 240)

            VStack(alignment: .leading, spacing: 0) {
                if let operation = selected {
                    HStack {
                        Text(operation.title).font(.headline)
                        Spacer()
                        Text(operation.isRunning ? "Running" : operation.exitCode == 0 ? "Completed" : "Failed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("$ \(operation.command)").fontWeight(.semibold)
                            if !operation.output.isEmpty {
                                Text(operation.output).textSelection(.enabled)
                            } else if operation.isRunning {
                                Text("Waiting for command output…").foregroundStyle(.secondary)
                            }
                        }
                        .font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    }
                } else {
                    ContentUnavailableView("No operations yet", systemImage: "terminal")
                }
            }
            .frame(minWidth: 400)
        }
        .frame(width: 740, height: 420)
        .onAppear { selectedID = model.operations.last?.id }
    }
}
