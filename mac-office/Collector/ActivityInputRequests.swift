import Foundation

/// Only the asynchronous question tool records prompts and acknowledged replies in the local rollout.
struct ActivityInputRequests {
    private static let tool = "request_user_input_async"
    private static let replyStart = "<send_user_message_question_reply>"
    private static let replyEnd = "</send_user_message_question_reply>"
    private static let toolMarker = Data("\"request_user_input_async\"".utf8)
    private static let outputMarker = Data("\"function_call_output\"".utf8)
    private static let replyMarker = Data(replyStart.utf8)

    private var awaitingOutput: [String: [OfficeInputQuestion]] = [:]
    private(set) var questions: [OfficeInputQuestion] = []

    func mayContainRequest(_ line: Data) -> Bool {
        line.range(of: Self.toolMarker) != nil ||
            (!awaitingOutput.isEmpty && line.range(of: Self.outputMarker) != nil) ||
            (!questions.isEmpty && line.range(of: Self.replyMarker) != nil)
    }

    mutating func accept(_ item: OfficeJSON, turn: String) {
        let metadata = item["internal_chat_message_metadata_passthrough"] as? OfficeJSON
        guard metadata?["turn_id"] as? String == turn else { return }
        switch item["type"] as? String {
        case "function_call":
            guard item["name"] as? String == Self.tool,
                  let call = item["call_id"] as? String, officeValidText(call, limit: 256),
                  let arguments = Self.object(item["arguments"]),
                  let prompts = arguments["questions"] as? [OfficeJSON] else { return }
            awaitingOutput[call] = prompts.enumerated().compactMap { index, prompt in
                guard let title = prompt["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return nil }
                let options = prompt["options"] as? [String] ?? []
                return OfficeInputQuestion(id: Self.questionID(call: call, index: index), title: title, options: options)
            }
        case "function_call_output":
            guard let call = item["call_id"] as? String, let prompts = awaitingOutput.removeValue(forKey: call),
                  Self.object(item["output"])?["accepted"] as? Bool == true else { return }
            let existing = Set(questions.map(\.id))
            questions.append(contentsOf: prompts.filter { !existing.contains($0.id) })
        case "message":
            guard item["role"] as? String == "user", let content = item["content"] as? [OfficeJSON] else { return }
            for part in content where part["type"] as? String == "input_text" {
                guard let text = part["text"] as? String, let replies = Self.replyIDs(text) else { continue }
                questions.removeAll { replies.contains($0.id) }
            }
        default:
            break
        }
    }

    private static func questionID(call: String, index: Int) -> String { "\(call):\(index)" }

    private static func object(_ raw: Any?) -> OfficeJSON? {
        guard let text = raw as? String, text.utf8.count <= 128 * 1024 else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? OfficeJSON
    }

    private static func replyIDs(_ raw: String) -> Set<String>? {
        guard raw.utf8.count <= 128 * 1024 else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix(replyStart), text.hasSuffix(replyEnd) else { return nil }
        let content = text.dropFirst(replyStart.count).dropLast(replyEnd.count)
        guard let replies = (try? JSONSerialization.jsonObject(with: Data(content.utf8))) as? [OfficeJSON] else { return nil }
        return Set(replies.compactMap { reply in
            guard let key = reply["questionItemId"] as? String, reply["answer"] is String,
                  let parts = (try? JSONSerialization.jsonObject(with: Data(key.utf8))) as? [Any], parts.count == 3,
                  parts[0] as? String == tool, let call = parts[1] as? String, let index = parts[2] as? Int, index >= 0
            else { return nil }
            return questionID(call: call, index: index)
        })
    }
}
