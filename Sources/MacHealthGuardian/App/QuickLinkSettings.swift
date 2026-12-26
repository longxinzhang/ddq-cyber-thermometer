import Foundation

final class QuickLinkSettings {
    // Keep compatibility with the old three optional slots, including empty slots.
    private static let slotCount = 3

    private let defaults: UserDefaults
    private let key = "quickLinks"
    private let defaultLinks: [QuickLink?] = [
        QuickLink(title: "雪鸡号池用量", urlString: "https://ddq.stats.trytrythisai.com/"),
        nil,
        nil,
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var links: [QuickLink?] {
        get {
            guard let data = defaults.data(forKey: key),
                let stored = try? JSONDecoder().decode([QuickLink?].self, from: data)
            else {
                return defaultLinks
            }

            return normalizedSlots(stored)
        }
        set {
            let normalized = normalizedSlots(newValue)
            guard let data = try? JSONEncoder().encode(normalized) else { return }
            defaults.set(data, forKey: key)
        }
    }

    func link(at index: Int) -> QuickLink? {
        let slots = links
        guard slots.indices.contains(index) else { return nil }
        return slots[index]
    }

    func setLink(_ link: QuickLink?, at index: Int) {
        var current = links
        guard current.indices.contains(index) else { return }
        current[index] = normalizedLink(link)
        links = current
    }

    private func normalizedSlots(_ slots: [QuickLink?]) -> [QuickLink?] {
        var result = slots.map(normalizedLink)

        while result.count < Self.slotCount {
            result.append(nil)
        }

        return result
    }

    private func normalizedLink(_ link: QuickLink?) -> QuickLink? {
        guard let link else { return nil }
        return QuickLink(title: link.title, rawURLString: link.urlString)
    }

    var entries: [QuickLink] { links.compactMap { $0 } }
    func save(_ link: QuickLink, at index: Int? = nil) {
        guard let safe = normalizedLink(link) else { return }
        var list = entries
        if let index {
            guard list.indices.contains(index) else { return }
            list[index] = safe
        } else {
            list.append(safe)
        }
        links = list.map { Optional($0) }
    }
    func delete(at index: Int) {
        var list = entries
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        links = list.map { Optional($0) }
    }
    func move(_ index: Int, by distance: Int) {
        var list = entries
        guard list.indices.contains(index), list.indices.contains(index + distance) else { return }
        list.insert(list.remove(at: index), at: index + distance)
        links = list.map { Optional($0) }
    }
}
