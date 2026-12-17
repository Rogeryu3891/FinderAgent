import Combine
import Foundation
import SharedCore

final class AgentDraft: ObservableObject, Identifiable {
    let id = UUID()
    let isNew: Bool
    @Published var agent: AgentProfile

    init(agent: AgentProfile, isNew: Bool) {
        self.agent = agent
        self.isNew = isNew
    }
}
