import Foundation

/// Backup automático: de quanto em quanto tempo grava no arquivo escolhido (ex.: pasta do Google Drive).
public enum AutoBackupInterval: String, Sendable, CaseIterable {
    case always, daily, weekly

    public var seconds: Int64 {
        switch self {
        case .always: 0
        case .daily: 24 * 3600
        case .weekly: 7 * 24 * 3600
        }
    }
}

public enum AutoBackup {
    /// Cópia local diária: a cada 20 horas, mantendo as 5 últimas.
    public static let localIntervalSeconds: Int64 = 20 * 3600

    /// Já passou o intervalo desde o último backup (em ms)? Sem backup anterior, sempre vale.
    public static func due(last: Int64?, now: Int64, interval: AutoBackupInterval) -> Bool {
        guard let last else { return true }
        return now - last >= interval.seconds * 1000
    }

    public static func localDue(last: Int64?, now: Int64) -> Bool {
        guard let last else { return true }
        return now - last >= localIntervalSeconds * 1000
    }
}
