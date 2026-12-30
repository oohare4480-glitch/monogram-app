import UIKit
import WebKit

/// SNSごとの、ログインしているアカウントの一覧(side は yt・ig・x)。
/// アカウントごとに、Web画面の保存場所(ログインの情報が入る所)を分ける。だから、切り替えてもログインし直さなくてよい。
/// パスワードもログインの情報も、このアプリは読まない。一覧のために残すのは、名前と小さな絵だけで、このiPhoneの外へは出さない
enum Accounts {
    /// id が空のものは、最初からある保存場所。signed は、ログインできたのを一度でも見たか
    struct One: Codable, Equatable { var id = "", name = "", signed = false }
    enum Pick { case to(String), add, back, drop(String), secret, words }
    static let sides = ["yt", "ig", "x"], titles = ["yt": "YouTube", "ig": "インスタ", "x": "X"]
    private static let hosts = ["yt": ["youtube.com", "google.com", "google.co.jp", "googlevideo.com", "ytimg.com"], "ig": ["instagram.com", "facebook.com", "cdninstagram.com", "fbcdn.net"], "x": ["x.com", "twitter.com", "twimg.com"]]
    private static var box: UserDefaults { .standard }

    static func list(_ s: String) -> [One] { box.data(forKey: "accounts-" + s).flatMap { try? JSONDecoder().decode([One].self, from: $0) } ?? [One()] }
    private static func keep(_ l: [One], _ s: String) { if l != list(s) { box.set(try? JSONEncoder().encode(l), forKey: "accounts-" + s) } }
    static func now(_ s: String) -> String { if s == "yt", let n = secret { return n }; return box.string(forKey: "account-" + s) ?? "" }
    static func one(_ s: String) -> One { let n = now(s); return list(s).first { $0.id == n } ?? One(id: n) }
    static func title(_ a: One, _ s: String) -> String { a.name.isEmpty ? (a.signed || a.id.isEmpty ? "アカウント\((list(s).firstIndex(of: a) ?? 0) + 1)" : "ログインの途中") : a.name }
    @MainActor static func pick(_ s: String, _ id: String) { if s == "yt" { hide(false) }; box.set(now(s), forKey: "accountWas-" + s); box.set(id, forKey: "account-" + s) }
    /// 新しいアカウントの場所を作って、そこへ移る。ログインしないまま残っている場所があれば、それを使う
    @MainActor static func add(_ s: String) {
        var l = list(s); if let a = l.first(where: { !$0.id.isEmpty && !$0.signed }) { pick(s, a.id); return }
        let a = One(id: UUID().uuidString); l.append(a); keep(l, s); pick(s, a.id)
    }
    /// ログインをやめたときに戻る先
    static func other(_ s: String) -> One? { let n = now(s), was = box.string(forKey: "accountWas-" + s), l = list(s).filter { $0.id != n && ($0.signed || $0.id.isEmpty) }; return l.first { $0.id == was } ?? l.first }
    /// ログインした画面が見えたとき。id は、その画面を作ったときのアカウント。
    /// 今のアカウント(now)に付けると、切り替えてから画面を作り直すまでの間に前の画面から届いた名前が、新しいほうに付いてしまう(試験 #43)
    static func seen(_ s: String, _ id: String, name: String?) {
        var l = list(s); guard let i = l.firstIndex(where: { $0.id == id }) else { return }; l[i].signed = true; if let name, name.count > 1 { l[i].name = name }; keep(l, s)
    }
    /// 足したばかりのアカウントは、ログインの画面から開く
    static func start(_ s: String) -> URL? {
        if s == "yt", secret != nil { return URL(string: "https://m.youtube.com/#nfsecret") }   // 印は App/sites.js が読んで、すぐ消す
        let a = one(s); guard !a.id.isEmpty, !a.signed else { return nil }
        return URL(string: ["x": "https://x.com/i/flow/login", "ig": "https://www.instagram.com/accounts/login/", "yt": "https://accounts.google.com/ServiceLogin?service=youtube&hl=ja&continue=https%3A%2F%2Fm.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Dm%26hl%3Dja%26next%3D%252F"][s]!)
    }
    @MainActor static func store(_ id: String) -> WKWebsiteDataStore { UUID(uuidString: id).map { WKWebsiteDataStore(forIdentifier: $0) } ?? .default() }

    // MARK: シークレットモード(YouTubeだけ)
    /// 入りのあいだだけ使う、使い捨ての保存場所の番号。アカウントの一覧には入れない。覚えておかないので、アプリを開き直すと、いつも切りに戻る。
    /// ログインしていない、まっさらなYouTubeになるので、見た動画も検索も、今のアカウントの履歴やおすすめに残らない。このiPhoneの中にも、画面の写し・見た絵の覚えを残さない(Site.keep と tools/build_ext.py)
    private(set) static var secret: String?
    /// 切ると、そのあいだの記録(YouTubeが置いた控え・検索・見たもの)を、場所ごと消す
    @MainActor static func hide(_ yes: Bool) {
        if yes, secret == nil { let n = UUID().uuidString; secret = n; box.set(n, forKey: "secretPlace") }   // 途中でアプリが落ちても、次に開いたときに消せるように、番号だけ控えておく
        else if !yes, let n = secret { secret = nil; box.removeObject(forKey: "secretPlace"); trash.append(n); sweep() }
    }
    /// 起動したとき。前に消せなかった場所と、シークレットモードのまま終わったときの場所を消す
    @MainActor static func begin() { if let n = box.string(forKey: "secretPlace") { box.removeObject(forKey: "secretPlace"); trash.append(n) }; sweep() }

    // MARK: 小さな絵
    private static func file(_ s: String, _ id: String) -> URL { URL.applicationSupportDirectory.appending(path: "accounts/\(s)-\(id.isEmpty ? "main" : id).png") }
    static func face(_ s: String, _ id: String) -> UIImage? { (try? Data(contentsOf: file(s, id))).flatMap { UIImage(data: $0, scale: 3)?.withRenderingMode(.alwaysOriginal) } }
    /// 届いた絵を、丸く切り抜いて返す。一覧に出す分は、このiPhoneの中に残す。
    /// 絵を開くのも描くのも、画面を描く係ではさせない(初めて開く絵は、色の決まりを読み込むので、画面が0.1秒近く止まることがあった。試験 #181・#196)
    @MainActor static func round(_ data: Data, _ size: CGFloat, _ s: String, _ id: String) async -> UIImage? {
        let u = file(s, id)
        let made = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let i = UIImage(data: data) else { return nil }
            func cut(_ n: CGFloat) -> UIImage { let f = UIGraphicsImageRendererFormat(); f.scale = 3; f.opaque = false; let r = CGRect(x: 0, y: 0, width: n, height: n); return UIGraphicsImageRenderer(size: r.size, format: f).image { _ in UIBezierPath(ovalIn: r).addClip(); i.draw(in: r) }.withRenderingMode(.alwaysOriginal) }
            if let d = cut(28).pngData() { try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? d.write(to: u, options: [.atomic, .completeFileProtection]) }
            return cut(size)
        }.value
        guard list(s).contains(where: { $0.id == id }) else { try? FileManager.default.removeItem(at: u); return nil }; return made   // 描いているあいだに外されたアカウントの絵は、残さない
    }

    // MARK: 外す
    /// このiPhoneから、そのアカウントのログインを消す(SNSのアカウントそのものは消えない)。今使っているものは外せない
    @MainActor static func drop(_ s: String, _ id: String) {
        guard id != now(s) else { return }; keep(list(s).filter { $0.id != id }, s); LastScreen.clear(side: s, id: id); try? FileManager.default.removeItem(at: file(s, id))
        if id.isEmpty {   // 最初からある場所は3つのSNSで共通なので、そのSNSの分だけ消す
            Task { let d = WKWebsiteDataStore.default(), k = WKWebsiteDataStore.allWebsiteDataTypes(), r = await d.dataRecords(ofTypes: k); await d.removeData(ofTypes: k, for: r.filter { x in hosts[s]!.contains { x.displayName == $0 || x.displayName.hasSuffix("." + $0) } }) }
        } else { trash.append(id); sweep() }
    }
    private static var trash: [String] { get { box.stringArray(forKey: "accountsTrash") ?? [] } set { box.set(newValue, forKey: "accountsTrash") } }
    /// 外したアカウントの場所を消す。画面が閉じきるまでは消せないので、少し待って頼み直す。だめなら、次に起動したときに消す
    @MainActor static func sweep() {
        Task { for _ in 0..<8 where !trash.isEmpty {
            for n in trash { if let u = UUID(uuidString: n) { do { try await WKWebsiteDataStore.remove(forIdentifier: u); trash.removeAll { $0 == n } } catch {} } else { trash.removeAll { $0 == n } } }
            if !trash.isEmpty { try? await Task.sleep(for: .seconds(3)) }
        } }
    }

    // MARK: 選ぶ
    /// 長押しで出すメニュー。開くたびに、今の一覧から作り直す
    @MainActor static func menu(_ s: String, _ on: @escaping (Pick) -> Void) -> UIMenu {
        UIMenu(title: s == "yt" && secret != nil ? "シークレットモード中です。見た動画や検索は、履歴に残りません" : "\(titles[s]!)のアカウント", children: [UIDeferredMenuElement.uncached { done in MainActor.assumeIsolated {
            let l = list(s), n = now(s), blank = UIImage(systemName: "person.crop.circle")
            var a: [UIMenuElement] = l.map { x in UIAction(title: title(x, s), image: face(s, x.id) ?? blank, state: x.id == n ? .on : .off) { _ in on(.to(x.id)) } }
            a.append(UIMenu(options: .displayInline, children: [UIAction(title: "アカウントを追加", image: UIImage(systemName: "plus")) { _ in on(.add) }]))
            if s == "yt" { let hid = secret != nil; a.append(UIMenu(options: .displayInline, children: [UIAction(title: hid ? "シークレットモードを終わる" : "シークレットモードにする", image: Veil.icon(22, on: hid)) { _ in on(.secret) }])) }
            if s == "yt" { a.append(UIMenu(options: .displayInline, children: [UIAction(title: "日本語に訳す", image: UIImage(systemName: "character.bubble"), state: Words.on ? .on : .off) { _ in on(.words) }])) }
            let rest = l.filter { $0.id != n }
            if !rest.isEmpty, s != "yt" || secret == nil { a.append(UIMenu(title: "アカウントを外す", image: UIImage(systemName: "minus.circle"), children: rest.map { x in UIAction(title: title(x, s), image: face(s, x.id) ?? blank, attributes: .destructive) { _ in on(.drop(x.id)) } })) }
            done(a)
        } }])
    }
}

/// ログインの画面の下に出す「○○に戻る」。押すと前のアカウントへ、長押しで一覧。
/// ホームのほかの画面でログインが開いたとき(インスタの中のアカウントの切り替えなど)は、「ホームに戻る」(quit)になる
final class BackPill: UIButton {
    static let room: CGFloat = 12 + 46 + 10   // 画面の下の余白の上に、これが使う高さ。ページは、この分だけ短くする(重ねると、ページの一番下のボタンが押せない)
    private var plain = false
    init(_ s: String, in v: UIView, quit: (() -> Void)? = nil, _ on: @escaping (Accounts.Pick) -> Void) {
        side = s; people = Accounts.menu(s, on); super.init(frame: .zero); isHidden = true; translatesAutoresizingMaskIntoConstraints = false; v.addSubview(self)
        addAction(UIAction { [weak self] _ in if self?.plain == true { quit?() } else { on(.back) } }, for: .touchUpInside)
        NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: v.centerXAnchor), bottomAnchor.constraint(equalTo: v.safeAreaLayoutGuide.bottomAnchor, constant: -12), heightAnchor.constraint(equalToConstant: 46)])
    }
    required init?(coder: NSCoder) { fatalError() }
    private let side: String, people: UIMenu
    /// ログインの画面にいるときだけ出す。戻る先がなければ出さない。出しているかどうかを返す
    @discardableResult func show(_ yes: Bool, quit: Bool = false) -> Bool {
        guard yes else { isHidden = true; return false }; let a = quit ? nil : Accounts.other(side); guard quit || a != nil else { isHidden = true; return false }; superview?.bringSubviewToFront(self); guard isHidden || plain != quit else { return true }; isHidden = false; plain = quit; menu = quit ? nil : people
        var c = quit ? UIButton.Configuration.plain() : UIButton.Configuration.filled(); c.cornerStyle = .capsule; if quit { c.baseForegroundColor = .secondaryLabel } else { c.baseBackgroundColor = .label; c.baseForegroundColor = .systemBackground }; c.image = UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)); c.imagePadding = 6; c.indicator = .none
        c.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 20); c.attributedTitle = AttributedString((a.map { Accounts.title($0, side) } ?? "ホーム") + "に戻る", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .semibold)])); configuration = c; return true
    }
}

/// ログインの途中で開く小さな窓(AppleやGoogleなど)。どこのサイトかが分かるように、上に住所と「閉じる」を出す
final class LoginSheet: UIViewController {
    private let web: WKWebView, line = UIProgressView(progressViewStyle: .bar); private var look: [NSKeyValueObservation] = []
    init(_ w: WKWebView) { web = w; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() { view = web }
    override func viewDidLoad() {
        super.viewDidLoad(); navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        line.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(line)
        NSLayoutConstraint.activate([line.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), line.leadingAnchor.constraint(equalTo: view.leadingAnchor), line.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        look = [web.observe(\.url, options: .initial) { [weak self] w, _ in MainActor.assumeIsolated { self?.title = w.url?.host ?? "読み込み中" } },
                web.observe(\.estimatedProgress) { [weak self] w, _ in MainActor.assumeIsolated { self?.line.setProgress(Float(w.estimatedProgress), animated: true); self?.line.isHidden = w.estimatedProgress >= 1 } }]
    }
    static func wrap(_ w: WKWebView) -> UIViewController { let n = UINavigationController(rootViewController: LoginSheet(w)); n.modalPresentationStyle = .pageSheet; n.overrideUserInterfaceStyle = .light; return n }
}
