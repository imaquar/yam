import Security
import SwiftUI

struct Account: Codable, Identifiable, Hashable {
  var id = UUID().uuidString
  var email = "", imap = "", smtp = "", ip = "993", sp = "587", login = "", outLogin = "",
    client = ""
  var copySent = false
  static let sample = Account(id: "demo", email: "demo@yam.local")
}
struct Folder: Codable, Identifiable, Hashable {
  var key: String, name: String, role: String
  var id: String { key }
  var title: String {
    [
      "inbox": "Входящие", "sent": "Отправленные", "drafts": "Черновики", "archive": "Архив",
      "junk": "Спам", "trash": "Корзина", "all": "Вся почта",
    ][role] ?? name
  }
  var icon: String {
    [
      "inbox": "tray", "sent": "paperplane", "drafts": "doc", "archive": "archivebox",
      "junk": "exclamationmark.triangle", "trash": "trash", "all": "tray.full",
    ][role] ?? "folder"
  }
  static let inbox = Folder(key: "INBOX", name: "Входящие", role: "inbox")
}
struct FilePart: Codable, Hashable { var name: String, data: Data }
struct Letter: Codable, Identifiable, Hashable {
  var id: Int, sender: String, address: String, reply = "", subject: String, date: Double
  var unread = false, starred = false, mid = "", to = "", files: [FilePart] = [], body: String?
  var when: Date { Date(timeIntervalSince1970: date) }
}
struct ResultData: Decodable {
  var error: String?, info: String?, folders: [Folder]?, rows: [Letter]?, row: Letter?,
    epoch: String?, total: Int?
  var user_code: String?, device_code: String?, verification_uri: String?, interval: Int?,
    expires_in: Int?, pending: Bool?, slow: Bool?, refresh_token: String?
}
struct Failure: LocalizedError {
  var errorDescription: String?
  init(_ text: String) { errorDescription = text }
}
enum Engine {
  static func vault(_ id: String, save: String? = nil, remove: Bool = false) throws -> String {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.yam.mail",
      kSecAttrAccount as String: id,
    ]
    let code: OSStatus
    if remove {
      code = SecItemDelete(query as CFDictionary)
      if code == errSecItemNotFound { return "" }
    } else if let save {
      query[kSecValueData as String] = Data(save.utf8)
      query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      code = SecItemAdd(query as CFDictionary, nil)
    } else {
      query[kSecReturnData as String] = true
      var item: CFTypeRef?
      code = SecItemCopyMatching(query as CFDictionary, &item)
      if let data = item as? Data, let value = String(data: data, encoding: .utf8) { return value }
    }
    guard code == errSecSuccess else { throw Failure("Связка ключей macOS · \(code)") }
    return ""
  }
  static func call(_ a: Account, _ op: String, _ args: [String: Any] = [:], secret: String? = nil)
    async throws -> ResultData
  {
    try await Task.detached {
      var q = args
      q["op"] = op
      q["secret"] = try secret ?? vault(a.id)
      q["account"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(a))
      let payload = try JSONSerialization.data(withJSONObject: q)
      let p = Process()
      let input = Pipe()
      let output = Pipe()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
      p.arguments = ["-I", "-B", Bundle.main.url(forResource: "mail", withExtension: "py")!.path]
      p.standardInput = input
      p.standardOutput = output
      try p.run()
      try input.fileHandleForWriting.write(contentsOf: payload)
      try input.fileHandleForWriting.close()
      let data = output.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      guard p.terminationStatus == 0 else {
        throw Failure("Не удалось запустить почтовый модуль. Проверьте /usr/bin/python3.")
      }
      let result = try JSONDecoder().decode(ResultData.self, from: data)
      if let error = result.error { throw Failure(error) }
      return result
    }.value
  }
}
struct Draft: Identifiable {
  var id = UUID(), to = "", cc = "", bcc = "", subject = "", body = "", mid = "",
    files: [FilePart] = []
}

@MainActor @Observable class Store {
  var accounts =
    (try? JSONDecoder().decode(
      [Account].self, from: UserDefaults.standard.data(forKey: "accounts") ?? Data())) ?? []
  var current = Account.sample
  var folders = [Folder.inbox]
  var box = Folder.inbox
  var rows = [Letter]()
  var selected: Int?
  var query = ""
  var unreadOnly = false
  var starredOnly = false
  var busy = false
  var reading = false
  var updating = false
  var notice = ""
  var add = false
  var draft: Draft?
  var epoch = ""
  var total = 0
  var limit = 60
  var revision = UUID()
  var readingID = UUID()
  var demoBoxes = [String: [Letter]]()
  var demo: Bool { current.id == "demo" }
  var visible: [Letter] {
    rows.filter { x in
      (!unreadOnly || x.unread) && (!starredOnly || x.starred)
        && (query.isEmpty
          || [x.sender, x.address, x.subject, x.to, x.body ?? ""].contains {
            $0.localizedCaseInsensitiveContains(query)
          })
    }
  }
  var letter: Letter? { rows.first { $0.id == selected } }
  var sent: String { current.copySent ? folders.first { $0.role == "sent" }?.key ?? "" : "" }
  func save() { UserDefaults.standard.set(try? JSONEncoder().encode(accounts), forKey: "accounts") }
  func remove() {
    do {
      _ = try Engine.vault(current.id, remove: true)
      accounts.removeAll { $0.id == current.id }
      save()
      switchTo(accounts.first ?? .sample)
    } catch { notice = error.localizedDescription }
  }
  func switchTo(_ a: Account, known: [Folder]? = nil) {
    current = a
    folders = known ?? [.inbox]
    if demo {
      folders += ["sent", "archive", "junk", "trash"].map { Folder(key: $0, name: $0, role: $0) }
      if demoBoxes.isEmpty { demoBoxes["INBOX"] = Self.samples }
    }
    open(.inbox, discover: known == nil)
  }
  func open(_ folder: Folder, discover: Bool = false) {
    box = folder
    rows = []
    total = 0
    selected = nil
    reading = false
    updating = false
    busy = false
    query = ""
    unreadOnly = false
    starredOnly = false
    limit = 60
    notice = ""
    revision = UUID()
    refresh(discover)
  }
  func refresh(_ discover: Bool = false) {
    guard !busy && !updating else { return }
    if demo {
      rows = demoBoxes[box.key] ?? []
      total = rows.count
      if box.role == "inbox" && selected == nil { selected = rows.first?.id }
      return
    }
    let rev = revision
    let a = current
    let key = box.key
    busy = true
    Task {
      defer { if revision == rev { busy = false } }
      do {
        if discover {
          let result = try await Engine.call(a, "folders")
          guard revision == rev else { return }
          folders = result.folders ?? [.inbox]
        }
        let result = try await Engine.call(a, "list", ["box": key, "limit": limit])
        guard revision == rev else { return }
        var fresh = result.rows ?? []
        if epoch == result.epoch {
          let cached = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
          for i in fresh.indices {
            if let old = cached[fresh[i].id], old.body != nil {
              fresh[i].body = old.body
              fresh[i].files = old.files
            }
          }
        }
        if epoch != result.epoch || !fresh.contains(where: { $0.id == selected }) {
          selected = nil
          readingID = UUID()
          reading = false
        }
        epoch = result.epoch ?? ""
        rows = fresh
        total = result.total ?? rows.count
      } catch { if revision == rev { notice = error.localizedDescription } }
    }
  }
  func read() {
    readingID = UUID()
    reading = false
    guard let x = letter else { return }
    if demo {
      if let i = rows.firstIndex(where: { $0.id == x.id }) { rows[i].unread = false }
      demoBoxes[box.key] = rows
      return
    }
    guard x.body == nil || x.unread else { return }
    let rev = revision
    let token = readingID
    let a = current
    let args: [String: Any] = ["uid": x.id, "epoch": epoch, "box": box.key]
    reading = true
    Task {
      defer { if token == readingID { reading = false } }
      do {
        try await Task.sleep(for: .milliseconds(160))
        guard token == readingID && rev == revision && selected == x.id else { return }
        let result = try await Engine.call(a, "read", args)
        guard token == readingID && rev == revision, let item = result.row,
          let i = rows.firstIndex(where: { $0.id == item.id })
        else { return }
        rows[i] = item
      } catch { if rev == revision && token == readingID { notice = error.localizedDescription } }
    }
  }
  func change(_ op: String, _ dest: String = "") {
    guard let x = letter, !updating, !busy, !reading else { return }
    let rev = revision
    let a = current
    let key = box.key
    let validity = epoch
    let on = op == "star" ? !x.starred : x.unread
    updating = true
    Task {
      defer { if rev == revision { updating = false } }
      do {
        if a.id != "demo" {
          _ = try await Engine.call(
            a, op, ["box": key, "uid": x.id, "epoch": validity, "dest": dest, "on": on])
        }
        guard rev == revision, let i = rows.firstIndex(where: { $0.id == x.id }) else { return }
        if op == "star" {
          rows[i].starred = on
        } else if op == "seen" {
          rows[i].unread = !on
        } else {
          if selected == x.id { selected = nil }
          rows.remove(at: i)
          total -= 1
          if demo { demoBoxes[dest, default: []].insert(x, at: 0) }
        }
        if demo { demoBoxes[key] = rows }
      } catch { if rev == revision { notice = error.localizedDescription } }
    }
  }
  func respond(_ forward: Bool) {
    guard let x = letter else { return }
    let prefix = forward ? "Fwd: " : "Re: "
    let quote = (x.body ?? "").replacingOccurrences(of: "\n", with: "\n> ")
    draft = Draft(
      to: forward ? "" : (x.reply.isEmpty ? x.address : x.reply),
      subject: x.subject.lowercased().hasPrefix(prefix.lowercased())
        ? x.subject : prefix + x.subject,
      body: "\n\n\(x.when.formatted()), \(x.sender) <\(x.address)>\n> " + quote,
      mid: forward ? "" : x.mid, files: forward ? x.files : [])
  }
  static let samples: [Letter] = [
    (
      "Анна Волкова", "Выходные в Петербурге",
      "Привет!\n\nЯ собрала небольшой маршрут на субботу. Предлагаю начать с завтрака на Петроградской, а потом пройтись по набережной до Летнего сада.\n\nВ 16:00 у нас выставка в Манеже. Билеты уже взяла на двоих. После можем заглянуть в ту кофейню на Исаакиевской, о которой ты рассказывал.\n\nКак тебе такой план?\n\nАня"
    ),
    (
      "North Studio", "Новый макет готов",
      "Обновили типографику и сетку. Посмотри, когда будет время."
    ),
    (
      "Илья Миронов", "Плёнка из поездки",
      "Привет! Забрал сканы из лаборатории. Вечером пришлю подборку."
    ),
    (
      "Книжный клуб", "Декабрьская встреча", "В этот раз обсудим «Невидимые города» Итало Кальвино."
    ),
    ("Мария Орлова", "Завтрак в пятницу", "Забронировала столик на 10 утра. До встречи!"),
    ("Frame", "Дайджест фотографии", "В этом выпуске — городские пейзажи и зимний свет."),
    ("Никита Левин", "Монтаж короткометражки", "Первую версию можно посмотреть уже сегодня."),
  ].enumerated().map { i, v in
    Letter(
      id: i + 1, sender: v.0,
      address: ["anna", "studio", "ilya", "books", "maria", "frame", "nikita"][i] + "@example.com",
      subject: v.1,
      date: Date.now.timeIntervalSince1970 - [300, 2400, 6000, 18000, 89000, 110000, 260000][i],
      unread: i == 1 || i == 3, starred: i == 0 || i == 4, to: "demo@yam.local", body: v.2)
  }
}
