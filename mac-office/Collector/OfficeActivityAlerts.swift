import Foundation

struct OfficeCompletedChat: Equatable, Sendable {
    let id: String
    let title: String
    let turn: String
    let completedAt: Date
}

struct OfficeWaitingChat: Equatable, Sendable {
    let id: String
    let rootID: String
    let title: String
    let isQuestion: Bool
    let questions: [OfficeInputQuestion]
}

struct OfficeInputQuestion: Equatable, Sendable {
    let id: String
    let title: String
    let options: [String]
}

struct OfficeActivityAlerts: Sendable {
    var completions: [OfficeCompletedChat] = []
    var waiting: [OfficeWaitingChat] = []
    /// A missing source represents an unavailable observation, not an empty unread list.
    var unread: Set<String>?
    var hasActivitySource = false
}

struct OfficeAlertInbox {
    private let startedAt: Date
    private var announcedTurns: [String: String] = [:]
    private var waiting: [OfficeWaitingChat] = []
    private var hasWaitingSample = false
    private var completions: [OfficeCompletedChat] = []
    private var unread: Set<String>?

    init(startedAt: Date = Date()) {
        self.startedAt = startedAt
    }

    struct Display: Equatable {
        let waiting: [OfficeWaitingChat]
        let completions: [OfficeCompletedChat]
        var isEmpty: Bool { waiting.isEmpty && completions.isEmpty }
    }

    var display = Display(waiting: [], completions: [])

    /// Returns whether new work appeared that warrants opening the panel.
    mutating func update(_ sample: OfficeActivityAlerts, now: Date = Date()) -> Bool {
        if let observed = sample.unread { unread = observed }
        if sample.hasActivitySource { completions = sample.completions }
        let visibleCompletions = completions.filter {
            unread?.contains($0.id) ?? ($0.completedAt >= startedAt)
        }
        let previouslyWaiting = Dictionary(uniqueKeysWithValues: waiting.map { item in
            (item.id, Set(item.questions.map(\.id)))
        })
        if sample.hasActivitySource { waiting = sample.waiting }
        var shouldOpen = hasWaitingSample && waiting.contains { item in
            guard let previous = previouslyWaiting[item.id] else { return true }
            return item.questions.contains { !previous.contains($0.id) }
        }
        hasWaitingSample = hasWaitingSample || sample.hasActivitySource
        for completion in visibleCompletions {
            guard announcedTurns[completion.id] != completion.turn,
                  completion.completedAt >= startedAt, now.timeIntervalSince(completion.completedAt) < 120
            else { continue }
            announcedTurns[completion.id] = completion.turn
            shouldOpen = true
        }
        let completionIDs = Set(completions.map(\.id))
        announcedTurns = announcedTurns.filter { completionIDs.contains($0.key) }
        display = Display(waiting: waiting, completions: visibleCompletions)
        return shouldOpen
    }
}
