import SpinnetCore

struct ListRowEdit: Identifiable {
    let field: CommandConfigurationField
    let key: String
    let index: Int
    let cells: [String: String]
    let isNew: Bool
    var id: String { "\(key) \(index)" }
}

func rowName(_ row: [String: String], field: CommandConfigurationField, index: Int) -> String {
    field.columns.lazy.filter { $0.kind == .text }.compactMap { row[$0.key] }
        .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? localized("Row \(index + 1)")
}

func rowSummary(_ row: [String: String], field: CommandConfigurationField, name: String) -> String? {
    let cells = field.columns.compactMap { row[$0.key]?.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    let others = cells.first == name ? Array(cells.dropFirst()) : cells.filter { $0 != name }
    return others.isEmpty ? nil : others.joined(separator: localized(", "))
}
