// Run with swiftc Sources/ProjectSwitcher/WindowMatching.swift Tests/ProjectSwitcherTests/main.swift -o .build/window-tests && .build/window-tests
import Foundation


// Positive targets represent windows and negative targets represent menu items.
func renamedWindowKeepsItsIDBeforeTitleFallback() {
    let matches = matchWindows(previous: [(1, "A", UUID())],
                               current: [(-1, "A"), (1, "B")]) { $0 > 0 }
    precondition(matches == [nil, 0])
}

func menuReorderingAndSpaceChangesFollowTitles() {
    let matches = matchWindows(previous: [(-1, "A", UUID()), (-2, "B", UUID()), (1, "C", UUID())],
                               current: [(-1, "B"), (2, "A"), (-2, "C")]) { $0 > 0 }
    precondition(matches == [1, 0, 2])
}

func previouslyDuplicatedIDsAreConsumedOnce() {
    let id = UUID()
    let matches = matchWindows(previous: [(1, "A", id), (-1, "B", id)],
                               current: [(1, "A"), (-1, "B")]) { $0 > 0 }
    precondition(matches == [0, nil])
}

func identicalTitlesKeepSeparateWindows() {
    let matches = matchWindows(previous: [(1, "A", UUID()), (2, "A", UUID())],
                               current: [(2, "A"), (1, "A")]) { $0 > 0 }
    precondition(matches == [1, 0])
}

func sameTitleMenuItemsRemainStable() {
    let matches = matchWindows(previous: [(-1, "A", UUID()), (-2, "A", UUID())],
                               current: [(-2, "A"), (-1, "A")]) { $0 > 0 }
    precondition(matches == [1, 0])
}

renamedWindowKeepsItsIDBeforeTitleFallback()
menuReorderingAndSpaceChangesFollowTitles()
previouslyDuplicatedIDsAreConsumedOnce()
identicalTitlesKeepSeparateWindows()
sameTitleMenuItemsRemainStable()
let replacement = matchWindows(previous: [(1, "A", UUID())], current: [(2, "A")]) { $0 > 0 }
precondition(replacement == [nil])
func allowed(_ entries: [(Int, String?)], enabled: Bool = true) -> Bool {
    validatedMenuTarget(expected: 1, title: "A", entries: entries, enabled: enabled)
}
precondition(allowed([(3, ""), (1, "A"), (2, "B")]))
precondition(!allowed([(1, "B"), (2, "A")]))
precondition(!allowed([(1, "A"), (2, "A")]))
precondition(!allowed([(1, "A")], enabled: false))
precondition(!allowed([(1, "A"), (2, nil)]))
precondition(!allowed([]))
print("Window identity and pre-switch validation tests passed")
