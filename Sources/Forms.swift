import SwiftUI

struct Setup: View {
  let store: Store
  @Environment(\.dismiss) var dismiss
  @State var a = Account(imap: "imap.mail.me.com", smtp: "smtp.mail.me.com", copySent: true)
  @State var provider = "iCloud"
  @State var password = ""
  @State var error = ""
  @State var code = ""
  @State var working = false
  @State var job: Task<Void, Never>?
  var outlook: Bool { provider == "Outlook" }
  var custom: Bool { provider == "Другой" }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Добавить почту").font(.title2.bold())
      Picker("", selection: $provider) {
        ForEach(["iCloud", "Google", "Outlook", "Другой"], id: \.self) { Text($0) }
      }.labelsHidden().pickerStyle(.segmented).disabled(working)
        .onChange(of: provider) {
          let email = a.email
          password = ""
          error = ""
          switch provider {
          case "Google":
            a = Account(email: email, imap: "imap.gmail.com", smtp: "smtp.gmail.com", sp: "465")
          case "iCloud":
            a = Account(
              email: email, imap: "imap.mail.me.com", smtp: "smtp.mail.me.com", copySent: true)
          case "Outlook":
            a = Account(email: email, imap: "outlook.office365.com", smtp: "smtp-mail.outlook.com")
          default: a = Account(email: email, copySent: true)
          }
        }
      Group {
        TextField("Адрес почты", text: $a.email)
        if outlook {
          TextField("Application (client) ID", text: $a.client)
          Text(
            "Для входа нужен Client ID общедоступного приложения Microsoft Entra. Включите IMAP в настройках Outlook."
          ).foregroundStyle(.secondary)
        } else {
          SecureField(custom ? "Пароль" : "Пароль приложения", text: $password)
          if !custom {
            Link(
              "Создать пароль приложения ↗",
              destination: URL(
                string: provider == "Google"
                  ? "https://myaccount.google.com/apppasswords" : "https://account.apple.com/")!)
          }
        }
        if custom {
          HStack {
            TextField("IMAP · TLS", text: $a.imap)
            TextField("Порт", text: $a.ip).frame(width: 64)
          }
          TextField("Логин IMAP, если отличается от адреса", text: $a.login)
          HStack {
            TextField("SMTP", text: $a.smtp)
            TextField("Порт", text: $a.sp).frame(width: 64)
          }
          TextField("Логин SMTP, если отличается от адреса", text: $a.outLogin)
          Text("SMTP · TLS на 465, STARTTLS на остальных портах").foregroundStyle(.secondary)
          Toggle("Сохранять копию в «Отправленных»", isOn: $a.copySent)
        }
      }.disabled(working).textFieldStyle(.roundedBorder)
      if !code.isEmpty {
        Text("Введите этот код в окне Microsoft")
        Text(code).font(.title.monospaced()).textSelection(.enabled)
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
      HStack {
        if working { ProgressView().controlSize(.small) }
        Spacer()
        Button("Отмена") {
          job?.cancel()
          dismiss()
        }.keyboardShortcut(.cancelAction)
        Button(outlook ? "Войти через Microsoft" : "Подключить") { connect() }.keyboardShortcut(
          .defaultAction
        )
        .disabled(
          working || !a.email.contains("@") || a.imap.isEmpty || a.smtp.isEmpty
            || UInt16(a.ip) == nil || UInt16(a.sp) == nil
            || (outlook ? UUID(uuidString: a.client) == nil : password.isEmpty))
      }
    }.padding(24).frame(width: 440).interactiveDismissDisabled(working)
  }
  func connect() {
    working = true
    error = ""
    a.email = a.email.trimmingCharacters(in: .whitespacesAndNewlines)
    if provider == "iCloud" { a.login = String(a.email.prefix { $0 != "@" }) }
    job = Task {
      defer {
        working = false
        code = ""
      }
      do {
        var secret =
          provider == "Google" ? password.replacingOccurrences(of: " ", with: "") : password
        if outlook {
          let d = try await Engine.call(a, "device", secret: "")
          try Task.checkCancellation()
          guard let user = d.user_code, let device = d.device_code, let uri = d.verification_uri,
            let url = URL(string: uri), url.scheme == "https"
          else { throw Failure("Ошибка авторизации Microsoft") }
          code = user
          NSWorkspace.shared.open(url)
          var delay = d.interval ?? 5
          let end = Date.now.addingTimeInterval(Double(d.expires_in ?? 900))
          while Date.now < end {
            try await Task.sleep(for: .seconds(delay))
            let r = try await Engine.call(a, "poll", secret: device)
            if let token = r.refresh_token {
              secret = token
              break
            }
            if r.slow == true { delay += 5 }
          }
          guard !secret.isEmpty else { throw Failure("Время входа истекло") }
        }
        try Task.checkCancellation()
        let result = try await Engine.call(a, "folders", secret: secret)
        try Task.checkCancellation()
        _ = try Engine.vault(a.id, save: secret)
        store.accounts.append(a)
        store.save()
        store.switchTo(a, known: result.folders)
        dismiss()
      } catch { self.error = error.localizedDescription }
    }
  }
}

struct Composer: View {
  let store: Store
  @State var d: Draft
  @State var sending = false
  @State var extra = false
  @State var confirm = false
  @State var problem = ""
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Новое письмо").font(.title3.bold())
        Spacer()
        Button("Прикрепить", systemImage: "paperclip") { attach() }.labelStyle(.iconOnly)
          .buttonStyle(.glass)
        Button("Отправить", systemImage: "paperplane.fill") { send() }.buttonStyle(.glassProminent)
          .keyboardShortcut(.return, modifiers: .command).disabled(store.demo || d.to.isEmpty)
      }
      Text("От кого   " + store.current.email).foregroundStyle(.secondary)
      Divider()
      HStack {
        TextField("Кому", text: $d.to)
        Button("Копия") { extra.toggle() }.buttonStyle(.link)
      }
      if extra {
        Divider()
        TextField("Копия", text: $d.cc)
        TextField("Скрытая копия", text: $d.bcc)
      }
      Divider()
      TextField("Тема", text: $d.subject)
      Divider()
      TextEditor(text: $d.body).font(.body).scrollContentBackground(.hidden).frame(minHeight: 220)
      if !d.files.isEmpty {
        ScrollView(.horizontal) {
          HStack {
            ForEach(d.files.indices, id: \.self) { i in
              Button(d.files[i].name, systemImage: "xmark.circle") { d.files.remove(at: i) }
            }
          }
        }.frame(height: 30)
      }
      if store.demo { Text("В деморежиме отправка отключена").foregroundStyle(.secondary) }
      if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled) }
      HStack {
        Button("Закрыть") { confirm = true }.keyboardShortcut(.cancelAction)
        Spacer()
        if sending { ProgressView().controlSize(.small) }
      }
    }.textFieldStyle(.plain).padding(22).frame(width: 620, height: 520).disabled(sending)
      .interactiveDismissDisabled()
      .confirmationDialog(
        "Закрыть письмо без сохранения?", isPresented: $confirm, titleVisibility: .visible
      ) {
        Button("Закрыть без сохранения", role: .destructive) { dismiss() }
      }
  }
  func attach() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK {
      do {
        for url in panel.urls {
          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          guard size + d.files.reduce(0, { $0 + $1.data.count }) <= 20_000_000 else {
            throw Failure("Лимит вложений — 20 МБ")
          }
          d.files.append(FilePart(name: url.lastPathComponent, data: try Data(contentsOf: url)))
        }
        problem = ""
      } catch { problem = error.localizedDescription }
    }
  }
  func send() {
    sending = true
    problem = ""
    Task {
      defer { sending = false }
      do {
        let files = try JSONSerialization.jsonObject(with: JSONEncoder().encode(d.files))
        let r = try await Engine.call(
          store.current, "send",
          [
            "to": d.to, "cc": d.cc, "bcc": d.bcc, "subject": d.subject, "body": d.body,
            "mid": d.mid, "files": files, "dest": store.sent,
          ])
        store.notice = r.info ?? "Отправлено"
        dismiss()
        if store.box.role == "sent" { store.refresh() }
      } catch { problem = error.localizedDescription }
    }
  }
}
