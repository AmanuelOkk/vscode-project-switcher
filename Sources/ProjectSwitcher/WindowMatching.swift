import Foundation

// Return previous row indices. Reserve real windows before matching by title,
// since a window can change title while another takes its old title.
func matchWindows<T: Equatable>(
    previous: [(target: T, title: String, id: UUID)],
    current: [(target: T, title: String)],
    isWindow: (T) -> Bool
) -> [Int?] {
    var matches = [Int?](repeating: nil, count: current.count)
    var used = Set<UUID>()
    for i in current.indices {
        if let j = previous.firstIndex(where: {
            $0.target == current[i].target && !used.contains($0.id)
                && (isWindow(current[i].target) || $0.title == current[i].title)
        }) {
            matches[i] = j
            used.insert(previous[j].id)
        }
    }

    // Menu items can be reassigned when the Window menu is reordered.
    // Only carry an ID across Spaces for an unambiguous remaining title.
    let available = previous.indices.filter { !used.contains(previous[$0].id) }
    let byTitle = Dictionary(grouping: available) { previous[$0].title }
    let unmatched = current.indices.filter { matches[$0] == nil }
    let pending = Dictionary(grouping: unmatched) { current[$0].title }
    for (title, indices) in pending {
        guard indices.count == 1, let candidates = byTitle[title], candidates.count == 1,
              // Never transfer a stale ID to a replacement real window.
              !(isWindow(previous[candidates[0]].target) && isWindow(current[indices[0]].target)),
              used.insert(previous[candidates[0]].id).inserted else { continue }
        matches[indices[0]] = candidates[0]
    }
    return matches
}

// A title alone cannot distinguish two menu entries. Reject partial menu reads
// because an unreadable item could be a second match.
func validatedMenuTarget<T: Equatable>(
    expected: T, title: String, entries: [(T, String?)], enabled: Bool
) -> Bool {
    guard enabled, !title.isEmpty, entries.allSatisfy({ $0.1 != nil }) else { return false }
    let matching = entries.filter { $0.1 == title }
    return matching.count == 1 && matching.first?.0 == expected
}
