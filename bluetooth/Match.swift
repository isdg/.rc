// The devices a query names, by index: an address (either separator),
// else names equal to it, else names containing it, all ignoring case.
func resolve(_ query: String, names: [String], addresses: [String])
    -> [Int]
{
    let q = query.lowercased()
    if q.isEmpty { return [] }
    let address = String(q.map { $0 == ":" ? "-" : $0 })
    let byAddress = addresses.indices.filter {
        addresses[$0].lowercased() == address
    }
    if !byAddress.isEmpty { return byAddress }
    let exact = names.indices.filter { names[$0].lowercased() == q }
    if !exact.isEmpty { return exact }
    return names.indices.filter { names[$0].lowercased().contains(q) }
}
