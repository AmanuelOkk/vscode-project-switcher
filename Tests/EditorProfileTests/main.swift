import Foundation

let regular = URL(fileURLWithPath: "/Users/test/Library/Application Support/Code")
func custom(_ args: String...) -> Bool {
    EditorProfile.isCustom(args, defaultDirectory: regular)
}
precondition(!custom("Code", "--new-window"))
precondition(!custom("Code", "--user-data-dir", regular.path))
precondition(custom("Code", "--user-data-dir", "/tmp/test profile"))
precondition(custom("Code", "--extensions-dir=/tmp/test/extensions"))
precondition(!custom("Code", "--", "--extensions-dir=/tmp/test"))
precondition(EditorProfile.isCustom(pid: getpid(), insiders: false) == CommandLine.arguments.contains("--user-data-dir=/tmp/test"))
