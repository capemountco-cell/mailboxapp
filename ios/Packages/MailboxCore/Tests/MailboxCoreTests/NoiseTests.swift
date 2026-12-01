import XCTest
@testable import MailboxCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Built from a real inbox screenshot: of all these, only the bank alert matters.
final class NoiseTests: XCTestCase {
    let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")

    static let bulk = "List-Unsubscribe: <https://list.example/u/123>, <mailto:unsub@list.example?subject=stop>\nList-Unsubscribe-Post: List-Unsubscribe=One-Click\nAuthentication-Results: mx.google.com; dkim=pass; spf=pass; dmarc=pass"

    static let screenshot: [(from: String, subject: String, body: String, headers: String)] = [
        ("Pinterest <recommendations@inspire.pinterest.com>", "Summer Vacation Outfits", "Black Bodysuit Outfit with White", bulk),
        ("Chuckles Inbox Collective <hello@chuckles.email>", "Why Is the Whiteboard So Easy to Talk To?", "A whiteboard with great listening skills.", bulk),
        ("Coop Sleep Goods <deals@coopsleepgoods.com>", "Damn good deals end soon", "Up to 60% off + free gift", bulk),
        ("quip <team@getquip.com>", "A note from the quip team", "Reflecting on 2026 and the year ahead", bulk),
        ("Bombshell Sportswear <hello@bombshellsportswear.com>", "The Final Flex: Up to 60% OFF", "Your favorites are going FAST. Grab yours", bulk),
        ("Inspiration Daily <daily@inspirationdaily.com>", "Nicholas, Your Inspirational Quote", "Parks argues courage follows", bulk),
        ("A Moment of Grace <grace@amomentofgrace.org>", "Faith in Action: Daily Contentment", "Today's shared theme is daily contentment", bulk),
        ("Gretta's Fun Daily Words <gretta@funwords.com>", "Old French Handed English a SHARP Surprise", "Its family tree includes daggers, needles", bulk),
        ("Chef Antonio – Cuisine of the World <chef@cuisineoftheworld.com>", "Easy Cajun Mac & Cheese Has Smoky Appeal", "Creamy, smoky, bubbly, and scraped clean", bulk),
        ("Your Pocket - Breaking News <news@yourpocket.com>", "BREAKING: Amazon Returns Settlement", "If a refund never came, came late, or came short", bulk),
        ("Day News <news@daynews.com>", "International Jaguar Day", "The jaguar once roamed from Arizona to Argentina", bulk),
        ("Business Insider <newsletter@businessinsider.com>", "Shop Cyber Monday early: 80% off", "Our best sale of the year. View in browser", bulk),
        ("Area Jobs <alerts@areajobs.com>", "We Found Jobs Near You", "Your personalized job matches are waiting", bulk),
        ("WIRED Daily <newsletters@wired.com>", "The global crackdown on Meta smart glasses", "PLUS: The Black Friday deals continue!", bulk),
        ("Steve Russolillo | BI Today <today@businessinsider.com>", "Today: Silicon Valley's honeypot hysteria", "Plus: Meta's data centers, and squishies", bulk),
        ("My Digital Dive <dive@mydigitaldive.com>", "RECALL: 810K Hondas and Acuras over fuel pumps", "Civic, Accord, CR-V owners: check now.", bulk),
        ("American Idioms <idioms@americanidioms.com>", "Fly Off the Handle", "Picture an ax head sailing loose mid-swing", bulk),
        ("Your Weather News <forecast@yourweathernews.com>", "New York Daily Forecast | November 29", "WHAT SHOULD I WEAR TODAY?", bulk),
        ("Fiscal.ai <hello@fiscal.ai>", "Fallen Angel or Falling Knife?", "Uber, Netflix, Adyen, & Booking. Four market leaders", bulk),
        ("The Queue Review Family <family@thequeuereview.com>", "Rose Byrne Comes Home to a COLD Welcome", "Brendan Gleeson anchors a Georgia family drama", bulk),
        ("This Day in History <history@thisdayinhistory.com>", "Pong Launched. A Chimp Went to Space.", "Plus: a chimp's orbit around Earth & the arcade", bulk),
        ("Happy News <happy@happynews.com>", "One Tiny Daily Snack Linked To A 20% Lower Risk", "Happy News From Around the World", bulk),
        ("Daily Blessing <blessing@dailyblessing.com>", "I keep wanting to hold on to this week", "It travels well, if you let it.", bulk),
        ("StockX <news@stockx.com>", "Last Call for Black Friday", "Deals end tonight", bulk),
    ]

    static let mercury = ("Mercury <notifications@mercury.com>", "Transaction declined due to card network issue",
                          "Hi Nicholas, Your recent transaction at a merchant was declined.",
                          "Authentication-Results: mx.google.com; dkim=pass header.d=mercury.com; spf=pass; dmarc=pass")

    func build(_ e: (from: String, subject: String, body: String, headers: String), uid: UInt32, filter: SpamFilter = SpamFilter()) -> MailMessage {
        let raw = Samples.message(from: e.from, subject: e.subject, body: e.body, extraHeaders: e.headers)
        let (h, b) = MIMEParser.split(raw)
        let fetched = FetchedMessage(uid: uid, flags: [], internalDate: nil, size: raw.count,
                                     header: Data((h + "\n\n").utf8), partialText: Data(b.utf8))
        return MessageBuilder.build(fetched: fetched, account: account, serverMailbox: "INBOX", folder: .inbox, filter: filter)
    }

    func testOnlyTheBankAlertReachesTheInbox() {
        var all = Self.screenshot.enumerated().map { build($0.element, uid: UInt32($0.offset + 1)) }
        all.append(build(Self.mercury, uid: 999))
        let inbox = all.filter { $0.folder == .inbox }
        XCTAssertEqual(inbox.map(\.from.displayName), ["Mercury"], "Inbox should hold only Mercury, got \(inbox.map(\.subject))")
        XCTAssertEqual(inbox.first?.category, .alert)
        // Everything else is out of the Inbox: newsletters in their own place, sales and notices in Noise.
        let quiet = all.filter { $0.folder == .noise || $0.folder == .newsletters }
        XCTAssertEqual(quiet.count, Self.screenshot.count)
        XCTAssertTrue(quiet.allSatisfy { $0.unsubscribe?.oneClick == true })
        let newsletters = Set(all.filter { $0.folder == .newsletters }.map(\.from.displayName))
        let noise = Set(all.filter { $0.folder == .noise }.map(\.from.displayName))
        for name in ["Gretta's Fun Daily Words", "American Idioms", "This Day in History", "WIRED Daily", "Inspiration Daily"] {
            XCTAssertTrue(newsletters.contains(name), "\(name) is a newsletter; Newsletters had \(newsletters.sorted())")
        }
        for name in ["Coop Sleep Goods", "Bombshell Sportswear", "StockX", "Pinterest", "Area Jobs", "Business Insider"] {
            XCTAssertTrue(noise.contains(name), "\(name) is a promotion; Noise had \(noise.sorted())")
        }
        let summary = InboxSummary.make(from: all)
        XCTAssertEqual(summary.headline, "1 email needs you")
    }

    func testFakeBankAlertIsNotTrusted() {
        let fake = ("Mercury Support <alerts@mercury-secure-login.top>", "Transaction declined — verify your account",
                    "Click here to verify your account now.",
                    "Authentication-Results: mx.google.com; dkim=fail; spf=fail; dmarc=fail")
        let m = build(fake, uid: 5)
        XCTAssertEqual(m.folder, .spam)
    }

    func testNewsletterMentioningAlertWordsStaysOutOfTheInbox() {
        let n = ("Tech Weekly <news@techweekly.com>", "This week: AI and the job market",
                 "An interview with a fraud alert researcher and tips for your verification code safety", Self.bulk)
        XCTAssertEqual(build(n, uid: 6).folder, .newsletters)
    }

    func testRealPersonIsScreenedAndContactsGoStraightIn() {
        let person = ("Sam Lee <sam.lee@gmail.com>", "Dinner Friday?", "Are you free Friday night?", "Authentication-Results: mx; dkim=pass")
        let first = build(person, uid: 7)
        XCTAssertEqual(first.folder, .inbox)
        var lists = SenderLists()
        lists.contacts.insert("sam.lee@gmail.com")
        let known = build(person, uid: 8, filter: SpamFilter(lists: lists))
        XCTAssertEqual(known.category, .important)
        XCTAssertFalse(known.isNewSender)
        let stranger = ("Pat Kim <pat@kimdesign.co>", "Hello", "Nice to meet you at the event.", "")
        XCTAssertTrue(build(stranger, uid: 9).isNewSender)
    }

    func testSenderRulesAlwaysWin() {
        var lists = SenderLists()
        lists.set(.inbox, for: "today@businessinsider.com")
        lists.set(.noise, for: "sam.lee@gmail.com")
        let f = SpamFilter(lists: lists)
        XCTAssertEqual(build(Self.screenshot[14], uid: 10, filter: f).folder, .inbox)
        let person = ("Sam Lee <sam.lee@gmail.com>", "Dinner Friday?", "Are you free?", "")
        XCTAssertEqual(build(person, uid: 11, filter: f).folder, .noise)
        lists.set(.block, for: "sam.lee@gmail.com")
        XCTAssertEqual(build(person, uid: 12, filter: SpamFilter(lists: lists)).folder, .spam)
        XCTAssertEqual(lists.rule(for: "SAM.LEE@gmail.com"), .block)
        XCTAssertFalse(lists.noiseSenders.contains("sam.lee@gmail.com"))
    }

    func testUnsubscribeParsing() {
        let i = UnsubscribeInfo.parse("<mailto:leave@x.com?subject=remove>, <https://x.com/u?id=1>", post: "List-Unsubscribe=One-Click")
        XCTAssertEqual(i?.mailto, "leave@x.com?subject=remove")
        XCTAssertEqual(i?.web?.host, "x.com")
        XCTAssertEqual(i?.oneClick, true)
        XCTAssertEqual(UnsubscribeInfo.parse("<mailto:a@b.com>", post: nil)?.oneClick, false)
        XCTAssertNil(UnsubscribeInfo.parse(nil, post: nil))
    }

    func testOneClickUnsubscribePostsCorrectly() async {
        let engine = MailEngine { _ in FakeIMAPServer().transport() }
        let info = UnsubscribeInfo(web: URL(string: "https://list.example/u/1")!, oneClick: true)
        let outcome = await engine.unsubscribe(info, account: account, password: "x", roles: MailboxRoles(), post: { req in
            XCTAssertEqual(req.httpMethod, "POST")
            XCTAssertEqual(String(data: req.httpBody ?? Data(), encoding: .utf8), "List-Unsubscribe=One-Click")
            return (Data(), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        XCTAssertEqual(outcome, .done)
        let pageOnly = await engine.unsubscribe(UnsubscribeInfo(web: URL(string: "https://x.com/prefs")!), account: account,
                                                password: "x", roles: MailboxRoles())
        XCTAssertEqual(pageOnly, .openPage(URL(string: "https://x.com/prefs")!))
    }

    func testOldSavedListsStillLoad() throws {
        let old = #"{"allowedSenders":["a@b.com"],"blockedSenders":[],"allowedDomains":[],"blockedDomains":[],"contacts":[]}"#
        let lists = try JSONDecoder().decode(SenderLists.self, from: Data(old.utf8))
        XCTAssertTrue(lists.allowedSenders.contains("a@b.com"))
        XCTAssertTrue(lists.noiseSenders.isEmpty)
    }
}

final class NotificationPlannerTests: XCTestCase {
    func msg(_ id: String, _ cat: MailCategory, folder: MailFolder = .inbox, minutesAgo: Double, read: Bool = false) -> MailMessage {
        MailMessage(id: id, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "", from: EmailAddress(address: "x@y.com"),
                    subject: id, date: Date(timeIntervalSince1970: 1_000_000 - minutesAgo * 60), snippet: "", isRead: read,
                    folder: folder, category: cat)
    }

    func testOnlyNewImportantAndAlertsNotify() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let lastSync = now.addingTimeInterval(-10 * 60)
        let all = [
            msg("bank", .alert, minutesAgo: 2),
            msg("friend", .important, minutesAgo: 5),
            msg("news", .newsletter, folder: .noise, minutesAgo: 1),
            msg("people", .everyday, minutesAgo: 1),
            msg("old", .important, minutesAgo: 600),
            msg("seen", .important, minutesAgo: 3, read: true),
            msg("done", .alert, minutesAgo: 4),
        ]
        let picked = NotificationPlanner.worthNotifying(all, alreadyNotified: ["done"], previousSync: lastSync, now: now)
        XCTAssertEqual(picked.map(\.id), ["bank", "friend"])
        XCTAssertTrue(NotificationPlanner.worthNotifying(all, alreadyNotified: [], previousSync: nil, now: now).isEmpty)
        XCTAssertEqual(NotificationPlanner.badge(for: all), 4)
    }
}

final class NewsletterSplitTests: XCTestCase {
    private func mail(_ from: String, _ subject: String, folder: MailFolder = .noise) -> MailMessage {
        MailMessage(id: UUID().uuidString, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "<x>",
                    from: EmailAddress(address: from), subject: subject, date: Date(), snippet: "",
                    folder: folder, category: .newsletter)
    }

    func testOlderNoiseIsSplitOnce() {
        var all = [mail("gretta@funwords.com", "Old French handed English a sharp surprise"),
                   mail("deals@coop.com", "Up to 60% off + free gift"),
                   mail("kept@brand.com", "A letter", folder: .noise)]
        var lists = SenderLists()
        lists.set(.noise, for: "kept@brand.com")
        Categorizer.splitNewsletters(&all, lists: lists)
        XCTAssertEqual(all[0].folder, .newsletters)
        XCTAssertEqual(all[1].folder, .noise)
        XCTAssertEqual(all[1].category, .promotion)
        XCTAssertEqual(all[2].folder, .noise, "a sender you sent to Noise yourself stays there")
    }
}
