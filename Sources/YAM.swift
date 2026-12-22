import SwiftUI

@main struct YAM: App {
  @State private var store = Store()
  var body: some Scene {
    Window("YAM", id: "main") {
      MainView(s: store).environment(\.locale, Locale(identifier: "ru_RU"))
    }.defaultSize(width: 1170, height: 750)
      .commands {
        CommandGroup(replacing: .newItem) {
          Button("Новое письмо") { store.draft = Draft() }.keyboardShortcut("n")
            .disabled(store.add || store.draft != nil)
          Button("Добавить почту") { store.add = true }.keyboardShortcut(
            "n", modifiers: [.command, .shift]
          )
          .disabled(store.add || store.draft != nil)
        }
      }
  }
}

struct MainView: View {
  @Bindable var s: Store
  @State var remove = false
  var sidebar: some View {
    VStack(spacing: 4) {
      Menu {
        ForEach(s.accounts) { a in Button(a.email) { s.switchTo(a) } }
        Button("Деморежим") { s.switchTo(.sample) }
        Divider()
        Button("Добавить почту…") { s.add = true }
        if !s.demo { Button("Отключить аккаунт…", role: .destructive) { remove = true } }
      } label: {
        HStack {
          Image(systemName: s.demo ? "person.crop.circle" : "at.circle.fill").font(.title2)
            .foregroundStyle(Color.accentColor)
          Text(s.demo ? "Деморежим" : s.current.email).lineLimit(1).truncationMode(.middle)
          Spacer()
        }.padding(9)
      }.menuStyle(.borderlessButton).padding(.horizontal, 14).padding(.top, 10)
      List(
        selection: Binding<String?>(
          get: { s.box.key },
          set: { key in
            if let f = s.folders.first(where: { $0.key == key }), f != s.box { s.open(f) }
          })
      ) {
        Section("Почта") {
          ForEach(s.folders) { f in
            Label(f.title, systemImage: f.icon).tag(f.key)
          }
        }
      }.listStyle(.sidebar)
      Button {
        s.add = true
      } label: {
        Label("Добавить почту", systemImage: "plus").frame(maxWidth: .infinity).padding(
          .vertical, 4)
      }.buttonStyle(.glass).padding(14)
    }.navigationSplitViewColumnWidth(min: 185, ideal: 212, max: 300)
  }
  var messages: some View {
    VStack(spacing: 0) {
      HStack {
        Text(s.box.title).font(.title2.bold()).lineLimit(1)
        if s.busy || s.updating { ProgressView().controlSize(.small) }
        Spacer()
        Button {
          s.unreadOnly.toggle()
        } label: {
          Image(
            systemName: s.unreadOnly
              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }.help("Только непрочитанные")
        Button {
          s.starredOnly.toggle()
        } label: {
          Image(systemName: s.starredOnly ? "star.fill" : "star")
        }.help("Только избранные")
      }.font(.title3).buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 10)
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Поиск по загруженным", text: $s.query).textFieldStyle(.plain)
        if !s.query.isEmpty {
          Button {
            s.query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain)
        }
      }.padding(.horizontal, 12).padding(.vertical, 8).glassEffect().padding(.horizontal, 14)
        .padding(.bottom, 8)
      List(selection: $s.selected) {
        ForEach(s.visible) { x in
          Row(x: x, sent: s.box.role == "sent").tag(x.id)
        }
        if s.total > s.rows.count {
          Button("Загрузить ещё") {
            s.limit += 60
            s.refresh()
          }.disabled(s.busy || s.updating)
        }
      }.listStyle(.inset)
        .overlay {
          if s.visible.isEmpty && !s.busy && s.total <= s.rows.count {
            ContentUnavailableView(
              s.rows.isEmpty ? "Папка пуста" : "Ничего не найдено", systemImage: "tray")
          }
        }
      Text("Писем: \(s.visible.count) из \(s.total)").font(.caption).foregroundStyle(.secondary)
        .padding(9)
    }.navigationSplitViewColumnWidth(min: 280, ideal: 334, max: 480)
  }
  @ToolbarContentBuilder var controls: some ToolbarContent {
    ToolbarItemGroup {
      Button("Обновить", systemImage: "arrow.clockwise") { s.refresh(true) }.keyboardShortcut(
        "r", modifiers: [.command, .shift]
      ).disabled(s.busy || s.updating)
      Button("Написать", systemImage: "square.and.pencil") { s.draft = Draft() }
    }
    ToolbarSpacer(.flexible)
    ToolbarItemGroup {
      if let x = s.letter {
        Group {
          Button("Ответить", systemImage: "arrowshape.turn.up.left") { s.respond(false) }
            .keyboardShortcut("r")
          Button("Переслать", systemImage: "arrowshape.turn.up.right") { s.respond(true) }
        }.disabled(x.body == nil)
        Group {
          Button(
            x.starred ? "Убрать из избранного" : "В избранное",
            systemImage: x.starred ? "star.fill" : "star"
          ) { s.change("star") }
          Button(
            x.unread ? "Прочитано" : "Не прочитано",
            systemImage: x.unread ? "envelope.open" : "envelope"
          ) { s.change("seen") }
          if let archive = s.folders.first(where: { $0.role == "archive" })
            ?? s.folders.first(where: { $0.role == "all" }), archive != s.box
          {
            Button("В архив", systemImage: "archivebox") { s.change("move", archive.key) }
          }
          Menu("Переместить", systemImage: "folder") {
            ForEach(s.folders.filter { $0 != s.box }) { f in
              Button(f.title, systemImage: f.icon) { s.change("move", f.key) }
            }
          }
          if let trash = s.folders.first(where: { $0.role == "trash" }), trash != s.box {
            Button("В корзину", systemImage: "trash") { s.change("move", trash.key) }
          }
        }.disabled(s.busy || s.updating || s.reading)
      }
    }
  }
  var body: some View {
    NavigationSplitView {
      sidebar
    } content: {
      messages
    } detail: {
      Group {
        if let x = s.letter {
          Reader(s: s, x: x).id(x.id)
        } else {
          ContentUnavailableView("Выберите письмо", systemImage: "envelope.open")
        }
      }.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .toolbar { controls }
    }.frame(minWidth: 920, minHeight: 540)
      .navigationTitle("YAM")
      .safeAreaInset(edge: .bottom) {
        if !s.notice.isEmpty {
          HStack {
            Text(s.notice).textSelection(.enabled)
            Button("Закрыть", systemImage: "xmark") { s.notice = "" }.labelStyle(.iconOnly)
              .buttonStyle(.plain)
          }.padding(14).glassEffect(in: .rect(cornerRadius: 16)).padding()
        }
      }
      .onChange(of: s.selected) { s.read() }
      .sheet(isPresented: $s.add) { Setup(store: s) }
      .sheet(item: $s.draft) { d in Composer(store: s, d: d) }
      .confirmationDialog(
        "Отключить \(s.current.email) на этом Mac?", isPresented: $remove, titleVisibility: .visible
      ) {
        Button("Отключить", role: .destructive) { s.remove() }
      } message: {
        Text("Письма останутся на сервере. Данные входа будут удалены из Связки ключей.")
      }
      .task {
        s.switchTo(s.accounts.first ?? .sample)
        while !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(120)) } catch { break }
          if !s.demo && !s.reading && s.draft == nil && !s.add { s.refresh() }
        }
      }
  }
}

struct Row: View {
  let x: Letter, sent: Bool
  var body: some View {
    HStack(alignment: .top, spacing: 6) {
      Circle().fill(Color.accentColor).frame(width: 8, height: 8).opacity(x.unread ? 1 : 0).padding(
        .top, 5)
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(sent ? x.to : x.sender).font(.system(size: 14, weight: .semibold)).lineLimit(1)
          Spacer(minLength: 4)
          if x.starred { Image(systemName: "star.fill").foregroundStyle(.orange).font(.caption) }
          Text(
            x.when,
            format: Calendar.current.isDateInToday(x.when)
              ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated)
          ).font(.caption).foregroundStyle(.secondary)
        }
        Text(x.subject).fontWeight(x.unread ? .semibold : .regular).lineLimit(1)
        Text(x.body?.replacingOccurrences(of: "\n", with: " ") ?? x.address).font(.callout)
          .foregroundStyle(.secondary).lineLimit(1)
      }
    }.padding(.vertical, 8)
  }
}

struct Reader: View {
  var s: Store
  let x: Letter
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text(x.subject).font(.system(size: 24, weight: .bold)).textSelection(.enabled)
        HStack(spacing: 12) {
          Text(
            x.sender.split(separator: " ").prefix(2).map { String($0.prefix(1)) }.joined()
              .uppercased()
          )
          .font(.headline).foregroundStyle(.white).frame(width: 42, height: 42).background(
            Color.indigo.gradient, in: Circle())
          VStack(alignment: .leading, spacing: 3) {
            Text(x.sender).font(.headline)
            Text(x.address).foregroundStyle(.secondary)
            Text("Кому: " + x.to).font(.caption).foregroundStyle(.secondary).lineLimit(2)
          }.textSelection(.enabled)
          Spacer()
          Text(x.when, format: .dateTime.day().month().hour().minute()).font(.caption)
            .foregroundStyle(.secondary)
        }
        Divider()
        if let body = x.body {
          Text(body.isEmpty ? "Без текста" : body).font(.system(size: 15)).lineSpacing(6)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
          ForEach(x.files.indices, id: \.self) { i in
            Button(x.files[i].name, systemImage: "arrow.down.circle") { save(x.files[i]) }
              .buttonStyle(.glass)
          }
        } else if s.reading {
          ProgressView().controlSize(.small)
        } else {
          Button("Загрузить письмо") { s.read() }
        }
      }.frame(maxWidth: 740, alignment: .leading).padding(30).frame(maxWidth: .infinity)
    }
  }
  func save(_ file: FilePart) {
    let p = NSSavePanel()
    p.nameFieldStringValue = file.name
    if p.runModal() == .OK, let url = p.url {
      do { try file.data.write(to: url, options: .atomic) } catch {
        s.notice = error.localizedDescription
      }
    }
  }
}
