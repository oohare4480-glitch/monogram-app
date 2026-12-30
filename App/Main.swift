import UIKit
import WebKit

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Trail.shared.begin(); Accounts.begin(); window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = Deck(); window?.makeKeyAndVisible()
        return true
    }
}

/// 下のメニュー1つ分の画面。切り替えても閉じずに取っておく
final class Tab: NSObject, WKWebExtensionTab {
    let web: WKWebView, root: String, spin = Plate(), born = CACurrentMediaTime(); var seen = -Double.infinity   // seen: 最後に見ていた時刻
    unowned let owner: Browser
    var watch: NSKeyValueObservation?, ready = false, told = false, turning = false, was = false, pull: Pull?, stale: UIView?, top: NSLayoutConstraint?, full = false, dead = false
    var past: [(path: String, shot: UIView)] = [] { didSet { swipe() } }   // 開いてきた道の写し(引いて戻るとき、後ろに見せる)
    var free = true { didSet { swipe() } }   // iPhone標準の「引いて戻る」を使ってよいか
    private func swipe() { let on = free && past.isEmpty; if web.allowsBackForwardNavigationGestures != on { web.allowsBackForwardNavigationGestures = on } }
    var menu: Bool?, beside: Bool?   // メニューを出す画面か(最後に届いた知らせ)。menu: 下に浮かせるとき、beside: 左の余白に縦に置くとき(iPad。ページに重ならないので、メッセージの中などでも出しておける)
    // gated: ログインや本人確認の画面が出ている(ホームのほかの画面で)。sign: そのうち、名前やパスワードを入れる画面。away: インスタの本体ではないページ(アカウントセンターなど)。low: ページの下の端
    // doorAt: gated になったときの住所。fresh: そのあと、ページが新しく開いたか(同じページのまま窓が閉じただけなら、ログインは変わっていない)
    var gated = false { didSet { if gated, !oldValue { doorAt = web.url?.path ?? ""; fresh = false } } }
    var doorAt = "", fresh = false
    var over = false   // ページの上に、窓(コメント欄・アカウントの一覧など)が開いている(最後に届いた知らせ)
    var sign = false, away = false, low: NSLayoutConstraint?
    init(_ web: WKWebView, _ root: String, _ owner: Browser) { self.web = web; self.root = root; self.owner = owner }
    func webView(for c: WKWebExtensionContext) -> WKWebView? { web }
    func window(for c: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { owner }
    func isSelected(for c: WKWebExtensionContext) -> Bool { (owner.front ?? owner.current) === self }
}

/// 本物のWeb版をメニューごとの画面で開き、フィルターを組み込む。ログイン情報はWebKitの保存領域だけに残り、このアプリは読まない。
final class Browser: UIViewController, UIGestureRecognizerDelegate, WKNavigationDelegate, WKUIDelegate, WKWebExtensionControllerDelegate, WKWebExtensionWindow, WKScriptMessageHandlerWithReply {
    static let paper = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 12/255, green: 16/255, blue: 20/255, alpha: 1) : .white }   // 画面の地の色
    static let home = URL(string: "https://www.instagram.com/")!
    // ログインに必要な範囲だけアプリ内で開く。ほかのリンクはSafariへ
    static let inside = ["instagram.com", "facebook.com"]
    private var context: WKWebExtensionContext!
    private(set) var conf: WKWebViewConfiguration!
    // 隣の画面(YouTube・X)。フィルターからは、同じ窓の中のタブに見える
    private var beside: [Tab] = [], hears: [ObjectIdentifier: ([String: Any]) -> Void] = [:]
    private let crown = Crown()   // 上の段。ホームのWeb画面に載せ、Web側の段は見えなくする
    var strip: Strip { crown.strip }
    /// アカウントごとの保存場所を使う作り
    /// run: アプリを閉じても動かし続けるページ(YouTubeの動画とX)。ほかは、見えていないあいだiPhoneにまるごと休ませてもらう
    func made(_ id: String, run: Bool = false) -> WKWebViewConfiguration { let c = conf.copy() as! WKWebViewConfiguration; c.websiteDataStore = Accounts.store(id); let p = WKPreferences(); p.inactiveSchedulingPolicy = run ? .none : .suspend; c.preferences = p; return c }
    private var whose = Accounts.now("ig")   // 今ある画面が、どのアカウントのものか
    var onAccount: ((Accounts.Pick) -> Void)?, onLogin: (() -> Void)?, onRule: (() -> Void)?   // onLogin: ホームのほかの画面で、ログインが終わった(または、ログアウトした) onRule: フィルターの設定が変わった
    private lazy var pill = BackPill("ig", in: view, quit: { [weak self] in self?.quit() }) { [weak self] in self?.onAccount?($0) }
    /// 一覧が動いている最中か。指で送っているあいだだけでなく、読み直しているあいだも(重い用意は、止まってから始める。裏の画面を1枚作るだけで、0.3〜0.6秒止まる。試験 #141)
    var rolling: Bool { guard let t = current else { return false }; if let p = t.pull { return p.moving || t.stale != nil }; let s = t.web.scrollView; return s.isTracking || s.isDragging || s.isDecelerating }
    var front: Tab? { didSet { if front !== oldValue, let t = front ?? current { controller.didActivateTab(t, previousActiveTab: oldValue ?? current) } } }
    var onReady: (() -> Void)?
    var canHost: Bool { tabs[0] != nil }
    /// 横に払って切り替えてよいか(ホームの上の段にいるときだけ)
    var canSwitch: Bool { index == 0 && host == nil && canHost && presentedViewController == nil && !["/stories", "/create", "/direct"].contains { tabs[0]?.web.url?.path.hasPrefix($0) == true } }
    var deep: Bool { host == index || current?.past.isEmpty == false }   // 戻る所がある画面か
    /// 画面の途中を横に払って切り替えてよいか。こちらは、ホームのほかの画面(検索・リール・プロフィール・重ねて開いた画面)でもよい。ストーリーと、投稿を作る画面、メッセージのやりとりでは、切り替えない
    var canSweep: Bool { canHost && presentedViewController == nil && !["/stories", "/create", "/direct/t/"].contains { current?.web.url?.path.hasPrefix($0) == true } }
    func adopt(_ t: Tab, _ f: @escaping ([String: Any]) -> Void) { beside.append(t); hears[ObjectIdentifier(t)] = f; controller.didOpenTab(t) }
    /// 和訳の入り切りを、開いているYouTubeのページに伝える(App/words.js)
    func words(_ s: String) { for t in beside { t.web.evaluateJavaScript("dispatchEvent(new CustomEvent('nf-words',{detail:'\(s)'}));0") } }
    func release(_ t: Tab) { hears[ObjectIdentifier(t)] = nil; beside.removeAll { $0 === t }; controller.didCloseTab(t) }
    func pause(_ yes: Bool) { away = yes; if let t = current { quiet(t, yes) }; if !yes, let t = current, t.dead { t.dead = false; revive(t) }; if !yes, tabs[0]?.ready == true { prepare() } }
    /// ほかのSNSを見ているあいだ、ページを窓から外して休ませる(App/Nap.swift)。戻るときは、見える画面だけ起こし、ほかは使うときに起こす
    func nap(_ yes: Bool) {
        if yes { all.forEach(rest) } else { current?.web.wake(); if let h = host { tabs[h]?.web.wake() } }
    }
    private func rest(_ t: Tab) { if t.ready, t.stale == nil, t.pull?.busy != true, t.pull?.rising != true { t.web.nap() } }
    /// メモリの少ないiPhoneでは、隠れているメニューの画面も、20秒たったら休ませる(隠しただけでは、ページは見えているつもりで動き続ける)
    private func doze() {
        guard Room.small else { return }; let i = index
        Task { [weak self] in try? await Task.sleep(for: .seconds(20)); _ = await Room.quiet(); guard let self, i == self.index, !self.away else { return }; self.dozeNow() }
    }
    private func dozeNow() { for (k, t) in tabs.enumerated() where k != index && k != host { if let t { rest(t) } }; if host == nil, let g = guest { rest(g) } }
    /// ほかのSNSを見ているあいだに落ちたインスタのページを、裏で開き直して、また休ませる。戻ってから開き直すと、そこで待たせるため
    var fallen: Bool { current?.dead == true }
    func mend() async {
        guard away, let t = current, t.dead, Room.spare(must: true) else { return }; t.dead = false; t.web.wake(); revive(t)
        for _ in 0..<80 where away && !t.ready { try? await Task.sleep(for: .milliseconds(250)) }; try? await Task.sleep(for: .seconds(1)); if away { rest(t) }
    }
    /// 足りない用意を、また1枚ずつ開く(メモリが足りないと言われて閉じたあと、空きが戻ったとき)
    func refill() { if !away, tabs[0]?.ready == true, Room.spare(), order().contains(where: { $0 == 5 ? guest == nil && !roots[4].isEmpty : tabs[$0] == nil }) { prepare() } }
    /// 使っていない用意(先に開いただけのメニューと、重ねる画面)を閉じて、メモリをiPhoneに返す。次に使うとき、また開く。
    /// この10分に見ていたメニューは、続きから見られるように、閉じずに休ませる。hard は、メモリが足りないと言われたとき
    func slim(hard: Bool = false) {
        if host == nil { shutGuest() }
        for i in 1..<5 where i != index { if let t = tabs[i] { if hard || CACurrentMediaTime() - t.seen > 600 { shut(i) } else { rest(t) } } }
    }
    /// 記録に残す、開いているページの数と種類
    var count: String { let a = all.map { ($0, label($0)) } + beside.map { ($0, $0.root) }; return "\(a.count)枚(休み\(a.filter { $0.0.web.napping }.count)) " + a.map { $1 + ($0.web.napping ? "休" : "") }.joined(separator: " ") }
    private func label(_ t: Tab) -> String { t === guest ? "重ねる" : tabs.firstIndex { $0 === t }.map { ["ホーム", "ショート", "メッセージ", "検索", "プロフ"][$0] } ?? "閉じた" }
    var hold = false   // 隣のSNSを先に開いているあいだは、ショート以外のメニューの用意を待つ
    private var away = false   // YouTubeかXを見ているあいだは、裏で新しい画面を開かない
    private var tabs: [Tab?] = [nil, nil, nil, nil, nil], roots = ["/", "/reels/", "/direct/inbox/", "/explore/", ""], index = 0, avatarURL = "", known = false
    // 重ねて開く画面。アカウントや投稿はここで開き、元の画面(host 番目)はそのまま残す
    private var guest: Tab?, host: Int?, preparing: String?, gate = false, lean = false, telling = 0   // gate: ログインの画面が出ている
    // 重ねた画面の奥(1枚目より先)では、iPhone標準の「引いて戻る」に任せる。1枚目では、引くと画面ごと抜ける
    private var depth = 0 { didSet { if depth != oldValue || depth == 0 { guest?.free = depth > 0; pull?.isEnabled = depth == 0 } } }
    private weak var pull: UIPanGestureRecognizer?
    private var all: [Tab] { (tabs + [guest]).compactMap { $0 } }
    var current: Tab? { host == index ? guest : tabs[index] }
    private var web: WKWebView { current!.web }
    private let bar = TabBar(frame: CGRect(x: 0, y: 0, width: 346, height: 57))
    private let controller = WKWebExtensionController(configuration: .default())
    private let cover = UILabel(), wait = Medal(), photos = PhotoPicker(), slide = Slide()
    private let reelHead = UIView()   // ショート動画の上の段(「+」と見出し)
    private let lane = Lane(), pipe = Lane(); private var zoom: CGFloat = 1   // ページを置く帯(pipe はリールの分)と、ページの中の1が画面のいくつに見えるか(iPad。App/Pad.swift)
    private var flat: [NSLayoutConstraint] = [], rail: [NSLayoutConstraint] = []   // メニューの置き方。下に横長か、左に縦長(iPad)か
    private var hall: Hall?   // ログイン前の入口と、ログインの画面の上の段(App/Hall.swift)。使うときに作る

    override func loadView() { let v = Side(frame: UIScreen.main.bounds); v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; v.page = { [weak self] in self?.current?.web }; view = v }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); zoom = lane.fit(view.bounds.size); _ = pipe.fit(view.bounds.size); if Pad.on { stand() } }
    /// iPadのメニューの置き場所。左の余白に入るなら縦に、細い窓ではiPhoneと同じに下へ
    private func stand() {
        let yes = Pad.rail(view.bounds.size), x = min(20, ((view.bounds.width - Pad.column(view.bounds.size).wide) / 2 - 62) / 2); if let l = rail.first, l.constant != x { l.constant = x }; guard yes != bar.tall || !(yes ? rail : flat)[0].isActive else { return }
        bar.tall = yes; NSLayoutConstraint.deactivate(yes ? flat : rail); NSLayoutConstraint.activate(yes ? rail : flat); if known, let m = current.flatMap({ menu($0) }) { bar.isHidden = !m }; ground()
    }
    /// この画面で、メニューを出すか(まだ知らせが届いていなければ nil)
    private func menu(_ t: Tab) -> Bool? { bar.tall ? t.beside : t.menu }
    override func viewWillTransition(to s: CGSize, with c: any UIViewControllerTransitionCoordinator) { super.viewWillTransition(to: s, with: c); reshape(); c.animate(alongsideTransition: nil) { [weak self] _ in self?.reshaped() } }
    /// iPadの向きや窓の大きさが変わる前と後。前の大きさの写しは使えない
    func reshape() { for t in all { for l in t.past { Slide.blank(l.shot, Self.paper) }; t.pull?.turned() } }
    func reshaped() { all.forEach { $0.pull?.fitted() } }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); if Pad.on { crown.lead = Pad.over(view, lane.layoutFrame.minX) } }
    /// ページの後ろと左右の色。ストーリーズは黒い画面なので、iPadの左右の余白も黒くする
    private func mat() { view.backgroundColor = current?.full == true || (Pad.on && current?.web.url?.path.hasPrefix("/stories/") == true) ? .black : Self.paper }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = Self.paper; lane.put(in: view, column: true); pipe.put(in: view, column: true, reel: true)
        #if DEBUG
        mark("画面")
        #endif
        controller.delegate = self
        cover.textColor = .secondaryLabel; cover.textAlignment = .center; cover.frame = view.bounds
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(cover)
        wait.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY); wait.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]; view.addSubview(wait); wait.startAnimating()
        bar.translatesAutoresizingMaskIntoConstraints = false; bar.isHidden = true; view.addSubview(bar)
        // iPadでは、左の余白に縦に置く。細い窓では下に置き、間のびしないように幅を決めて真ん中に
        let full = bar.widthAnchor.constraint(equalToConstant: 400); full.priority = .defaultHigh
        flat = [bar.heightAnchor.constraint(equalToConstant: 57), bar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -23)] + (Pad.on ? [full, bar.centerXAnchor.constraint(equalTo: view.centerXAnchor), bar.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 22)] : [bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22)])
        rail = [bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), bar.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor), bar.widthAnchor.constraint(equalToConstant: 62), bar.heightAnchor.constraint(equalToConstant: 308)]
        if Pad.on { stand(); let m = Margin(target: self, action: #selector(hauled)); m.reach = .infinity; m.name = "rail"; m.delegate = self; bar.addGestureRecognizer(m) } else { NSLayoutConstraint.activate(flat) }
        TextReader.log = { s in Task { @MainActor in Trail.shared.note(s) } }; TextReader.shared.warmUp(); Symbols.warm(); Task { await start() }
    }

    private func start() async {
        // 先にフィルターを読み込む。失敗したら、フィルターなしの画面は見せずに理由を出す
        do {
            let ext = try await WKWebExtension(resourceBaseURL: Bundle.main.url(forResource: "ext", withExtension: nil)!)
            let c = WKWebExtensionContext(for: ext); c.uniqueIdentifier = "checker"
            for p in ext.requestedPermissions { c.setPermissionStatus(.grantedExplicitly, for: p) }
            for p in ext.allRequestedMatchPatterns { c.setPermissionStatus(.grantedExplicitly, for: p) }
            #if DEBUG
            c.isInspectable = true
            #endif
            context = c
            #if DEBUG
            if !ProcessInfo.processInfo.arguments.contains("-nofilter") { try controller.load(c) }
            #else
            try controller.load(c)
            #endif
        } catch { wait.stopAnimating(); first?.removeFromSuperview(); bar.isHidden = true; cover.isHidden = false; cover.numberOfLines = 0; cover.text = "フィルターを読み込めませんでした\n\(error.localizedDescription)"; return }

        #if DEBUG
        mark("フィルター準備")
        #endif
        conf = WKWebViewConfiguration()
        #if DEBUG
        if args.contains("-lockdown") { conf.defaultWebpagePreferences.isLockdownModeEnabled = true }   // シミュレータでロックダウンモードの動きを試す
        #endif
        conf.webExtensionController = controller; conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []   // 動画は公式アプリのように自動で再生する
        conf.applicationNameForUserAgent = "Version/18.4 Mobile/15E148 Safari/604.1"   // 変えない。ログイン中に名乗りが変わると、インスタに不正アクセスを疑われるおそれがある
        if Pad.on { conf.defaultWebpagePreferences.preferredContentMode = .mobile }   // iPadは、何も言わないとパソコン用のページを開く
        if Pad.on, let u = Bundle.main.url(forResource: "wide", withExtension: "js"), let s = try? String(contentsOf: u, encoding: .utf8) { conf.userContentController.addUserScript(WKUserScript(source: "(() => {" + s + "})()", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }   // インスタとXを、スマホの幅で並べる
        // 投稿が画面に組み立てられる前に見るフィルター
        #if DEBUG
        let pre = !ProcessInfo.processInfo.arguments.contains("-nofilter")
        #else
        let pre = true
        #endif
        if pre, let u = Bundle.main.url(forResource: "pre", withExtension: "js"), let s = try? String(contentsOf: u, encoding: .utf8) {
            conf.userContentController.addUserScript(WKUserScript(source: s, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        if let u = Bundle.main.url(forResource: "words", withExtension: "js"), let s = try? String(contentsOf: u, encoding: .utf8) { conf.userContentController.addUserScript(WKUserScript(source: "(() => {" + s + "})()", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }   // YouTubeの和訳
        if let u = Bundle.main.url(forResource: "sites", withExtension: "js"), let s = try? String(contentsOf: u, encoding: .utf8) { conf.userContentController.addUserScript(WKUserScript(source: "(() => {" + s + "})()", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }
        #if DEBUG
        // -early JSファイル : ページの読み込み開始と同時に動かす見張り(シミュレータ用)
        if let i = args.firstIndex(of: "-early"), let js = try? String(contentsOfFile: args[i + 1].hasPrefix("/") ? args[i + 1] : URL.documentsDirectory.appending(path: args[i + 1]).path, encoding: .utf8) { conf.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }
        // -nopost : 公開(configure・media)の通信を、アプリの外へ出る前に止める(投稿の手順を試すとき用)
        if args.contains("-nopost") {
            let rule = #"[{"trigger":{"url-filter":"configure"},"action":{"type":"block"}},{"trigger":{"url-filter":"/media/"},"action":{"type":"block"}}]"#
            guard let l = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "nopost", encodedContentRuleList: rule) else { cover.text = "投稿を止められないので中止"; return }
            conf.userContentController.add(l)
        }
        // -noig : インスタへの通信を全部止める(本物のアカウントに触れずに試すとき用)
        if args.contains("-noig") {
            let rule = #"[{"trigger":{"url-filter":"^https?://[^/]*instagram"},"action":{"type":"block"}},{"trigger":{"url-filter":"^https?://[^/]*facebook"},"action":{"type":"block"}},{"trigger":{"url-filter":"^https?://[^/]*fbcdn"},"action":{"type":"block"}}]"#
            guard let l = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "noig", encodedContentRuleList: rule) else { cover.text = "通信を止められないので中止"; return }
            conf.userContentController.add(l)
        }
        // -safe / -probe : 試験中に、いいね・フォロー・送信などを誤って押しても効かないようにする
        if args.contains("-safe") || args.contains("-probe") {
            let js = #"(()=>{const L=/^(いいね！?|「いいね！」を取り消す|Like|Unlike|再投稿|Repost|シェアする?|Share|保存する?|Save|送信|Send)$/,T=/^(フォロー(する|中|バック(する)?)?|Follow( back)?|投稿する?|送信|シェア|Post|Send|Share|ストーリーズ(に追加|をシェア)|Add to story)$/;const stop=(e)=>{const b=e.target.closest?.('button,[role="button"],a');const s=e.target.closest?.('svg')||b?.querySelector('svg');if(e.type==='dblclick'||(s&&L.test(s.getAttribute('aria-label')||''))||(b&&T.test(b.textContent.trim()))){e.preventDefault();e.stopImmediatePropagation();document.documentElement.dataset.nfBlocked=(+document.documentElement.dataset.nfBlocked||0)+1}};for(const n of ['click','dblclick','submit'])window.addEventListener(n,stop,true)})()"#
            conf.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        }
        #endif
        for n in ["nfocr", "nfhome", "nfnav", "nfpop", "nflike", "nffail", "nfpick", "nfslide", "nfopen", "nfdepth", "nfplus", "nfsite", "nfrule", "nfside", "nfwords"] { conf.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: n) }
        NotificationCenter.default.addObserver(self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
        makeHead(); bar.onTap = { [weak self] i in self?.tapped(i) }; bar.onHold = { [weak self] in self?.settings() }; bar.people = Accounts.menu("ig") { [weak self] in self?.onAccount?($0) }
        let beat = Timer(timeInterval: 15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.nudge() } }; RunLoop.main.add(beat, forMode: .common)
        controller.didOpenWindow(self); controller.didFocusWindow(self); make(0, load: false); show(0); wait.stopAnimating(); wait.isHidden = true
        #if DEBUG
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-mock") {
            web.loadHTMLString(try! String(contentsOfFile: ProcessInfo.processInfo.arguments[i + 1], encoding: .utf8), baseURL: Self.home)
            if args.contains("-mockreels"), args.contains("-noig") { make(1, load: false); tabs[1]?.web.loadHTMLString("<meta name=viewport content='width=device-width'><body style='background:#234'><div style='position:fixed;bottom:0'><a href='/direct/inbox/'></a><a href='/explore/'></a></div><video></video>", baseURL: URL(string: "/reels/", relativeTo: Self.home)) }   // リールの上の段だけを試す
            return
        }
        #endif
        #if DEBUG
        if let i = args.firstIndex(of: "-probe") {   // -probe URL 秒 JSファイル : 本物の画面で測る(test/probe.sh)
            let u = URL(string: args[i + 1])!; let t = roots.firstIndex(of: u.path().hasSuffix("/") ? u.path() : u.path() + "/") ?? 0
            if tabs[t] == nil { make(t, load: false) }; show(t); web.load(URLRequest(url: u)); Task { await probe(Double(args[i + 2])!, args[i + 3]) }; return
        }
        #endif
        web.load(URLRequest(url: Accounts.start("ig") ?? Self.home)); remember()
    }
    /// アカウントを替えたとき: 画面をぜんぶ閉じて、選んだアカウントの保存場所で作り直す
    func renew() {
        shutGuest(); host = nil; depth = 0; origin = nil
        for i in tabs.indices { shut(i) }
        whose = Accounts.now("ig"); gate = false; entering = false; roots[4] = ""; avatarURL = ""; known = false; bar.unread = false; bar.avatar = nil; bar.isHidden = true; pill.show(false); hall?.turn(.off); first = nil; index = 0
        ghost(); make(0, load: false); show(0); web.load(URLRequest(url: Accounts.start("ig") ?? Self.home)); remember()
    }
    /// 前回のホームの画面を先に出しておく。新しい投稿が届いたら入れ替わる
    private var first: UIView?
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        #if DEBUG
        if args.contains("-mock") || args.contains("-probe") { return }
        #endif
        if tabs[0] == nil { ghost() }
    }
    private var fine: CGFloat { view.window?.screen.scale ?? 3 }
    /// 前回のホームの写しに、ロゴの段を重ねた板
    private func shade() -> UIView? {
        let c = Pad.column(view.bounds.size).wide
        guard let i = LastScreen.load(dark: traitCollection.userInterfaceStyle == .dark, scale: fine), LastScreen.fits(i, c) else { return nil }
        let v = UIImageView(image: i), y = view.safeAreaInsets.top; v.contentMode = .top; v.clipsToBounds = true; v.backgroundColor = Self.paper; v.isUserInteractionEnabled = true
        v.frame = CGRect(x: (view.bounds.width - c) / 2, y: y, width: c, height: view.bounds.height - y); if Pad.on { v.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleHeight] }
        place(Crown(), v); return v
    }
    private func ghost() {
        guard first == nil, let v = shade() else { return }
        view.insertSubview(v, belowSubview: bar); first = v; bar.isHidden = false; bar.avatar = LastScreen.me(scale: fine); cover.isHidden = true; wait.stopAnimating()
    }
    private func remember() {
        guard let t = tabs[0], let v = first else { return }
        veil(t, v); known = true; first = UIView()
        #if DEBUG
        mark("前回の画面")
        #endif
    }
    /// 写しの板を、ページが出るまで載せておく。長くても12秒
    private func veil(_ t: Tab, _ v: UIView) { view.insertSubview(v, belowSubview: bar); t.stale = v; Task { [weak self, weak t, weak v] in try? await Task.sleep(for: .seconds(12)); if let t, let v, t.stale === v { self?.uncover(t) } } }
    private(set) var shotAt = -Double.infinity   // 最後に写しを取った時刻
    /// アプリを離れるとき、ホームの一番上を見ていれば、その画面を取っておく
    @objc func leave() {
        guard view.window != nil, !view.isHidden, index == 0, host == nil, let t = tabs[0], !t.web.napping, t.ready, t.stale == nil, !bar.isHidden, t.web.url?.path == "/", t.web.scrollView.contentOffset.y < 60 else { return }
        shotAt = CACurrentMediaTime(); let dark = traitCollection.userInterfaceStyle == .dark, c = WKSnapshotConfiguration(); c.afterScreenUpdates = false   // 「次に描いたとき」を待つと、アプリを離れたあとは描かないので、返事が来ない
        LastScreen.take(t.web, c, side: "ig", dark: dark, id: whose, me: bar.avatar) { [weak self] in self?.anew() }
        #if DEBUG
        if args.contains("-demo") { let t0 = Date(); debugOld = -1; t.web.takeSnapshot(with: nil) { [weak self] _, _ in self?.debugOld = Date().timeIntervalSince(t0) } }   // 前の作り方だと、裏にいるあいだに返事が来るか
        #endif
    }
    /// 写しを残せなかった、またはフィルターの設定が変わって捨てた。次に離れるとき、間をおかずに撮り直す
    func anew() { shotAt = -.infinity }
    @objc private func back() { nudge(); if tabs[0]?.ready == true { prepare() } }
    /// フィルターの裏方(絵の文字を読む係)を、見ているあいだは閉じさせない。30秒なにも頼まないとiPhoneに閉じられ、次の絵が届いた瞬間に作り直しになる。
    /// 作り直しはWeb画面を1枚作る仕事で、画面を描く係がそのあいだ止まる。動画を見たり投稿を読んだりしたあとに送り始めると、そこで引っかかっていた。声をかけるだけで、30秒の時計が巻き戻る
    private func nudge() { guard context?.isLoaded == true, UIApplication.shared.applicationState != .background else { return }; context.loadBackgroundContent { _ in } }
    #if DEBUG
    /// 自動の試験(Deck の demo)から見るところ
    var debugStale: Bool { tabs[0]?.stale != nil }   // 前回の画面が載っているか
    var debugHome: (web: WKWebView, crown: Bool, ready: Bool, resting: Bool)? { tabs[0].map { ($0.web, bared($0), $0.ready, $0.stale == nil && $0.pull?.busy != true) } }
    var debugPages: [(String, WKWebView)] { all.map { ("ig" + ($0 === guest ? "(重ねる)" : "") + ($0.web.url?.path ?? "-"), $0.web) } + beside.map { ($0.root + ($0.web.url?.path ?? "-"), $0.web) } }
    /// 使っていない用意が残っていないか(この10分に見ていたメニューは、休ませて残す)
    var debugAlone: Bool { guest == nil && tabs.dropFirst().allSatisfy { t in t.map { $0.web.napping && CACurrentMediaTime() - $0.seen < 600 } ?? true } }
    func debugEcho() { if let t = tabs[0] { heard(["me": "/me_test/", "nav": true, "bar": true, "side": true], t) } }
    func debugLean() { lean = true }   // 試験のMacは遅いので、ほかのメニューの先読みを減らす
    func debugShow(_ i: Int) { show(i) }
    var debugIndex: Int { index }
    func debugDoze() { dozeNow() }
    func debugTab(_ i: Int) -> (ready: Bool, web: WKWebView)? { tabs[i].map { ($0.ready, $0.web) } }
    /// 下のメニューが、どのページよりも手前にあるか
    var debugOver: Bool { let v = view.subviews; return all.allSatisfy { (v.firstIndex(of: $0.web) ?? -1) < (v.firstIndex(of: bar) ?? -1) } }
    func debugRefresh() { if let t = tabs[0] { refresh(t) } }
    func debugTap() { tapped(0) }
    var debugPill: Bool { !pill.isHidden }
    var debugHall: Hall? { hall?.isHidden == false ? hall : nil }
    var debugRail: CGRect? { bar.tall && !bar.isHidden ? bar.frame : nil }
    var debugLane: (CGRect, CGRect) { (lane.layoutFrame, pipe.layoutFrame) }
    var debugOld = 0.0
    weak var debugPopup: WKWebView?   // フィルターの設定の窓
    var debugBorn = 0   // フィルターの裏方が作られた回数。作るたびに、iPhoneがここを呼ぶ
    @objc(_webExtensionController:didCreateBackgroundWebView:forExtensionContext:) func debugBirth(_ c: WKWebExtensionController, _ w: WKWebView, _ x: WKWebExtensionContext) { debugBorn += 1; Trail.shared.note("裏方を作った \(debugBorn)回目") }
    var debugTrace: [CGFloat] { tabs[0]?.pull?.trace ?? [] }
    /// 開いている設定の窓の大きさ(開いていなければ nil)
    var debugSheet: CGSize? { presentedViewController.flatMap { $0.isBeingDismissed ? nil : $0.viewIfLoaded?.bounds.size } }
    var debugPuller: Pull? { tabs[0]?.pull }
    var debugBar: Bool { !bar.isHidden }
    /// ロゴの段が、輪の画面にも隠れずに見えているか
    private func bared(_ t: Tab) -> Bool { let s = t.web.subviews; guard !crown.isHidden else { return false }; guard t.spin.isAnimating, let a = s.firstIndex(of: crown), let b = s.firstIndex(of: t.spin) else { return true }; return a > b }
    var debugGuest: WKWebView? { host == nil ? nil : guest?.web }
    func debugClose() { close() }
    private var args: [String] { ProcessInfo.processInfo.arguments }
    /// 起動からの経過(ms)。どこで待たせているかを見る
    private var marks: [String] = []
    private static let born: Double = { var i = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, q = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]; sysctl(&q, 4, &i, &n, nil, 0); let t = i.kp_proc.p_starttime; return Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }()
    private func mark(_ s: String) { marks.append("\(s)=\(Int((Date().timeIntervalSince1970 - Self.born) * 1000))") }
    private func probe(_ wait: Double, _ file: String) async {
        try? await Task.sleep(for: .seconds(wait))
        var r: String
        do { r = try await web.callAsyncJavaScript(String(contentsOf: file.hasPrefix("/") ? URL(filePath: file) : URL.documentsDirectory.appending(path: file), encoding: .utf8), contentWorld: .page) as? String ?? "空" } catch { r = "失敗 \(error)" }
        r += "\n経過 " + marks.joined(separator: " ") + "\nロックダウンモード=\(web.configuration.defaultWebpagePreferences.isLockdownModeEnabled)"
        try? r.write(to: URL.documentsDirectory.appending(path: "probe.txt"), atomically: true, encoding: .utf8)
    }
    #endif

    // MARK: メニューごとの画面
    private func make(_ i: Int, load: Bool = true) {   // i が 5 なら、重ねて開くための画面
        let w = WKWebView(frame: view.bounds, configuration: made(whose)), t = Tab(w, i == 5 ? roots[4] : roots[i], self); if i == 5 { guest = t } else { tabs[i] = t }
        #if DEBUG
        w.isInspectable = true
        if args.contains("-desktop") { w.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15" }
        #endif
        Pad.wear(w)
        w.navigationDelegate = self; w.uiDelegate = self; w.allowsBackForwardNavigationGestures = true; w.allowsLinkPreview = false
        w.isOpaque = false; w.backgroundColor = i == 1 ? .black : Self.paper; w.isHidden = true
        w.translatesAutoresizingMaskIntoConstraints = false; view.insertSubview(w, belowSubview: bar)
        if i == 1 { w.scrollView.contentInsetAdjustmentBehavior = .never; w.scrollView.bounces = false; w.overrideUserInterfaceStyle = .dark }   // ショート動画は時計の後ろまで広げる
        else {
            let p = Pull(w); t.pull = p; p.paper = Self.paper; p.top = i == 0 ? Strip.height : 0; p.may = { [weak t] in t?.ready == true && t?.stale == nil }
            p.onPull = { [weak self, weak t] in if let t { self?.refresh(t, pulled: true) } }
        }
        t.spin.translatesAutoresizingMaskIntoConstraints = false; t.spin.backgroundColor = w.backgroundColor; w.addSubview(t.spin); t.spin.startAnimating()
        if i == 0 {
            place(crown, w); w.bringSubviewToFront(t.spin); topped = false; crown.isHidden = true
            crown.onPlus = { [weak self] b in guard let self else { return }; self.ask(at: b.convert(CGPoint(x: b.bounds.midX, y: b.bounds.maxY - 8), to: self.view)) }
            crown.onSift = { [weak self] in self?.settings() }; crown.onLogo = { [weak self, weak t] in if let t, t === self?.current, !t.spin.isAnimating { self?.refresh(t) } }
            crown.onHeart = { [weak t] in t?.web.evaluateJavaScript("dispatchEvent(new Event('nf-heart'));0") }
        }
        t.full = i == 1; t.top = w.topAnchor.constraint(equalTo: i == 1 ? view.topAnchor : view.safeAreaLayoutGuide.topAnchor)
        t.low = w.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([t.top!, t.low!,
            w.leadingAnchor.constraint(equalTo: (i == 1 ? pipe : lane).leadingAnchor), w.trailingAnchor.constraint(equalTo: (i == 1 ? pipe : lane).trailingAnchor),
            t.spin.topAnchor.constraint(equalTo: w.topAnchor), t.spin.bottomAnchor.constraint(equalTo: w.bottomAnchor), t.spin.leadingAnchor.constraint(equalTo: w.leadingAnchor), t.spin.trailingAnchor.constraint(equalTo: w.trailingAnchor)])
        if i == 0 { t.watch = w.observe(\.url) { [weak self] w, _ in MainActor.assumeIsolated { self?.moved(w.url?.path ?? ""); if Pad.on { self?.mat() } } } }
        if i > 0 {   // ほかの画面でホームへ進んだら、ホームの画面を出す
            t.watch = w.observe(\.url) { [weak self, weak t] w, _ in MainActor.assumeIsolated {
                if Pad.on { self?.mat() }
                guard let self, let t, t.ready, w.url?.path == "/", w.url?.host == Self.home.host else { return }
                // ログインや本人確認が終わった、またはログアウトした(ページごと「/」を開き直した)。ホームもほかの画面も前のログインのままなので、全部作り直す。ページの中のリンクで「/」へ来たときは、読み込みは始まらない
                if t.gated || w.isLoading { t.gated = false; self.entered(); return }
                if t === self.guest { self.drop(); if self.host == nil { self.show(0) }; return }
                if self.current === t { self.show(0) }
                if w.canGoBack { w.goBack() } else { self.go(t) }
            } }
        }
        if i == 5 {   // 左端から指で引いて戻る
            t.free = false; let p = Pad.edge(self, #selector(pulled)); pull = p; w.addGestureRecognizer(p); w.scrollView.panGestureRecognizer.require(toFail: p)
        }
        // 左端から引いて戻る。前の画面の写しを後ろに見せる(写しがないときは、iPhone標準の動きに任せる)
        let e = Pad.edge(self, #selector(turned)); e.delegate = self; e.name = "turn"; w.addGestureRecognizer(e); w.scrollView.panGestureRecognizer.require(toFail: e)
        for g in w.gestureRecognizers ?? [] where g !== e && g !== pull && g is UIScreenEdgePanGestureRecognizer { g.require(toFail: e) }
        controller.didOpenTab(t); if i > 0 { Trail.shared.note("インスタの\(label(t))を開き始めた 空き\(Room.free)MB") }
        if load { go(t) }
    }
    /// ログインが変わった。前回の画面の写しは前のログインのものなので捨て、画面をぜんぶ作り直す
    private var entering = false, swaps: [Double] = []
    /// 名前が替わったときに開き直してよいか。画面どうしの名前が食い違ったままでも、開き直し続けないように、3分に3回まで
    private func swapped() -> Bool { let n = CACurrentMediaTime(); swaps = swaps.filter { n - $0 < 180 }; guard swaps.count < 3 else { return false }; swaps.append(n); return true }
    private func entered() {
        guard !entering else { return }; entering = true; Trail.shared.note("インスタのログインが変わった"); LastScreen.clear(side: "ig", id: whose); if let f = onLogin { f() } else { renew() }
    }
    /// ホームのほかの画面で開いたログインを、やめる
    private func quit() { guard let t = current, t !== tabs[0] else { return }; t.gated = false; t.sign = false; if t === guest { close() } else { show(0); go(t) } }
    /// ログインの画面にいるときだけ、下に「戻る」を出す。ページの下の端は、アプリが下に出すものに隠れないように、その分だけ上げる(ページの一番下にボタンがあることが多い)
    private func ground() {
        hall?.isHidden = hall?.face == .off || current !== tabs[0]; let on = current?.sign == true && pill.show(true, quit: current !== tabs[0]); if !on { pill.show(false) }
        for t in all {
            guard let l = t.low, t.pull?.busy != true, t.pull?.rising != true else { settle(t); continue }
            let y: CGFloat = on && t === current ? BackPill.room + view.safeAreaInsets.bottom : t.away && known && !t.gated && !bar.tall ? 23 + 57 + 8 : 0; if l.constant != -y { l.constant = -y }
            if t === tabs[0], let h = hall { let y: CGFloat = h.face == .off ? 0 : Strip.height; if t.top?.constant != y { t.top?.constant = y } }   // 上の段の下から、ページを始める
        }
    }
    /// 引いて読み直している途中は、ページの大きさを変えない(iPhoneの部品が、一覧を飛ばしてしまう)。終わってから合わせる
    private var waiting = false
    private func settle(_ t: Tab) {
        guard !waiting else { return }; waiting = true
        Task { [weak self, weak t] in while let t, t.pull?.busy == true || t.pull?.rising == true { try? await Task.sleep(for: .milliseconds(150)) }; self?.waiting = false; self?.ground() }
    }
    /// ログイン前の入口(door)や、ログインの画面の上の段(row)を出す。終わったらしまう(off)
    private func greet(_ f: Hall.Face) {
        guard let t = tabs[0], f != .off || hall != nil else { return }
        let h = hall ?? Hall(frame: view.bounds); defer { ground() }; guard h.face != f else { return }
        if hall == nil {
            hall = h; h.strip.onPick = { [weak self] in self?.crown.strip.onPick?($0) }
            h.onGo = { [weak self] p in if let w = self?.tabs[0]?.web, let u = URL(string: p, relativeTo: Self.home) { w.load(URLRequest(url: u)) } }
        }
        if f != .off { view.insertSubview(h, belowSubview: bar) }; Trail.shared.note("インスタのログイン前の画面 \(f == .door ? "入口" : f == .row ? "ページのまま" : "終わり")")   // ログインが勝手に外れたと言われたときに、いつからかが分かる
        h.turn(f) { [weak self, weak t] in if let self, let t, t === self.tabs[0], t.ready { self.uncover(t) } }; t.web.accessibilityElementsHidden = f == .door
    }
    private func place(_ s: UIView, _ v: UIView) { s.frame = CGRect(x: 0, y: 0, width: v.bounds.width, height: Strip.height); s.autoresizingMask = .flexibleWidth; v.addSubview(s) }
    private func go(_ t: Tab) { if let u = URL(string: t.root, relativeTo: Self.home) { t.web.load(URLRequest(url: u)) } }
    private func show(_ i: Int) {
        let old = current; if tabs[i] == nil { make(i) }
        if tabs[i]?.web.napping == true { bar.select(i); CATransaction.flush() }   // 休んでいるページを起こすのに0.1〜0.2秒かかるので、押した印だけ先に変えて見せる
        index = i; old?.seen = CACurrentMediaTime(); current?.seen = CACurrentMediaTime(); current?.web.wake()
        if let t = current, t.dead { t.dead = false; revive(t) }
        for t in all { t.web.isHidden = t !== current; t.web.still(t !== current || front != nil) }
        mat(); bar.overrideUserInterfaceStyle = i == 1 ? .dark : .unspecified
        if known, let m = current.flatMap({ menu($0) }) { bar.isHidden = !m }   // 作る画面などで隠したまま戻ってこないように
        ground()
        bar.select(i); heads(); setNeedsStatusBarAppearanceUpdate(); if current?.ready == true { tell(soon: true) }
        if let t = current, old !== t { controller.didActivateTab(t, previousActiveTab: old) }; doze()
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { index == 1 && current?.full != false ? .lightContent : .default }
    private func tapped(_ i: Int) {
        origin = nil; if i > 0 { Room.use("\(i)") }
        if i == index, host == i { close(); return }
        guard i == index, let t = current else { if !roots[i].isEmpty { show(i) }; return }
        // 今いるメニューをもう一度押したとき: 奥にいれば最初の画面へ、最初の画面なら上へ戻って読み直す
        if let p = t.web.url?.path, p != t.root, p + "/" != t.root, !(i == 1 && p.hasPrefix("/reels")) {
            t.web.evaluateJavaScript("(()=>{const a=[...document.querySelectorAll('.nf-nav a')].find(a=>a.getAttribute('href')===\(quoted(t.root)));if(a)a.click();return !!a})()") { [weak self] r, _ in if r as? Bool != true { self?.go(t) } }
        } else { refresh(t) }
    }
    /// ショート動画の画面でアカウントなどを開いたら、時計に重ならない位置へ下げる(戻ったら画面いっぱいへ)
    private func fit(_ t: Tab, full: Bool) {
        guard t === tabs[1], t.full != full else { return }
        t.full = full; t.top?.constant = full ? 0 : view.safeAreaInsets.top
        t.web.overrideUserInterfaceStyle = full ? .dark : .unspecified; t.web.backgroundColor = full ? .black : Self.paper
        if t === current { mat(); bar.overrideUserInterfaceStyle = full ? .dark : .unspecified; heads(); setNeedsStatusBarAppearanceUpdate() }
    }
    private func heads() {
        let hide = !(index == 1 && current?.full == true && current?.ready == true && !bar.isHidden)
        if reelHead.isHidden != hide { reelHead.isHidden = hide }
    }
    private func makeHead() {
        let l = UILabel(); l.text = "リール"; l.font = .systemFont(ofSize: 20, weight: .bold); l.textColor = .white
        let b = UIButton(type: .system); b.setImage(Symbols.get("plus", 20, .medium), for: .normal); b.tintColor = .white; b.accessibilityLabel = "作成"
        b.addAction(UIAction { [weak self, weak b] _ in guard let self, let b else { return }; self.ask(at: b.convert(CGPoint(x: b.bounds.midX, y: b.bounds.maxY - 8), to: self.view)) }, for: .touchUpInside)
        for v in [reelHead, l, b] { v.translatesAutoresizingMaskIntoConstraints = false }
        for v in [l, b] as [UIView] { v.layer.shadowOpacity = 0.35; v.layer.shadowRadius = 3; v.layer.shadowOffset = .zero; reelHead.addSubview(v) }
        reelHead.isHidden = true; view.addSubview(reelHead)
        NSLayoutConstraint.activate([reelHead.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), reelHead.heightAnchor.constraint(equalToConstant: 52), reelHead.leadingAnchor.constraint(equalTo: pipe.leadingAnchor), reelHead.trailingAnchor.constraint(equalTo: pipe.trailingAnchor),
            l.centerXAnchor.constraint(equalTo: reelHead.centerXAnchor), l.centerYAnchor.constraint(equalTo: reelHead.centerYAnchor),
            b.centerYAnchor.constraint(equalTo: reelHead.centerYAnchor), b.widthAnchor.constraint(equalToConstant: 44), b.heightAnchor.constraint(equalToConstant: 44)] + Pad.corner(b, reelHead.leadingAnchor, in: view))
    }
    // MARK: 作る(ホーム・リール・プロフィールの「+」。どこで押しても同じメニュー)
    /// その場でメニューを出す。写真を選び終わるまで今の画面のままで、編集に入ったらホーム側の画面へ、終わったら元の画面へ戻る
    private var origin: Int?
    private let spot = Spot()   // メニューを出す場所だけを決める、見えないボタン
    private func makeMenu() -> UIMenu {
        let d = UIDeferredMenuElement.uncached { [weak self] f in f([("投稿", "square.grid.3x3"), ("ストーリーズ", "plus.circle.dashed")].map { n, i in UIAction(title: n, image: UIImage(systemName: i) ?? UIImage(systemName: "plus.circle")) { _ in self?.create(n) } }) }
        return UIMenu(children: [d])
    }
    private func ask(at q: CGPoint) {
        spot.menu = makeMenu(); spot.showsMenuAsPrimaryAction = true; spot.frame = CGRect(x: q.x - 12, y: q.y + 14, width: 24, height: 12)   // 「+」やロゴに重ならないよう、上の段のすぐ下に出す
        if spot.superview == nil { view.addSubview(spot) }; view.bringSubviewToFront(spot); spot.performPrimaryAction()
    }
    private func create(_ name: String) {
        guard let h = tabs[0] else { return }; guard h.ready, h.web.url?.path == "/", host != 0 else { show(0); return }
        origin = index
        let js = "const W=(t)=>new Promise((r)=>setTimeout(r,t)),R={'投稿':/^(投稿|Post)$/,'ストーリーズ':/^(ストーリーズ|Story)$/}[n];const H=document.documentElement;H.dataset.nfMake=1;setTimeout(()=>delete H.dataset.nfMake,3000);document.querySelector('.nf-head a.nf-shift')?.click();for(let i=0;i<40;i++){await W(50);const m=document.querySelector('.nf-menu'),x=m&&[...m.querySelectorAll('span,div')].find((e)=>!e.childElementCount&&R.test(e.textContent.trim()));if(x){x.click();return true}}return false"
        Task { if (try? await h.web.callAsyncJavaScript(js, arguments: ["n": name], contentWorld: .page)) as? Bool != true { origin = nil; show(0) } }
    }
    /// ホーム側の画面が、作る画面に入った・抜けた
    private func moved(_ path: String) {
        guard let o = origin else { return }
        if path.hasPrefix("/create") { if index != 0 { show(0) } } else if path == "/", index == 0 { origin = nil; show(o) }
    }
    private func quoted(_ s: String) -> String { String(data: try! JSONEncoder().encode(s), encoding: .utf8)! }
    // MARK: 重ねて開く画面
    /// アカウントや投稿を重ねて開く。用意ができていなければ false(元の画面の中で開く)
    private func open(_ path: String, from t: Tab) async -> Bool {
        guard t === current, t !== guest, let g = guest, g.ready, t.stale == nil, path.hasPrefix("/"), path.count < 200 else { return false }; g.web.wake()
        let js = "return !dispatchEvent(new CustomEvent('nf-go',{detail:p,cancelable:true}))"
        guard (try? await g.web.callAsyncJavaScript(js, arguments: ["p": path], contentWorld: .page)) as? Bool == true, t === current else { return false }
        host = index; depth = 0; bar.isHidden = false
        quiet(g, false); quiet(t, true)
        slide.open(g.web, over: t.web, in: view, paper: Self.paper) { [weak self] in guard let self, self.current === g else { return }; t.web.isHidden = true; self.mat() }
        bar.overrideUserInterfaceStyle = .unspecified; heads(); setNeedsStatusBarAppearanceUpdate(); tell(soon: true); controller.didActivateTab(g, previousActiveTab: t)
        return true
    }
    private func quiet(_ t: Tab, _ yes: Bool) { t.web.still(yes) }
    private func close() {
        guard let g = guest, let h = host, let r = tabs[h], g === current else { return }
        slide.lift(g.web, over: r.web, in: view, paper: Self.paper); closed(g, r, true)
    }
    private func closed(_ g: Tab, _ r: Tab, _ yes: Bool) {
        if yes { host = nil; depth = 0 }
        slide.settle(g.web, over: r.web, in: view, close: yes) { [weak self] in guard let self else { return }; if yes { g.web.scrollView.setContentOffset(.zero, animated: false) }; self.show(self.index) }
        if yes { mat(); r.web.still(false) }
    }
    @objc private func pulled(_ p: UIPanGestureRecognizer) {
        guard let g = guest, let h = host, let r = tabs[h], g === current else { return }
        let x = max(0, p.translation(in: view).x), w = view.bounds.width
        switch p.state {
        case .began: slide.lift(g.web, over: r.web, in: view, paper: Self.paper)
        case .changed: slide.drag(g.web, r.web, x, w)
        case .ended, .cancelled, .failed: closed(g, r, p.state == .ended && (x > w * 0.4 || p.velocity(in: view).x > 500))
        default: break
        }
    }
    /// iPadの、左の縦のメニューの上から右へ引いたとき。左の余白から引いたときと同じに、重ねて開いた画面なら元の画面へ、そうでなければ前の画面へ戻る(メニューは左の余白の真ん中にあるので、「戻る」のつもりの指が、よくこの上に来る)
    @objc private func hauled(_ p: UIPanGestureRecognizer) { if p.state == .began { over = guest != nil && guest === current && depth == 0 }; if over { pulled(p) } else { turned(p) } }
    private var over = false
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        let rail = g.name == "rail"; guard rail || g.name == "turn" else { return true }; if rail, !bar.tall { return false }
        guard let t = current, rail || t.web === g.view, t.stale == nil else { return false }; if t === guest, depth == 0 { return rail && host != nil }
        guard let b = t.web.backForwardList.backItem?.url.path else { return false }
        func same(_ a: String) -> Bool { a.trimmingCharacters(in: ["/"]) == b.trimmingCharacters(in: ["/"]) }
        while let l = t.past.last, !same(l.path) { t.past.removeLast() }
        return !t.past.isEmpty
    }
    @objc private func turned(_ p: UIPanGestureRecognizer) {
        guard let t = p.view === bar ? current : all.first(where: { $0.web === p.view }), let l = t.past.last else { return }
        let x = max(0, p.translation(in: view).x), w = view.bounds.width
        switch p.state {
        case .began: l.shot.frame = t.web.frame; slide.lift(t.web, over: l.shot, in: view, paper: t.web.backgroundColor ?? Self.paper)
        case .changed: slide.drag(t.web, l.shot, x, w)
        case .ended, .cancelled, .failed:
            let yes = p.state == .ended && (x > w * 0.4 || p.velocity(in: view).x > 500)
            slide.settle(t.web, over: l.shot, in: view, close: yes) { [weak self] in
                guard let self else { return }; guard yes else { l.shot.removeFromSuperview(); return }
                if !t.past.isEmpty { t.past.removeLast() }; self.slide.hold(l.shot, above: t.web, in: self.view); t.web.evaluateJavaScript("dispatchEvent(new Event('nf-back'));0")
            }
        default: break
        }
    }
    private func drop() {
        guard let g = guest else { return }
        if host == index { host = nil; show(index) }; host = nil; if g === guest { shutGuest() }
        if !away { prepare() }
    }
    /// 今の投稿を見せたまま、裏で読み直す
    private func refresh(_ t: Tab, pulled: Bool = false) {
        guard t.stale == nil, t.pull?.busy != true || pulled else { return }; let mark = UIView(); t.stale = mark   // 二重に始めない
        if !pulled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        let s = t.web.scrollView, far = !pulled && s.contentOffset.y > 1
        Task {
            if far {
                if let p = t.pull { guard await p.rise(into: true) else { if t.stale === mark { t.stale = nil }; return } }   // 途中で指が触れたら、読み直さない
                else { s.setContentOffset(.zero, animated: true); try? await Task.sleep(for: .milliseconds(380)) }
            }
            if !pulled { t.pull?.start() }   // 流れて戻ったときは、もう下がっているので何もしない
            guard t.stale === mark else { return }
            var box = mark; if let p = t.pull { box = p.freeze() ?? mark } else if let v = t.web.snapshotView(afterScreenUpdates: false) { t.web.addSubview(v); box = v }
            t.stale = box; t.was = t.ready; t.ready = false; t.turning = true; let since = CACurrentMediaTime()
            // ホームは、まず中身だけを新しくしてみる(ページごと読み直すより、ずっと軽い)。この版で2回続けて届かなければ、次からは試さない
            let v = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "", k = "soft-ig", lost = UserDefaults.standard.string(forKey: k)?.split(separator: " ").map(String.init) ?? [], miss = lost.first == v ? Int(lost.last ?? "") ?? 0 : 0
            if t === tabs[0], t.web.url?.path == "/", miss < 2 {
                let ok = (try? await t.web.callAsyncJavaScript("return await new Promise(r=>{addEventListener('nf-fresh-end',e=>r(!!e.detail),{once:true});dispatchEvent(new Event('nf-fresh'));setTimeout(()=>r(false),10000)})", contentWorld: .page)) as? Bool == true
                Trail.shared.note(String(format: "インスタの読み直し 中身だけ=%@ %.1f秒", ok ? "できた" : "だめ", CACurrentMediaTime() - since))
                UserDefaults.standard.set(ok ? nil : "\(v) \(miss + 1)", forKey: k); guard t.stale === box else { return }; if ok { t.turning = false; t.ready = true; uncover(t); return }
            }
            if t.root == "/reels/" { go(t) } else { t.web.reload() }
            // 電波が悪くて、10秒たっても新しいページが届き始めなければ、あきらめて今の一覧に戻す(前のページはまだ残っていて、そのまま使える)
            try? await Task.sleep(for: .seconds(10)); guard t.stale === box else { return }; if t.turning { remain(t); t.web.stopLoading() }; uncover(t)
        }
    }
    /// 読み直しをあきらめ、前のページのまま続ける
    private func remain(_ t: Tab) { t.turning = false; t.ready = t.was }
    private func uncover(_ t: Tab) {
        if t === tabs[0], hall?.rising == true { return }   // 入口が出きってから外す(出きる前に外すと、後ろのページがちらっと見える)
        t.spin.stopAnimating(); t.spin.plain = true
        guard let b = t.stale else { return }; t.stale = nil; crest(t)
        if let p = t.pull, p.busy { p.finish(b); return }
        UIView.animate(withDuration: 0.25, animations: { b.alpha = 0 }) { _ in b.removeFromSuperview() }
    }
    func settings(_ t: Tab? = nil) { if let t = t ?? current { context.performAction(for: t) } }
    /// ホームの上の段(ロゴ)を出す・引っ込める。引っ込めるのは、ページの用意ができていて「ここには段がない」と言うときだけ。
    /// 読み直したあとや、落ちて開き直しているあいだは、新しいページの組み立てが済むまで「まだ無い」と届く。前はそれで引っ込めていて、ロゴが消え、ページが元から持っている段が見えていた(試験 #128)
    private var topped = false
    private func crest(_ t: Tab) { guard t === tabs[0], topped || (t.ready && t.stale == nil), crown.isHidden == topped else { return }; crown.isHidden = !topped }
    /// 画面から届く、メニューの有無・プロフィールの場所・未読の印
    private func heard(_ d: [String: Any], _ t: Tab) {
        let nav = d["nav"] as? Bool == true; defer { crest(t) }
        if let me = d["me"] as? String, me.range(of: #"^/[\w.]+/$"#, options: .regularExpression) != nil {
            let was = roots[4]; roots[4] = me; if nav { Accounts.seen("ig", whose, name: "@" + me.trimmingCharacters(in: ["/"])) }
            // 自分の名前が替わった: インスタの中の「アカウントを切り替え」で、別のアカウントになった。前のアカウントで開いた画面を残さない
            if nav, !was.isEmpty, was != me, swapped() {
                if t !== tabs[0] { entered(); return }
                Trail.shared.note("インスタの名前が替わった"); LastScreen.clear(side: "ig", id: whose); for i in 1..<5 where i != index { shut(i) }; if host == nil { shutGuest() }
            }
        }
        // still: ページを組み立てている途中。下のメニューは、今出ているなら出したままにする。窓を開いた(over)のなら、もう触れているので、組み立ては済んでいる
        let over = d["over"] as? Bool == true, left = t.over && !over; t.over = over
        let has = d[bar.tall ? "side" : "bar"] as? Bool == true, still = d["ready"] as? Bool != true && (!t.ready || t.stale != nil) && !over
        if has || !still { t.menu = d["bar"] as? Bool == true; t.beside = d["side"] as? Bool == true }
        if t === current { if nav { known = true }; let on = known && has, hide = still ? bar.isHidden && !(on && (t.stale != nil || left)) : !on; if bar.isHidden != hide { UIView.transition(with: bar, duration: 0.18, options: .transitionCrossDissolve) { self.bar.isHidden = hide } } }
        if t === tabs[0], let l = d["laps"] as? [Double] { laps = l }
        // door: ログインや本人確認の画面。out: そのうち、ログイン前の最初のページ。
        // pop: ログインしたまま、今の画面の上に開いた、別のアカウントのログインの窓。済めば、ページが新しく開くか、自分の名前が替わる(上)ので、ここでは何もしない。前は、窓の中の「表示」を押したり、確認コードの段へ進んだりしただけで「済んだ」とまちがえ、ログインの途中のページごと開き直していた(2026-12-30の「パスワード入力して表示したら、再起動が起こる」)
        let pop = d["pop"] as? Bool == true, door = d["gate"] as? Bool == true && !pop, out = door && d["out"] as? Bool == true, path = t.web.url?.path ?? ""
        if t === tabs[0] {
            if door { LastScreen.clear(side: "ig", id: whose); known = false; gate = true; if t === current { bar.isHidden = true }; greet(out && d["known"] as? Bool != true ? .door : .row); uncover(t) }
            else if nav, gate, !pop {   // ログインできたら、前のログインで開いた画面を閉じて、用意を始める
                gate = false; for i in 1..<5 where i != index { shut(i) }; if host == nil { shutGuest() }
                if t.ready { onReady?(); onReady = nil; prepare() }
            }
        } else if door { t.gated = true }
        else if t.gated, nav, !pop { t.gated = false; if t.web.backForwardList.forwardList.isEmpty, t.fresh || t.doorAt != path { entered(); return } }   // 先へ進んで終わったときだけ。左端から引いて戻ってきただけのときと、同じページの上の窓が閉じただけのときは、何も変わっていない
        if t === tabs[0], !door, d["ready"] as? Bool == true || d["head"] as? Bool == true { greet(.off) }
        t.sign = door && !nav && (out || d["login"] as? Bool == true || path.hasPrefix("/accounts/login") || path.hasPrefix("/accounts/emailsignup")); if t === current { ground() }
        if t === tabs[0] { topped = d["head"] as? Bool == true; if topped { crown.hasHeart = d["heart"] as? Bool == true; crown.news = d["news"] as? Bool == true } }
        if let f = d["reels"] as? Bool { fit(t, full: f) }; defer { heads() }
        if nav { bar.unread = d["unread"] as? Bool == true }
        if let s = d["img"] as? String, s != avatarURL, let u = URL(string: s), u.scheme == "https", TextReader.allowed(u) {
            avatarURL = s; let id = whose
            Task {
                guard let (data, _) = try? await URLSession(configuration: .ephemeral).data(from: u), id == self.whose, let img = await Accounts.round(data, 26, "ig", id), id == self.whose else { return }
                bar.avatar = img
            }
        }
        guard d["ready"] as? Bool == true, !t.ready, !t.turning else { return }
        t.ready = true; uncover(t); if t === current { tell() }; if !t.told { t.told = true; if t !== tabs[0] { Trail.shared.note(String(format: "インスタの%@が出るまで%.1f秒 空き%dMB", label(t), CACurrentMediaTime() - t.born, Room.free)) } }
        #if DEBUG
        mark(t === guest ? "重ねる画面" : "表示\(tabs.firstIndex { $0 === t } ?? -1)")
        #endif
        // ホームが出たら、ショート動画・検索・プロフィールを裏で先に開いておく
        if t === tabs[0], nav { if onReady != nil { timed() }; onReady?(); onReady = nil; prepare() }
    }
    /// 速さの記録(このiPhoneの中だけ)。画面が出るまでの秒数と、その内訳
    private var laps: [Double] = []
    private func timed() {
        Trail.shared.note(String(format: "インスタが出るまで%.1f秒%@ ロックダウン%@", CACurrentMediaTime() - Trail.start, Trail.laps(laps, since: Trail.start), conf.defaultWebpagePreferences.isLockdownModeEnabled ? "あり" : "なし"))
    }
    /// 足りない画面を、1つずつ間を空けて裏で開く。メモリが足りないと言われたあとは、よく使う2つだけにする
    private func prepare() {
        // ログインする前や、アカウントを替えたあとは開かない(前のアカウントで始めた続きが、新しい場所でショートを開き、同じ名前が2つ並んだ。試験 #46)
        let mine = whose; guard known, preparing != mine else { return }; preparing = mine
        Task {
            defer { if preparing == mine { preparing = nil } }
            for i in order() {
                if i == 5 ? guest != nil : tabs[i] != nil { continue }
                var calm = 0; while calm < (Room.small ? 3 : 1) { try? await Task.sleep(for: .seconds(1)); calm = rolling || hold || Room.finger || !Room.still() ? 0 : calm + 1 }   // 送っている最中に画面を作ると引っかかる。指が止まって、少したってから始める
                guard whose == mine, known, UIApplication.shared.applicationState == .active, !away, !Room.tired else { return }
                // 1つできあがってから、次を始める。まとめて開くと、いま見ている画面まで遅くなり、メモリも足りなくなる(隣のSNSの用意とも、重ならないようにする)
                await Room.turn {
                    await Room.calm(); guard whose == mine, known, UIApplication.shared.applicationState == .active, !away, Room.spare(), !roots[min(i, 4)].isEmpty, i == 5 ? guest == nil : tabs[i] == nil else { return }
                    make(i); guard let t = i == 5 ? guest : tabs[i] else { return }
                    for _ in 0..<(Room.small ? 80 : 40) where !away && !t.ready && t.web.superview != nil { try? await Task.sleep(for: .milliseconds(250)) }
                    // メモリの少ないiPhoneでは、できあがったら、すぐ休ませる(押したときに起こす)。起きたままだと、隠れていても動き続ける
                    if Room.small { try? await Task.sleep(for: .seconds(i == 1 ? 3 : 1.5)); _ = await Room.quiet(); if t !== current, host.map({ tabs[$0] !== t }) ?? true { rest(t) } }
                }
            }
            doze()
        }
    }
    /// 先に開いておく画面。ショートと、重ねる画面のほかは、この3日で開いたものだけ(メモリの少ないiPhoneでは、重ねる画面と、この3日に使ったショートだけ)。使わない画面が裏で動いていると、全体が遅くなる
    private func order() -> [Int] {
        if Room.small { return !lean && Room.lately("1") ? [1, 5] : [5] }
        return lean ? [1, 5] : [1, 5] + [2, 3, 4].filter { Room.lately("\($0)") }.sorted { Room.when("\($0)") > Room.when("\($1)") }
    }
    private func shut(_ i: Int) {
        guard let t = tabs[i] else { return }
        t.watch = nil; controller.didCloseTab(t); t.stale?.removeFromSuperview(); t.web.removeFromSuperview(); tabs[i] = nil
    }
    private func shutGuest() { guard let g = guest else { return }; g.watch = nil; controller.didCloseTab(g); g.web.removeFromSuperview(); guest = nil }
    // メモリが足りないときは、見ていない画面から閉じる
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning(); Room.short(); lean = true; for t in all { t.past = [] }; slim(hard: true)
    }

    // MARK: 画面の移動
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url else { return .cancel }
        guard let frame = a.targetFrame else { return .allow }   // 新しい画面は createWebViewWith で受ける
        if !frame.isMainFrame || ["about", "blob", "data"].contains(u.scheme) { return .allow }
        return open(u) ? .allow : .cancel
    }
    /// アプリ内で開くなら true。それ以外のWebページはSafariで開き、ほかのアプリを起動するリンクは無視する
    private func open(_ u: URL) -> Bool {
        guard u.scheme == "https" || u.scheme == "http", let h = u.host else { return false }
        if u.scheme == "https", Self.inside.contains(where: { h == $0 || h.hasSuffix("." + $0) }) { return true }
        UIApplication.shared.open(u); return false
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url, open(u) { w.load(a.request) }
        return nil
    }
    /// 操作中の画面だと伝える。これがないと、触るまで動画が再生されない。
    /// 伝えると、iPhoneがキーボードの用意をして、画面を描く係が0.1〜0.2秒止まる。前は読み直しの途中や、メニューを押した瞬間に伝えていて、そこで引っかかっていた(試験 #173 で、インスタの読み直し中に0.21秒)。
    /// もう伝えてあれば何もしない。まだなら、画面が止まるのを待ってから伝える。soon は、押した印が動き始めるのだけを待つとき(滑る動きは iPhone の別の所が描くので、もう引っかからない)
    private func tell(soon: Bool = false) {
        telling += 1; let n = telling; Task { [weak self] in
            if soon { try? await Task.sleep(for: .milliseconds(60)); for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(100)) } } else if !(await Room.quiet(60)) { return }
            guard let self, n == self.telling, let w = self.current?.web, w.window != nil, !w.isHidden, !self.view.isHidden, self.presentedViewController == nil, UIApplication.shared.applicationState == .active, !w.scrollView.subviews.contains(where: \.isFirstResponder) else { return }; w.becomeFirstResponder()
        }
    }
    // 最初に開くときは、ページが届くのを待つあいだに伝える(キーボードの用意は、起動して1回目がいちばん長い。届いてからだと、見え始めた画面が止まる)
    func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { if let t = current, t.web === w, !t.ready, !t.turning { tell(soon: true) } }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) {
        guard let t = all.first(where: { $0.web === w }) else { return }; t.turning = false; t.fresh = true; let out = w.url?.host.map { $0 != Self.home.host } ?? false
        if t === tabs[0], gate, !out, w.url?.path == "/", hall?.face == .row { t.ready = false; t.spin.plain = true; t.spin.startAnimating(); w.bringSubviewToFront(crown) }   // ログインが済んで、ホームを開き始めた。組み立ての途中を見せない
        guard out || t.away else { return }
        // アカウントセンターなど、インスタの本体ではないページからは、メニューの知らせが届かない。下のボタンがメニューに隠れないように、ページのほうを短くする
        t.away = out; if out { t.menu = !t.gated; t.ready = true; uncover(t); t.beside = t.menu; if t === tabs[0] { topped = false; crest(t) }; if t === current, known { bar.isHidden = t.gated } }; ground()
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { 
        if w === current?.web { tell() } else { w.still(true) }
        guard let t = tabs.compactMap({ $0 }).first(where: { $0.web === w }) else { return }
        Task { [weak t] in for _ in 0..<20 where t?.ready == false { try? await Task.sleep(for: .milliseconds(500)) }; t?.spin.stopAnimating() }   // ふだんは中身が出たときに止める。画面を閉じたら、ここで持ち続けない(持っていると、閉じたはずのページが10秒も動き続ける)
        controller.didChangeTabProperties([.URL, .title, .loading], for: t)
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { if let t = all.first(where: { $0.web === w }), t.stale != nil { uncover(t) } }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let e = e as NSError; if e.code == NSURLErrorCancelled || e.domain == "WebKitErrorDomain" { return }
        if let t = all.first(where: { $0.web === w }) { if t.turning { remain(t) }; uncover(t); if t === tabs[0] { hall?.rest() }; if t !== current { return } }
        let a = UIAlertController(title: "開けませんでした", message: e.localizedDescription, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "もう一度", style: .default) { _ in w.load(URLRequest(url: w.url ?? Self.home)) }); present(a, animated: true)
    }
    // メモリ不足で画面が止められたとき、真っ白のままにしない
    // 見ている画面だけ読み直し、ほかは次に見るときまで待つ(一斉に読み直すと、見ている画面まで遅くなる)
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        let o = all.first { $0.web === w }; Trail.shared.note("インスタのページが落ちた \(o.map(label) ?? "閉じた")\(o === current && !away ? "" : "(裏)") 空き\(Room.free)MB"); Room.fell()
        guard let t = o else { return }; t.ready = false
        if t === guest { drop() } else if t === current { if away { t.dead = true } else { revive(t) } } else if t === tabs[0] || host.map({ tabs[$0] === t }) == true { t.dead = true } else if let i = tabs.firstIndex(where: { $0 === t }) { shut(i) }
    }
    /// 落ちたページを開き直す。ホームは、起動したときと同じに、前回の画面を出しておく(XとYouTubeも同じ)。写しがないときは輪を出し、ロゴの段はその手前に残す(本物のアプリと同じように、上の段と下のメニューは消えない)
    private func revive(_ t: Tab) {
        if t === tabs[0], t.stale == nil, t.web.url?.path == "/", let v = shade() { veil(t, v) } else { t.spin.startAnimating(); if t === tabs[0] { t.web.bringSubviewToFront(crown) } }; t.web.reload()
    }
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo) async { _ = await ask(m, cancel: false) }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo) async -> Bool { await ask(m, cancel: true) }
    private func ask(_ m: String, cancel: Bool) async -> Bool {
        await withCheckedContinuation { r in
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
            if cancel { a.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { _ in r.resume(returning: false) }) }
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in r.resume(returning: true) }); present(a, animated: true)
        }
    }

    // MARK: 画面とのつなぎ。受けるのはインスタの画面からだけ
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) async -> (Any?, String?) {
        if m.name == "nfsite" {   // YouTube・Xからは、上の段の様子だけを受ける
            if m.frameInfo.isMainFrame, ["m.youtube.com", "www.youtube.com", "x.com"].contains(m.frameInfo.securityOrigin.host), let d = m.body as? [String: Any], let t = beside.first(where: { $0.web === m.webView }) { hears[ObjectIdentifier(t)]?(d) }
            return (nil, nil)
        }
        if m.name == "nfwords" { guard m.frameInfo.isMainFrame, ["m.youtube.com", "www.youtube.com"].contains(m.frameInfo.securityOrigin.host) else { return (nil, "対象外です") }; return (await Words.shared.answer(m.body), nil) }   // 題名とコメントの和訳(App/Words.swift)
        if m.name == "nfside" { if m.frameInfo.isMainFrame, let w = m.body as? Int { Sweep.now?.told(w) }; return (nil, nil) }   // 指の下の部品が、自分で横の動きを使う(App/Sweep.swift)
        if m.name == "nfrule" {   // フィルターの設定の印(設定そのものではなく、変わったことが分かるだけの短い文字)。変わったら、前の設定で撮った写しを捨てる
            if m.frameInfo.isMainFrame, ["www.instagram.com", "m.youtube.com", "www.youtube.com", "x.com"].contains(m.frameInfo.securityOrigin.host), let s = m.body as? String, !s.isEmpty, LastScreen.rule(s, "shotRule") { onRule?() }
            return (nil, nil)
        }
        guard m.frameInfo.isMainFrame, m.frameInfo.securityOrigin.host == "www.instagram.com" else { return (nil, "対象外です") }
        guard let t = all.first(where: { $0.web === m.webView }) else { return (nil, nil) }
        switch m.name {
        case "nfhome": refresh(t); return (nil, nil)
        case "nfplus": if t === current, let q = m.body as? [Double], q.count == 2 { ask(at: t.web.convert(CGPoint(x: q[0] * zoom, y: q[1] * zoom), to: view)) }; return (nil, nil)
        case "nfpop": settings(); return (nil, nil)
        case "nfopen": return (await open(m.body as? String ?? "", from: t), nil)
        case "nfdepth":
            guard t === guest, let n = m.body as? Int else { return (nil, nil) }
            if n < 0 { if host == index { close() } } else { depth = n }
            return (nil, nil)
        case "nfslide":
            guard let d = m.body as? [String: Any] else { return (nil, nil) }
            if d["done"] as? Bool == true { slide.show(); return (nil, nil) }
            let full = d["reels"] as? Bool == true
            if t === current, t.stale == nil { slide.run(t.web, in: view, below: bar, paper: Self.paper, back: d["back"] as? Bool == true, kind: d["kind"] as? String ?? "push") { fit(t, full: full) }
                if d["back"] as? Bool == true { if !t.past.isEmpty { t.past.removeLast() } } else if let s = slide.shot, let f = d["from"] as? String { t.past.append((f, s)); if t.past.count > 6 { t.past.removeFirst() } }
            } else { fit(t, full: full) }
            return (nil, nil)
        case "nfpick":
            do { return (try await photos.pick(on: self)?.base64EncodedString(), nil) }
            catch { _ = await ask("写真を開けませんでした\n\(error.localizedDescription)", cancel: false); return (nil, nil) }
        case "nffail":
            guard let d = m.body as? [String: Any], let step = d["step"] as? String else { return (nil, nil) }
            let code = d["status"] as? Int ?? 0, why = d["message"] as? String ?? ""
            Task { for _ in 0..<20 where presentedViewController != nil { try? await Task.sleep(for: .milliseconds(200)) } // 写真を選ぶ画面が閉じるのを待つ
                _ = await ask("投稿できませんでした(\(step))\n" + (why.isEmpty ? "" : (code < 0 ? why : "インスタの返事: \(why)\n")) + (code < 0 ? "" : code == 0 ? "通信がつながりませんでした" : "番号: \(code)"), cancel: false) }
            return (nil, nil)
        case "nflike": UIImpactFeedbackGenerator(style: .light).impactOccurred(); return (nil, nil)
        case "nfnav": if let d = m.body as? [String: Any] { heard(d, t) }; return (nil, nil)
        default: break
        }
        guard let s = m.body as? String, s.count < 8_000_000, let u = URL(string: s) else { return (nil, "頼みの形が違います") }
        // half: 縦書きをまだ見ていない(用意が間に合わない・時間切れ)。ページのほうは、「問題なし」とは言い切らない
        do { let l = try await TextReader.shared.read(u); return (["text": l.filter { ($0["confidence"] as? Double ?? 0) >= 0.3 }.compactMap { $0["text"] as? String }.joined(separator: " "), "half": await TextReader.shared.half(u)] as [String: Any], nil) }
        catch { return (nil, error.localizedDescription) }
    }

    // MARK: 拡張機能とのつなぎ
    func tabs(for c: WKWebExtensionContext) -> [any WKWebExtensionTab] { all + beside }
    func activeTab(for c: WKWebExtensionContext) -> (any WKWebExtensionTab)? { front ?? current }
    func webExtensionController(_ c: WKWebExtensionController, openWindowsFor x: WKWebExtensionContext) -> [any WKWebExtensionWindow] { [self] }
    func webExtensionController(_ c: WKWebExtensionController, focusedWindowFor x: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { self }
    func webExtensionController(_ c: WKWebExtensionController, presentActionPopup a: WKWebExtension.Action, for x: WKWebExtensionContext) async throws {
        guard let p = a.popupViewController else { return }
        #if DEBUG
        debugPopup = a.popupWebView
        #endif
        if Pad.on { present(Pad.framed(p), animated: true); return }
        p.modalPresentationStyle = .pageSheet; p.sheetPresentationController?.detents = [.medium(), .large()]; p.sheetPresentationController?.prefersGrabberVisible = true
        present(p, animated: true)
    }
    func webExtensionController(_ c: WKWebExtensionController, sendMessage m: Any, toApplicationWithIdentifier id: String?, for x: WKWebExtensionContext) async throws -> Any? {
        guard let m = m as? [String: Any], m["type"] as? String == "ocr", let s = m["url"] as? String, let u = URL(string: s) else { return ["error": "頼みの形が違います"] }
        do { let l = try await TextReader.shared.read(u); return ["lines": l, "half": await TextReader.shared.half(u), "soon": await TextReader.shared.soon(u)] } catch { return ["error": error.localizedDescription] }
    }
}

/// 指には反応しないボタン(下の画面の操作を邪魔しない)
final class Spot: UIButton { override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { false } }
