// K2 (17-12): Inzo's home-screen and lock-screen widgets. The app writes one JSON ("inzo")
// into the shared app group; these read it. Copied into the Xcode project by CI
// (.github/workflows/build-ios.yml), as a widget extension of Runner.
import UIKit
import WidgetKit
import SwiftUI
import AppIntents

let inzoGroup = "group.com.peadey.inzo"
let purple = Color(red: 0.36, green: 0.27, blue: 0.84)

struct InzoPerson: Decodable, Hashable { let id: String; let name: String; let text: String; let ch: String; let min: Int }
struct InzoReceipt: Decodable, Hashable { let id: String; let name: String; let amount: Int }
struct InzoData: Decodable {
  var fa: Bool = true
  var k: String? = nil
  var waiting: Int = 0
  var oldestMin: Int = 0
  var people: [InzoPerson] = []
  var sales: Int = 0
  var orders: Int = 0
  var receipts: [InzoReceipt] = []
  var receiptsAll: Int = 0
  var toShip: Int = 0
  var low: [String] = []
  var personal: Bool? = nil
  // personal mode: nothing about sales, receipts or stock
  var biz: Bool { !(personal ?? false) }

  static func load() -> InzoData {
    let d = UserDefaults(suiteName: inzoGroup)
    guard let s = d?.string(forKey: "inzo"), let b = s.data(using: .utf8),
          var v = try? JSONDecoder().decode(InzoData.self, from: b) else { return InzoData() }
    // receipts confirmed on the widget: shown as done until the app has dealt with them
    let done = Set((d?.string(forKey: "pendingConfirms") ?? "").split(separator: ",").map(String.init))
    v.receipts = v.receipts.map { r in done.contains(r.id) ? InzoReceipt(id: r.id, name: r.name, amount: -1) : r }
    return v
  }
}

func faNum(_ n: Int, _ fa: Bool) -> String {
  let f = NumberFormatter()
  f.locale = Locale(identifier: fa ? "fa_IR" : "en_US")
  f.numberStyle = .decimal
  return f.string(from: NSNumber(value: n)) ?? "\(n)"
}

func ago(_ m: Int, _ fa: Bool) -> String {
  if m < 60 { return fa ? "\(faNum(max(m, 1), fa)) د" : "\(max(m, 1))m" }
  if m < 1440 { return fa ? "\(faNum(m / 60, fa)) س" : "\(m / 60)h" }
  return fa ? "\(faNum(m / 1440, fa)) روز" : "\(m / 1440)d"
}

struct InzoEntry: TimelineEntry { let date: Date; let data: InzoData }

struct InzoProvider: TimelineProvider {
  func placeholder(in context: Context) -> InzoEntry { InzoEntry(date: Date(), data: InzoData()) }
  func getSnapshot(in context: Context, completion: @escaping (InzoEntry) -> Void) { completion(InzoEntry(date: Date(), data: InzoData.load())) }
  func getTimeline(in context: Context, completion: @escaping (Timeline<InzoEntry>) -> Void) {
    // the app asks for a reload whenever something changes; otherwise a look every 15 minutes
    completion(Timeline(entries: [InzoEntry(date: Date(), data: InzoData.load())], policy: .after(Date().addingTimeInterval(15 * 60))))
  }
}

struct InzoLogo: View {
  var ring: Color = Color(red: 0.31, green: 0.23, blue: 0.85)
  var body: some View {
    GeometryReader { g in
      let s = min(g.size.width, g.size.height)
      ZStack {
        Circle().trim(from: 0, to: 0.75).stroke(ring, style: StrokeStyle(lineWidth: s * 0.13, lineCap: .round)).rotationEffect(.degrees(-90)).padding(s * 0.17)
        Circle().fill(Color(red: 0.70, green: 0.66, blue: 1)).frame(width: s * 0.075, height: s * 0.075).position(x: s * 0.192, y: s * 0.38)
        Circle().fill(Color(red: 0.49, green: 0.41, blue: 0.94)).frame(width: s * 0.105, height: s * 0.105).position(x: s * 0.246, y: s * 0.289)
        Circle().fill(Color(red: 1, green: 0.48, blue: 0.35)).frame(width: s * 0.135, height: s * 0.135).position(x: s * 0.354, y: s * 0.204)
      }
    }
  }
}

struct Avatar: View {
  let p: InzoPerson; var size: CGFloat = 28
  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      Circle().fill(Color(hue: Double(abs(p.name.hashValue % 360)) / 360, saturation: 0.45, brightness: 0.75)).frame(width: size, height: size)
        .overlay(Text(String(p.name.prefix(1))).font(.system(size: size * 0.42, weight: .bold)).foregroundColor(.white))
      Circle().fill(p.ch == "tg" ? Color(red: 0.16, green: 0.67, blue: 0.93) : Color(red: 0.87, green: 0.16, blue: 0.48)).frame(width: size * 0.36, height: size * 0.36)
        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
    }
  }
}

// ── منتظر جواب: small (count), medium (three people), lock screen ──
struct WaitingView: View {
  @Environment(\.widgetFamily) var family
  let e: InzoEntry
  var body: some View {
    let d = e.data, fa = d.fa
    switch family {
    case .accessoryCircular:
      ZStack { AccessoryWidgetBackground(); VStack(spacing: 0) { Text(faNum(d.waiting, fa)).font(.system(size: 22, weight: .heavy)); Text(fa ? "منتظر" : "waiting").font(.system(size: 9)) } }
        .widgetURL(URL(string: "inzo://waiting"))
    case .accessoryRectangular:
      VStack(alignment: .leading, spacing: 2) {
        Text(fa ? "اینزو · امروز" : "Inzo · today").font(.system(size: 11)).opacity(0.8)
        Text(!d.biz ? (fa ? "\(faNum(d.waiting, fa)) نفر منتظر جواب" : "\(d.waiting) waiting for you") : fa ? "\(faNum(d.waiting, fa)) منتظر · \(faNum(d.orders, fa)) سفارش · \(faNum(d.receiptsAll, fa)) رسید" : "\(d.waiting) waiting · \(d.orders) orders · \(d.receiptsAll) receipts").font(.system(size: 14, weight: .bold)).lineLimit(2)
      }.widgetURL(URL(string: "inzo://waiting"))
    case .accessoryInline:
      Text(fa ? "اینزو: \(faNum(d.waiting, fa)) منتظر جواب" : "Inzo: \(d.waiting) waiting")
    case .systemMedium:
      VStack(alignment: .leading, spacing: 6) {
        HStack { Text(fa ? "منتظر جواب · \(faNum(d.waiting, fa))" : "Waiting · \(d.waiting)").font(.system(size: 13, weight: .bold)).foregroundColor(purple); Spacer(); InzoLogo().frame(width: 18, height: 18) }
        if d.people.isEmpty { Spacer(); Text(fa ? "کسی منتظر نیست 👌" : "Nobody's waiting 👌").font(.system(size: 14)).foregroundColor(.secondary); Spacer() }
        ForEach(d.people.prefix(3), id: \.self) { p in
          Link(destination: URL(string: "inzo://chat/\(p.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? p.id)")!) {
            HStack(spacing: 8) {
              Avatar(p: p, size: 28)
              VStack(alignment: .leading, spacing: 0) { Text(p.name).font(.system(size: 13, weight: .bold)).lineLimit(1); Text(p.text).font(.system(size: 11.5)).foregroundColor(.secondary).lineLimit(1) }
              Spacer()
              Text(ago(p.min, fa)).font(.system(size: 11, weight: p.min >= 60 ? .bold : .regular)).foregroundColor(p.min >= 60 ? .red : .secondary)
            }
          }
        }
        Spacer(minLength: 0)
      }.widgetURL(URL(string: "inzo://waiting"))
    default:
      VStack(alignment: .leading) {
        HStack { Text(fa ? "منتظر جواب" : "Waiting").font(.system(size: 12.5, weight: .bold)).foregroundColor(purple); Spacer(); InzoLogo().frame(width: 18, height: 18) }
        Spacer()
        Text(faNum(d.waiting, fa)).font(.system(size: 46, weight: .heavy))
        if d.waiting > 0 {
          (Text(fa ? "قدیمی‌ترین " : "oldest ") + Text(ago(d.oldestMin, fa)).bold().foregroundColor(d.oldestMin >= 60 ? .red : .primary)).font(.system(size: 11.5)).foregroundColor(.secondary)
        }
        Spacer()
        HStack(spacing: 4) { ForEach(d.people.prefix(3), id: \.self) { Avatar(p: $0, size: 22) } }
      }.widgetURL(URL(string: "inzo://waiting"))
    }
  }
}

// ── دستیار: one tap opens Inzo with the assistant listening ──
struct AssistantView: View {
  @Environment(\.widgetFamily) var family
  let e: InzoEntry
  var body: some View {
    let fa = e.data.fa
    Group {
      if family == .accessoryCircular {
        ZStack { AccessoryWidgetBackground(); InzoLogo(ring: .white).padding(4) }
      } else {
        VStack {
          HStack { Text(fa ? "دستیار" : "Assistant").font(.system(size: 12.5, weight: .bold)).foregroundColor(Color(red: 0.81, green: 0.78, blue: 1)); Spacer() }
          Spacer()
          ZStack { Circle().fill(purple.opacity(0.3)).frame(width: 74, height: 74); InzoLogo(ring: .white).frame(width: 50, height: 50) }
          Spacer()
          Text(fa ? "بزن و بگو" : "Tap and talk").font(.system(size: 11.5)).foregroundColor(Color(white: 0.7))
        }
      }
    }.widgetURL(URL(string: "inzo://assistant?k=\(e.data.k ?? "")"))
  }
}

// ── امروز: the big one — sales, waiting, receipts (confirm right here), to ship, low stock ──
struct TodayView: View {
  let e: InzoEntry
  var body: some View {
    let d = e.data, fa = d.fa
    VStack(alignment: .leading, spacing: 8) {
      HStack { Text(fa ? "امروز" : "Today").font(.system(size: 13, weight: .heavy)); Spacer(); InzoLogo().frame(width: 18, height: 18) }
      HStack(spacing: 8) {
        if d.biz { box(fa ? "فروش" : "Sales", faNum(d.sales, fa), fa ? "تومان · \(faNum(d.orders, fa)) سفارش" : "IRT · \(d.orders) orders", Color(red: 0.95, green: 0.93, blue: 1)) }
        Link(destination: URL(string: "inzo://waiting")!) {
          box(fa ? "منتظر جواب" : "Waiting", fa ? "\(faNum(d.waiting, fa)) نفر" : "\(d.waiting)", d.waiting > 0 ? (fa ? "قدیمی‌ترین \(ago(d.oldestMin, fa))" : "oldest \(ago(d.oldestMin, fa))") : " ", Color(red: 1, green: 0.95, blue: 0.93))
        }
      }
      if !d.biz {
        ForEach(d.people.prefix(3), id: \.self) { p in
          Link(destination: URL(string: "inzo://chat/\(p.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? p.id)")!) {
            HStack(spacing: 8) {
              Avatar(p: p, size: 28)
              VStack(alignment: .leading, spacing: 0) { Text(p.name).font(.system(size: 13, weight: .bold)).lineLimit(1); Text(p.text).font(.system(size: 11.5)).foregroundColor(.secondary).lineLimit(1) }
              Spacer()
            }
          }
        }
      }
      if d.biz && !d.receipts.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          Text(fa ? "\(faNum(d.receiptsAll, fa)) رسید کارت‌به‌کارت منتظر تأیید" : "\(d.receiptsAll) card receipts to confirm").font(.system(size: 11.5, weight: .bold)).foregroundColor(Color(red: 0.54, green: 0.35, blue: 0))
          ForEach(d.receipts, id: \.self) { r in
            HStack {
              Link(destination: URL(string: "inzo://receipts")!) {
                Text(r.amount >= 0 ? "\(r.name) · \(faNum(r.amount, fa))" : r.name).font(.system(size: 12.5)).lineLimit(1)
              }
              Spacer()
              if r.amount < 0 {
                Text(fa ? "ثبت شد ✓" : "Done ✓").font(.system(size: 12, weight: .bold)).foregroundColor(Color(red: 0.13, green: 0.63, blue: 0.42))
              } else if #available(iOS 17.0, *) {
                Button(intent: ConfirmReceipt(id: r.id)) { Text(fa ? "تأیید" : "Confirm").font(.system(size: 12, weight: .bold)) }
                  .tint(Color(red: 0.13, green: 0.63, blue: 0.42))
              } else {
                Link(destination: URL(string: "inzo://receipts")!) { Text(fa ? "تأیید" : "Confirm").font(.system(size: 12, weight: .bold)) }
              }
            }
          }
        }.padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 1, green: 0.97, blue: 0.9)))
      }
      if d.biz { HStack(spacing: 8) {
        box(fa ? "آماده‌ی ارسال" : "To ship", fa ? "\(faNum(d.toShip, fa)) سفارش" : "\(d.toShip)", " ", Color(red: 0.92, green: 0.97, blue: 0.94))
        box(fa ? "موجودی کم" : "Low stock", d.low.isEmpty ? "—" : d.low.joined(separator: " · "), " ", Color(red: 0.99, green: 0.92, blue: 0.92), small: true)
      } }
      Spacer(minLength: 0)
    }
  }
  func box(_ t: String, _ v: String, _ s: String, _ bg: Color, small: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(t).font(.system(size: 11)).foregroundColor(.secondary)
      Text(v).font(.system(size: small ? 12.5 : 18, weight: .heavy)).lineLimit(small ? 2 : 1).minimumScaleFactor(0.6)
      if s != " " { Text(s).font(.system(size: 10.5)).foregroundColor(.secondary) }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(9).background(RoundedRectangle(cornerRadius: 14).fill(bg))
  }
}

// «تأیید» on the widget (iOS 17+): kept as done; the app confirms the order and tells the customer
@available(iOS 17.0, *)
struct ConfirmReceipt: AppIntent {
  static var title: LocalizedStringResource = "Confirm receipt"
  @Parameter(title: "Order") var id: String
  init() {}
  init(id: String) { self.id = id }
  func perform() async throws -> some IntentResult {
    let d = UserDefaults(suiteName: inzoGroup)
    var list = (d?.string(forKey: "pendingConfirms") ?? "").split(separator: ",").map(String.init)
    if !list.contains(id) { list.append(id) }
    d?.set(list.joined(separator: ","), forKey: "pendingConfirms")
    WidgetCenter.shared.reloadAllTimelines()
    return .result()
  }
}

extension View {
  @ViewBuilder func inzoBackground(_ c: Color) -> some View {
    if #available(iOS 17.0, *) { self.containerBackground(c, for: .widget) } else { self.padding().background(c) }
  }
}

struct InzoWaiting: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "InzoWaiting", provider: InzoProvider()) { e in
      WaitingView(e: e).environment(\.layoutDirection, e.data.fa ? .rightToLeft : .leftToRight).inzoBackground(Color(.systemBackground))
    }
    .configurationDisplayName("منتظر جواب")
    .description("کیا منتظر جواب تو هستن")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct InzoAssistant: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "InzoAssistant", provider: InzoProvider()) { e in
      AssistantView(e: e).environment(\.layoutDirection, e.data.fa ? .rightToLeft : .leftToRight).inzoBackground(Color(red: 0.09, green: 0.08, blue: 0.11))
    }
    .configurationDisplayName("دستیار اینزو")
    .description("بزن و بگو")
    .supportedFamilies([.systemSmall, .accessoryCircular])
  }
}

struct InzoToday: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "InzoToday", provider: InzoProvider()) { e in
      TodayView(e: e).environment(\.layoutDirection, e.data.fa ? .rightToLeft : .leftToRight).inzoBackground(Color(.systemBackground))
    }
    .configurationDisplayName("امروز")
    .description("کارهای امروزت در یک نگاه")
    .supportedFamilies([.systemLarge])
  }
}

// Control Center / Action button (iOS 18): opens Inzo with the assistant listening
@available(iOS 18.0, *)
struct OpenInzoAssistant: AppIntent {
  static var title: LocalizedStringResource = "Inzo assistant"
  static var openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult & OpensIntent {
    .result(opensIntent: OpenURLIntent(URL(string: "inzo://assistant")!))
  }
}

@available(iOS 18.0, *)
struct InzoControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "InzoControl") {
      ControlWidgetButton(action: OpenInzoAssistant()) { Label("دستیار اینزو", systemImage: "waveform.circle.fill") }
    }.displayName("دستیار اینزو")
  }
}

@main
struct InzoWidgetBundle: WidgetBundle {
  var body: some Widget {
    InzoWaiting()
    InzoAssistant()
    InzoToday()
    if #available(iOS 18.0, *) { InzoControl() }
  }
}
