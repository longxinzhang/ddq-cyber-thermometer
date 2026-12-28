import AppKit
import SwiftUI

/// Stable local identities let duplicate links move independently. The persisted
/// format stays compatible with the original three optional slots.
struct QuickLinkEditor: View {
    private struct Entry: Identifiable {
        let id = UUID()
        var link: QuickLink
    }
    let settings: QuickLinkSettings
    private let fit: (CGFloat) -> Void
    @State private var rows: [Entry]
    @State private var editing = false
    @State private var emptySlot: Int?
    @State private var index: Int?
    @State private var pendingDelete: Entry?
    @State private var title = ""
    @State private var address = ""
    @State private var focusRow: UUID?
    @FocusState private var nameFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce

    init(_ settings: QuickLinkSettings, addingAt slot: Int? = nil, fit: @escaping (CGFloat) -> Void = { _ in }) {
        self.settings = settings
        self.fit = fit
        _emptySlot = State(initialValue: slot)
        _editing = State(initialValue: slot != nil)
        _rows = State(initialValue: settings.entries.map { Entry(link: $0) })
    }

    nonisolated static func height(count: Int, editing: Bool) -> CGFloat {
        if editing { return 300 }
        if count == 0 { return 246 }
        return 126 + CGFloat(min(6, count)) * 70
    }
    private func begin(_ target: Int?) {
        emptySlot = nil
        index = target
        title = target.map { rows[$0].link.title } ?? ""
        address = target.map { rows[$0].link.urlString } ?? ""
        editing = true
    }
    private func move(_ id: UUID, by offset: Int) {
        guard let i = rows.firstIndex(where: { $0.id == id }), rows.indices.contains(i + offset) else {
            return
        }
        settings.move(i, by: offset)
        withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
            rows.swapAt(i, i + offset)
            focusRow = id
        }
    }
    private func save(_ valid: QuickLink) {
        if let emptySlot {
            settings.setLink(valid, at: emptySlot)
            rows = settings.entries.map { Entry(link: $0) }
            self.emptySlot = nil
            editing = false
            return
        }
        settings.save(valid, at: index)
        if let index {
            rows[index].link = valid
            focusRow = rows[index].id
        } else {
            let row = Entry(link: valid)
            rows.append(row)
            focusRow = row.id
        }
        editing = false
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if editing { form } else { manager }
        }
        .padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .onValueChange(of: Self.height(count: rows.count, editing: editing)) { fit($0) }
        .alert(
            "删除快捷入口？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { item in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                guard let i = rows.firstIndex(where: { $0.id == item.id }) else { return }
                settings.delete(at: i)
                rows.remove(at: i)
            }
        } message: { item in
            Text("将从菜单栏移除「" + item.link.title + "」。")
        }
    }

    @ViewBuilder private var manager: some View {
        HStack(spacing: 8) {
            Text("快捷入口").font(.system(size: 19, weight: .semibold))
            Text("\(rows.count)").font(.callout.weight(.medium)).monospacedDigit()
                .foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 2)
                .background(.primary.opacity(0.065), in: Capsule())
            Spacer()
            Button {
                begin(nil)
            } label: {
                Label("新增入口", systemImage: "plus").font(.callout.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }.touch(glass: true, radius: 15).keyboardShortcut("n")
        }.frame(height: 34)
        if rows.isEmpty {
            Button {
                begin(nil)
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "link.badge.plus").font(.system(size: 26))
                    Text("添加第一个入口").font(.headline)
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .surface(radius: 15)
            }.touch(radius: 15)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, item in
                            row(item, position: i)
                        }
                    }.padding(.vertical, 2).padding(.horizontal, 1)
                }
                .onAppear { reveal(proxy) }
                .onValueChange(of: focusRow) { _ in reveal(proxy) }
            }
        }
        Label("菜单栏会同步入口顺序，点击入口才会打开网页。", systemImage: "menubar.rectangle")
            .font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 2)
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        if let focusRow {
            proxy.scrollTo(focusRow)
            self.focusRow = nil
        }
    }
    private func row(_ item: Entry, position: Int) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "link").foregroundStyle(.secondary)
                .frame(width: 32, height: 32).background(
                    .primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.link.title).lineLimit(1).truncationMode(.middle).font(.headline)
                Text(item.link.url?.host ?? "").font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }.help(item.link.urlString)
            Spacer(minLength: 4)
            if rows.count > 1 {
                Button {
                    move(item.id, by: -1)
                } label: {
                    Image(systemName: "arrow.up").frame(width: 24, height: 28)
                }.disabled(position == 0).touch().help("上移").accessibilityLabel("上移")
                Button {
                    move(item.id, by: 1)
                } label: {
                    Image(systemName: "arrow.down").frame(width: 24, height: 28)
                }.disabled(position == rows.count - 1).touch().help("下移").accessibilityLabel("下移")
            }
            Button {
                if let pos = rows.firstIndex(where: { $0.id == item.id }) { begin(pos) }
            } label: {
                Label("编辑", systemImage: "pencil").font(.callout)
            }.touch(glass: true, radius: 15)
            Button(role: .destructive) {
                pendingDelete = item
            } label: {
                Image(systemName: "trash").foregroundStyle(.red).frame(width: 29, height: 30)
            }.touch().help("删除入口").accessibilityLabel("删除「" + item.link.title + "」")
        }.padding(.horizontal, 12).frame(height: 62).surface(radius: 15)
    }

    @ViewBuilder private var form: some View {
        Text(index == nil ? "新增入口" : "编辑入口").font(.system(size: 19, weight: .semibold))
        VStack(alignment: .leading, spacing: 7) {
            Text("名称").font(.headline)
            TextField("例如，项目文档", text: $title).focused($nameFocus).textFieldStyle(.roundedBorder)
                .accessibilityLabel("名称")
            Text("网页地址").font(.headline).padding(.top, 5)
            TextField("https://example.com", text: $address).textFieldStyle(.roundedBorder)
                .accessibilityLabel("网页地址")
        }.padding(13).surface(radius: 14)
        let valid = QuickLink(title: title, rawURLString: address)
        if !title.isEmpty && !address.isEmpty && valid == nil {
            Text("请填写名称和有效的 HTTP 或 HTTPS 地址。").font(.callout).foregroundStyle(.red)
        } else {
            Text("未填写协议时自动使用 HTTPS。").font(.callout).foregroundStyle(.secondary)
        }
        HStack {
            Spacer()
            Button("取消") { editing = false }.touch(glass: true, radius: 15).keyboardShortcut(.cancelAction)
            Button("保存") { if let valid { save(valid) } }
                .disabled(valid == nil).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }.onAppear { nameFocus = true }
    }
}
