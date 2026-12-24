// swiftc Sources/ProjectSwitcher/CodexTasks.swift Tests/CodexTasksTests/main.swift -o .build/task-tests && .build/task-tests
import Foundation

func event(_ kind: String) -> String {
    "{\"type\":\"event_msg\",\"payload\":{\"type\":\"\(kind)\"}}\n"
}
let started = event("task_started")
let done = event("task_complete")
precondition(CodexTasks.state(in: Data((started + done + event("token_count")).utf8)) == "Done")
precondition(CodexTasks.state(in: Data((done + started + done.dropLast()).utf8)) == "Running")
precondition(CodexTasks.state(in: Data((started + event("turn_aborted")).utf8)) == "Stopped")
precondition(CodexTasks.state(in: Data(event("error").utf8)) == "Error")
precondition(CodexTasks.state(in: Data(event("agent_message").utf8)) == nil)
let now = Date()
func activity(_ state: String, age: Double) -> CodexTasks.Activity {
    .init(state: state, date: now.addingTimeInterval(-age))
}
let running = activity("Running", age: 10)
let finished = activity("Done", age: 1)
precondition(CodexTasks.summary([running, finished], now: now) == "Running")
precondition(CodexTasks.summary([running, running], now: now) == "2 running")
precondition(CodexTasks.summary([activity("Running", age: 901)], now: now) == "Unknown")
precondition(CodexTasks.summary([activity("Done", age: 86401)], now: now) == nil)
precondition(CodexTasks.summary([finished, activity("Stopped", age: 60)], now: now) == "Done")

func item(_ payload: [String: String]) -> String {
    let data = try! JSONSerialization.data(withJSONObject: ["type": "response_item", "payload": payload])
    return String(decoding: data, as: UTF8.self) + "\n"
}
let question = item(["type":"function_call", "name":"request_user_input_async", "call_id":"q"])
let ack = item(["type":"function_call_output", "call_id":"q", "output":"{\"accepted\":true}"])
let request = started + question + ack
let paused = request + item(["type":"function_call", "name":"sleep", "call_id":"s"])
let reply = item(["type":"message", "role":"user"])
let waiting = "Waiting for input"
precondition(CodexTasks.state(in: Data(request.utf8)) == "Input requested")
precondition(CodexTasks.state(in: Data(paused.utf8)) == waiting)
precondition(CodexTasks.state(in: Data((paused + reply).utf8)) == "Running")
precondition(CodexTasks.state(in: Data((paused + done).utf8)) == "Done")
precondition(CodexTasks.state(in: Data((paused + event("turn_aborted")).utf8)) == "Stopped")
precondition(CodexTasks.state(in: Data((request + item(["type":"custom_tool_call", "name":"exec", "call_id":"x"])).utf8)) == "Running")
let sync = started + item(["type":"function_call", "name":"request_user_input", "call_id":"sync"])
precondition(CodexTasks.state(in: Data(sync.utf8)) == waiting)
precondition(CodexTasks.state(in: Data((sync + item(["type":"function_call_output", "call_id":"sync"])).utf8)) == "Running")
precondition(CodexTasks.summary([activity("Input requested", age: 14)], now: now) == "Running")
precondition(CodexTasks.summary([activity("Input requested", age: 15), running], now: now) == waiting)
precondition(CodexTasks.summary([activity(waiting, age: 901)], now: now) == "Unknown")

let roots: Set<String> = ["/projects/app", "/projects/app/packages/api"]
precondition(CodexTasks.matchingRoot("/projects/app/packages/api/src", in: roots) == "/projects/app/packages/api")
precondition(CodexTasks.matchingRoot("/projects/app/src", in: roots) == "/projects/app")
precondition(CodexTasks.matchingRoot("/projects/app-other", in: roots) == nil)
