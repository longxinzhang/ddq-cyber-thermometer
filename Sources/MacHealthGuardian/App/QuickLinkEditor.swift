import AppKit
import SwiftUI

/// A draft is isolated from the saved list until Save. Older nil slots are compacted on the first edit.
struct QuickLinkEditor: View {
    let settings: QuickLinkSettings
    @State private var list: [QuickLink]
    @State private var editing = false
    @State private var index: Int?
    @State private var pendingDelete: Int?
    @State private var title = ""
    @State private var address = ""
    @FocusState private var nameFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    init(_ settings: QuickLinkSettings) {
        self.settings = settings
        _list = State(initialValue: settings.entries)
    }
    private func begin(_ target: Int?) {
        index = target
        title = target.map { list[$0].title } ?? ""
        address = target.map { list[$0].urlString } ?? ""
        editing = true
    }
    private func move(_ id: Int, by offset: Int) {
        settings.move(id, by: offset)
        list = settings.entries
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if editing { form.transition(.opacity) } else { manager.transition(.opacity) }
        }
        .padding(20)
        .frame(minWidth: 480, minHeight: 375, alignment: .topLeading)
        .animation(reduce ? nil : .easeInOut(duration: 0.16), value: editing)
        .alert(
            "删除快捷入口？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { i in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                settings.delete(at: i)
                list = settings.entries
            }
        } message: { i in
            if list.indices.contains(i) { Text("将移除「" + list[i].title + "」，不会删除网页上的内容。") }
        }
    }
    @ViewBuilder private var manager: some View {
        HStack {
            Text("快捷入口").font(.title2.bold())
            Text("\(list.count)").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button {
                begin(nil)
            } label: {
                Label("新增入口", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent).keyboardShortcut("n")
        }
        Divider()
        if list.isEmpty {
            VStack(spacing: 13) {
                Image(systemName: "link.badge.plus").font(.system(size: 35)).foregroundStyle(.secondary)
                Text("还没有快捷入口").font(.headline)
                Button("添加第一个入口") { begin(nil) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(list.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            Image(systemName: "link").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(list[i].title).lineLimit(1).truncationMode(.middle).font(.headline)
                                Text(list[i].url?.host ?? "").font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Button {
                                move(i, by: -1)
                            } label: {
                                Image(systemName: "arrow.up").frame(width: 22, height: 26)
                            }
                            .disabled(i == 0).touch().help("上移").accessibilityLabel("上移")
                            Button {
                                move(i, by: 1)
                            } label: {
                                Image(systemName: "arrow.down").frame(width: 22, height: 26)
                            }
                            .disabled(i == list.count - 1).touch().help("下移").accessibilityLabel("下移")
                            Button("编辑") { begin(i) }.touch(glass: true, radius: 13)
                            Button("删除", role: .destructive) { pendingDelete = i }.foregroundStyle(.red)
                                .touch(glass: true, radius: 13)
                        }.padding(11).surface(radius: 12)
                    }
                }.padding(2)
            }
        }
        Text("排序会同步到菜单栏。网页只在点击入口后打开。").font(.caption).foregroundStyle(.secondary)
    }
    @ViewBuilder private var form: some View {
        Text(index == nil ? "新增入口" : "编辑入口").font(.title2.bold())
        Text("名称").font(.headline)
        TextField("例如：项目文档", text: $title).focused($nameFocus).textFieldStyle(.roundedBorder)
        Text("网页地址").font(.headline)
        TextField("https://example.com", text: $address).textFieldStyle(.roundedBorder)
        let valid = QuickLink(title: title, rawURLString: address)
        if !title.isEmpty && !address.isEmpty && valid == nil {
            Text("请填写有效的网页名称和 HTTP 或 HTTPS 地址。").foregroundStyle(.red)
        } else {
            Text("未填写协议时自动使用 HTTPS。").foregroundStyle(.secondary)
        }
        Spacer(minLength: 8)
        HStack {
            Spacer()
            Button("取消") { editing = false }.keyboardShortcut(.cancelAction)
            Button("保存") {
                guard let valid else { return }
                settings.save(valid, at: index)
                list = settings.entries
                editing = false
            }.disabled(valid == nil).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }.onAppear { nameFocus = true }
    }
}
