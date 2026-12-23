import XCTest
@testable import MemoCore

final class MemoCoreTests: XCTestCase {
    let sample = """
    # 2026-W52

    ## 待排
    - [ ] 整理发布说明 #docs ^k3p

    ## 周二
    - [~] 用户留存调查 #growth @claude ^d4m
        已拿到 11 月数据

        12 月数据还没导出
    - [x] 登录页收尾 ↩12-21 ^e9x
    some free text

    ## 周一 12-21
    * [ ] 新加的没有 id
    - [X] 大写 X

    ## 其他笔记
    随便写
    """

    func testParse() {
        let doc = WeekDoc.parse(sample, weekId: "2026-W52")
        XCTAssertEqual(doc.sections.map(\.header), ["待排", "周一 12-21", "周二 12-22", "其他笔记"])
        let tue = doc.sections[2]
        XCTAssertEqual(tue.items[0].status, .doing)
        XCTAssertEqual(tue.items[0].id, "d4m")
        XCTAssertEqual(tue.items[0].tags, ["growth"])
        XCTAssertEqual(tue.items[0].agents, ["claude"])
        XCTAssertEqual(tue.items[0].plainText, "用户留存调查")
        XCTAssertEqual(tue.items[0].notes, ["已拿到 11 月数据", "", "12 月数据还没导出"])
        XCTAssertEqual(tue.items[1].carriedFrom, "12-21")
        XCTAssertEqual(tue.extra, ["some free text"])
        XCTAssertEqual(doc.sections[1].items.map(\.status), [.todo, .done])
        XCTAssertEqual(doc.sections[1].items[0].id, "")
    }

    func testRoundTrip() {
        var doc = WeekDoc.parse(sample, weekId: "2026-W52")
        doc.assignMissingIds()
        let out = doc.serialize()
        let again = WeekDoc.parse(out, weekId: "2026-W52")
        XCTAssertEqual(doc, again)
        XCTAssertEqual(again.serialize(), out)
        XCTAssertTrue(out.contains("- [x] 登录页收尾 ↩12-21 ^e9x"))
        XCTAssertTrue(out.contains("    已拿到 11 月数据\n\n    12 月数据还没"))
    }

    func testRollover() {
        var cur = WeekDoc.parse(sample, weekId: "2026-W52")
        cur.assignMissingIds()
        var prev = [WeekDoc.parse("""
        ## 待排
        - [ ] 老待排 ^old
        ## 周五
        - [ ] 上周没做完 ^lw1
        - [x] 上周做完 ^lw2
        """, weekId: "2026-W51")]
        let wed = Week.day(2, from: cur.monday)
        let changed = Rollover.run(current: &cur, previous: &prev, today: wed)
        XCTAssertEqual(changed, [0])
        XCTAssertEqual(prev[0].sections[1].items.map(\.id), ["lw2"])
        let today = cur.sections[cur.sectionIndex(.day(wed))!]
        XCTAssertEqual(today.header, "周三 12-23")
        XCTAssertEqual(today.items.map(\.text), ["上周没做完", "新加的没有 id", "用户留存调查 #growth @claude"])
        XCTAssertEqual(today.items.map(\.carriedFrom), ["12-18", "12-21", "12-22"])
        XCTAssertEqual(cur.sections[0].items.map(\.id), ["k3p", "old"])
        // 已完成的留在原地
        XCTAssertEqual(cur.sections[cur.sectionIndex(.day(Week.day(1, from: cur.monday)))!].items.map(\.id), ["e9x"])
        // 再跑一次没有变化
        let snapshot = cur
        Rollover.run(current: &cur, previous: &prev, today: wed)
        XCTAssertEqual(cur, snapshot)
    }

    func testTokens() {
        let it = Item(text: "工单 #107 处理 #工作 #线上问题 包 @scope/pkg @claude")
        XCTAssertEqual(it.tags, ["工作", "线上问题"])
        XCTAssertEqual(it.agents, ["claude"])
        XCTAssertEqual(it.plainText, "工单 #107 处理 包 @scope/pkg")
    }

    func testKind() {
        let doc = WeekDoc.parse("## 待排\n- [ ] fix: 修一个问题 #工作 ^a12\n- [~] Feature：做个功能\n- [ ] 普通事项\n", weekId: "2026-W52")
        let items = doc.sections[0].items
        XCTAssertEqual(items.map(\.kind), ["fix", "feature", nil])
        XCTAssertEqual(items[0].text, "修一个问题 #工作")
        XCTAssertTrue(doc.serialize().contains("- [ ] fix: 修一个问题 #工作 ^a12"))
        XCTAssertTrue(doc.serialize().contains("- [~] feature: 做个功能"))
    }

    func testWeekIds() {
        XCTAssertEqual(Week.shift("2026-W52", by: 1), "2026-W53")
        XCTAssertEqual(Week.shift("2026-W53", by: 1), "2027-W01")
        XCTAssertEqual(Week.mmdd(Week.monday(ofId: "2026-W52")!), "12-21")
    }
}
