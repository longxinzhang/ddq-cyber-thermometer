import Foundation

final class QuickLinkSettings {
    // Keep compatibility with the old three optional slots, including empty slots.
    static let slotCount = 3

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

    // The editor lists only occupied slots. Keep the native menu's empty positions on edits.
    func save(_ link: QuickLink, at index: Int? = nil) {
        guard let safe = normalizedLink(link) else { return }
        var slots = links
        if let index {
            let occupied = slots.indices.filter { slots[$0] != nil }
            guard occupied.indices.contains(index) else { return }
            slots[occupied[index]] = safe
        } else if let last = slots.lastIndex(where: { $0 != nil }) {
            if last + 1 < slots.count { slots[last + 1] = safe } else { slots.append(safe) }
        } else {
            slots[0] = safe
        }
        links = slots
    }
    func delete(at index: Int) {
        var slots = links
        let occupied = slots.indices.filter { slots[$0] != nil }
        guard occupied.indices.contains(index) else { return }
        if slots.count > Self.slotCount {
            slots.remove(at: occupied[index])
        } else {
            slots[occupied[index]] = nil
        }
        links = slots
    }
    func move(_ index: Int, by distance: Int) {
        var slots = links
        let occupied = slots.indices.filter { slots[$0] != nil }
        var list = slots.compactMap { $0 }
        guard list.indices.contains(index), list.indices.contains(index + distance) else { return }
        list.insert(list.remove(at: index), at: index + distance)
        for (position, link) in zip(occupied, list) { slots[position] = link }
        links = slots
    }
}
