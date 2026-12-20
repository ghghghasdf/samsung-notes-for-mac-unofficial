import Foundation

/// Render a hierarchy using cloud IDs. Names are labels and can repeat under different parents.
struct FolderTree {
    struct Branch {
        let id: String
        let name: String
        let trail: [String]
        let label: String
    }
    enum Item: Identifiable {
        case folder(Branch, count: Int, open: Bool, expandable: Bool)
        case note(Note, depth: Int, path: String)
        var id: String {
            switch self {
            case .folder(let f,_,_,_): return "folder." + f.id
            case .note(let n,_,_): return "note." + n.id
            }
        }
    }
    struct Listing {
        var items = [Item]()
        var matches = 0
        var expandable = Set<String>()
        var anyOpen = false
    }

    private(set) var branches = [String:Branch]()
    private(set) var roots = [String]()
    private var children = [String:[String]]()
    private var fallback = "\u{0}unsorted"

    init(topics: [Topic] = [], notes: [Note] = []) {
        var names = [String:String](), parents = [String:String]()
        for f in topics where !f.id.isEmpty {
            names[f.id] = f.name.isEmpty ? "이름 없는 폴더" : f.name.precomposedStringWithCanonicalMapping
            parents[f.id] = f.parent
        }
        while names[fallback] != nil {fallback += "_"}
        if notes.contains(where: {names[$0.folder] == nil}) { names[fallback] = "미분류" }

        // Incomplete syncs may leave missing parents or cycles. Promote a single
        // member of each cycle to a root so every folder remains reachable.
        var checked = Set<String>()
        for id in names.keys.sorted() where !checked.contains(id) {
            var seen = Set<String>(), current = id
            while !checked.contains(current), let next = parents[current], names[next] != nil {
                seen.insert(current)
                if seen.contains(next) { parents[current] = nil; break }
                current = next
            }
            checked.formUnion(seen)
        }
        for (id,name) in names {
            var path = [id], current = id
            while let parent = parents[current], names[parent] != nil {
                path.append(parent); current = parent
            }
            path.reverse()
            branches[id] = Branch(id:id,name:name,trail:path,label:path.compactMap{names[$0]}.joined(separator:" › "))
            if let parent = parents[id], names[parent] != nil { children[parent,default:[]].append(id) }
            else { roots.append(id) }
        }
        func named(_ a:String,_ b:String) -> Bool {
            let order = names[a]!.localizedStandardCompare(names[b]!)
            return order == .orderedSame ? a < b : order == .orderedAscending
        }
        for k in Array(children.keys) { children[k]?.sort(by:named) }
        // Active semesters first, numbered courses in natural order within each.
        var latest = [String:Double]()
        for n in notes {
            if let root = branch(for:n)?.trail.first {
                latest[root] = max(latest[root] ?? -.infinity, n.modified)
            }
        }
        roots.sort { a,b in
            if latest[a] != latest[b] {return (latest[a] ?? -.infinity) > (latest[b] ?? -.infinity)}
            return named(a,b)
        }
    }

    func branch(for note:Note) -> Branch? { branches[note.folder] ?? branches[fallback] }

    func listing(notes:[Note], bodies:[String:String], query:String, recent:Bool,
                 expanded:Set<String>, searchClosed:Set<String>) -> Listing {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        let searching = !term.isEmpty
        let folderMatches = Set(branches.values.compactMap { f in
            searching && f.label.localizedCaseInsensitiveContains(term) ? f.id : nil
        })
        var result = Listing(), direct = [String:[Note]](), totals = [String:Int]()
        var included = Set<String>()
        if searching {
            for id in folderMatches { included.formUnion(branches[id]?.trail ?? []) }
        } else { included = Set(branches.keys) }
        for n in notes {
            guard let f = branch(for:n) else {continue}
            if searching && !folderMatches.contains(f.id) &&
                !n.label.localizedCaseInsensitiveContains(term) &&
                !(bodies[n.id] ?? n.snippet).localizedCaseInsensitiveContains(term) {continue}
            result.matches += 1
            if recent { result.items.append(.note(n,depth:0,path:f.label)); continue }
            direct[f.id,default:[]].append(n)
            for ancestor in f.trail {
                included.insert(ancestor)
                totals[ancestor,default:0] += 1
            }
        }
        if recent {return result}
        for id in included where direct[id] != nil || (children[id] ?? []).contains(where:included.contains) {
            result.expandable.insert(id)
        }
        // Append each folder's own notes after its child folders. Only materialize
        // visible rows, and never change the saved disclosure state while searching.
        var stack = roots.reversed().map { ($0, false) }
        while let (id,emitNotes) = stack.popLast() {
            guard included.contains(id), let f = branches[id] else {continue}
            if emitNotes {
                for n in direct[id] ?? [] { result.items.append(.note(n,depth:f.trail.count,path:f.label)) }
                continue
            }
            let active = result.expandable.contains(id)
            let open = active && (searching ? !searchClosed.contains(id) : expanded.contains(id))
            result.items.append(.folder(f,count:totals[id] ?? 0,open:open,expandable:active))
            if open {
                result.anyOpen = true
                stack.append((id,true))
                for child in (children[id] ?? []).reversed() { stack.append((child,false)) }
            }
        }
        return result
    }
}
