/// The parts of the menu bar panel. Each can be left out.
public enum PanelPart: String, CaseIterable, Identifiable, Sendable {
    case spend, buttons, month, limits, alerts, background, menuBar, appearance, sessions, updates
    public static let key = "panelHidden"
    public static let switches: [PanelPart] = [.alerts, .background, .menuBar, .appearance]
    public var id: Self { self }

    public var title: String {
        switch self {
        case .spend: "Today’s Spend"
        case .buttons: "Open and Refresh"
        case .month: "This Month"
        case .limits: "Limits"
        case .alerts: "Reset Alerts"
        case .background: "Background"
        case .menuBar: "Menu Bar"
        case .appearance: "Appearance"
        case .sessions: "Recent Sessions"
        case .updates: "Updates"
        }
    }

    /// What was left out is saved, not what stayed, so a part that comes with a later version shows up.
    public static func hidden(_ saved: String) -> Set<PanelPart> { Set(saved.split(separator: ",").compactMap { PanelPart(rawValue: String($0)) }) }
    public static func saved(_ hidden: Set<PanelPart>) -> String { allCases.filter(hidden.contains).map(\.rawValue).joined(separator: ",") }
}
