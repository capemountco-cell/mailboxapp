import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MailboxCore

final class BillingTests: XCTestCase {
    private func client(_ reply: [String: Any], status: Int = 200, seen: (@Sendable ([String: Any]) -> Void)? = nil) -> BillingClient {
        let data = try! JSONSerialization.data(withJSONObject: reply)
        return BillingClient(perform: { request in
            if let body = request.httpBody, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                seen?(json)
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Mailbox-Client"), "1")
            let r = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (data, r)
        })
    }

    func testCheckoutReturnsPageAndSession() async {
        let c = client(["ok": true, "url": "https://checkout.stripe.com/c/pay/cs_test_1", "session": "cs_test_1"],
                       seen: { body in
                           XCTAssertEqual(body["task"] as? String, "checkout")
                           XCTAssertEqual(body["plan"] as? String, "yearly")
                       })
        let made = await c.checkout(.yearly, email: "a@b.co")
        XCTAssertEqual(made?.session, "cs_test_1")
        XCTAssertEqual(made?.url.host, "checkout.stripe.com")
    }

    func testStatusParsesActivePremium() async {
        let c = client(["ok": true, "premium": true, "plan": "lifetime", "customer": "cus_1", "state": "active"])
        let e = await c.status(session: "cs_1")
        XCTAssertEqual(e, Entitlement(premium: true, plan: .lifetime, customer: "cus_1", state: .active))
    }

    func testPendingAndFailuresAreNotPremium() async {
        let pending = await client(["ok": true, "premium": false, "plan": NSNull(), "customer": NSNull(), "state": "pending"])
            .status(session: "cs_1")
        XCTAssertEqual(pending?.premium, false)
        XCTAssertEqual(pending?.state, .pending)
        let notConfigured = await client(["ok": false, "error": "not_configured"]).status(customer: "cus_1")
        XCTAssertNil(notConfigured)
        let serverError = await client(["ok": true], status: 500).restore(email: "a@b.co")
        XCTAssertNil(serverError)
    }

    func testPlansHaveTrialsExceptLifetime() {
        XCTAssertTrue(PremiumPlan.monthly.hasTrial)
        XCTAssertTrue(PremiumPlan.yearly.hasTrial)
        XCTAssertFalse(PremiumPlan.lifetime.hasTrial)
    }
}
