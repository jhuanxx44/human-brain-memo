import XCTest
@testable import MemoCore

final class MemoCoreTests: XCTestCase {
    // 类别默认为空（由用户在 config.json 定义），测试里自己设一组。
    override func setUp() { Kinds.names = ["insight", "feature", "fix"] }
    override func tearDown() { Kinds.names = []; Lang.current = .zh }

    func testEnglish() {
        Lang.current = .en
        // 中英文节标题都认。已有的标题原样保留，App 新建的节用当前语言
        var doc = WeekDoc.parse("## Backlog\n- [ ] a ^a01\n\n## 周三 12-23\n- [~] b ^a02\n\n## thu 12-24\n- [ ] c ^a03\n", weekId: "2026-W52")
        XCTAssertEqual(doc.sections.map(\.kind), [.backlog, .day(Week.day(2, from: doc.monday)), .day(Week.day(3, from: doc.monday))])
        XCTAssertEqual(doc.sections.map(\.header), ["Backlog", "周三 12-23", "thu 12-24"])
        doc.ensureSection(.day(Week.day(4, from: doc.monday)))
        XCTAssertEqual(doc.sections.last?.header, "Fri 12-25")

        var it = Item(text: "Login page", notes: ["曾用名：Old"])
        XCTAssertEqual(it.formerNames, ["Old"])
        it.rename(to: "Checkout page")
        XCTAssertEqual(it.notes.last, "Formerly: Login page")
        XCTAssertEqual(it.visibleNotes, [])
        XCTAssertEqual(it.formerNames, ["Old", "Login page"])

        Lang.current = .zh
        var zh = WeekDoc(weekId: "2026-W52")
        zh.ensureSection(.backlog)
        XCTAssertEqual(zh.sections[0].header, "待排")
    }

    // MARK: 评审发现的问题

    /// 代码块、段落、空行都留在原位，代码块里的行不当成事项或节标题。
    func testRawContentStaysInPlace() {
        let src = """
        # 我的第 52 周

        第一段说明。

        第二段说明。

        ## 周三 12-23
        节开头的备注
        - [ ] a ^a01
        一段写在 a 后面的话

        ```
        - [ ] not a task
        ## not a header
        ```
        - [ ] b ^a02

        """
        let doc = WeekDoc.parse(src, weekId: "2026-W52")
        XCTAssertEqual(doc.sections.count, 1)
        XCTAssertEqual(doc.sections[0].items.map(\.id), ["a01", "a02"])
        XCTAssertEqual(doc.serialize(), WeekDoc.parse(src, weekId: "2026-W52").serialize())
    }

    func testCaretAndCarryInsideTitle() {
        let a = Item.parse(line: "- [ ] compute 2^10")!
        XCTAssertEqual(a.id, "")
        XCTAssertEqual(a.text, "compute 2^10")
        let b = Item.parse(line: "- [ ] 回滚 ↩12-01 的改动 ↩12-20 ^k2m")!
        XCTAssertEqual(b.text, "回滚 ↩12-01 的改动")
        XCTAssertEqual(b.carriedFrom, "12-20")
        XCTAssertEqual(b.id, "k2m")
    }

    func testHeaders() {
        let doc = WeekDoc.parse("""
        ## 周三 12-23 会议日
        - [ ] a
        ## Monthly goals
        - [ ] b
        ## 待排（低优先）
        - [ ] c
        ## 周一 12-28
        - [ ] d
        ## 周五 12-23
        - [ ] e
        ## 周四
        - [ ] f
        """, weekId: "2026-W52")
        let m = doc.monday
        func kind(_ text: String) -> SectionKind? { doc.sections.first { $0.items.contains { $0.text == text } }?.kind }
        XCTAssertEqual(kind("a"), .day(Week.day(2, from: m)))
        XCTAssertEqual(kind("b"), .other("Monthly goals"))
        XCTAssertEqual(kind("c"), .backlog)
        // 日期不在本周：不当成本周某天，也就不会被顺延
        XCTAssertEqual(kind("d"), .other("周一 12-28"))
        // 星期名和日期冲突：以日期为准
        XCTAssertEqual(kind("e"), .day(Week.day(2, from: m)))
        XCTAssertEqual(kind("f"), .day(Week.day(3, from: m)))
        let headers = doc.sections.map(\.header)
        XCTAssertTrue(headers.contains("周三 12-23 会议日"))
        XCTAssertTrue(headers.contains("待排（低优先）"))
        XCTAssertTrue(headers.contains("周四 12-24"))
    }

    func testNewIdNeverStealsLaterId() {
        // 反复试，确保新 ID 不会和文件里后面那条的 ID 撞上
        for _ in 0..<200 {
            var doc = WeekDoc.parse("## 待排\n- [ ] new\n- [ ] old ^aaa\n", weekId: "2026-W52")
            doc.assignMissingIds()
            XCTAssertEqual(doc.sections[0].items[1].id, "aaa")
            XCTAssertNotEqual(doc.sections[0].items[0].id, "aaa")
        }
    }

    func testLeapDay() {
        let ref = Week.cal.date(from: DateComponents(year: 2027, month: 1, day: 4))!
        let d = Week.pastDate(mmdd: "02-29", reference: ref)!
        XCTAssertEqual(Week.cal.dateComponents([.year, .month, .day], from: d), DateComponents(year: 2024, month: 2, day: 29))
    }

    func testNotesKeepNestingAndCRLF() {
        let src = "## 待排\r\n- [ ] a ^a01\r\n  - 一级\r\n    - 二级\r\n"
        let doc = WeekDoc.parse(src, weekId: "2026-W52")
        XCTAssertEqual(doc.sections[0].items[0].notes, ["- 一级", "  - 二级"])
        let out = doc.serialize()
        XCTAssertTrue(out.contains("\r\n    - 一级\r\n      - 二级\r\n"))
        XCTAssertFalse(out.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }

    func testAbsorbStrayCopy() {
        var main = WeekDoc.parse("## 周三 12-23\n- [x] 已完成的 ^a01\n- [~] 在做的 ^a02\n", weekId: "2026-W52")
        let stray = WeekDoc.parse("## 周三 12-23\n- [~] 已完成的 ^a01\n- [!] 在做的 ^a02\n    要你做：看一下\n- [ ] 新加的\n", weekId: "2026-W52")
        main.absorb(stray)
        let items = main.sections[0].items
        XCTAssertEqual(items.map(\.status), [.done, .waiting, .todo])
        XCTAssertEqual(items[1].notes, ["要你做：看一下"])
        XCTAssertEqual(items[2].text, "新加的")
    }

    /// 回收站靠 markdown / fromMarkdown 保存和还原一条事项，说明和紧跟的原始行都不能丢。
    func testReorderWithinSection() {
        let src = "## 待排\n- [ ] a ^a01\n    备注\n- [ ] b ^a02\n- [ ] c ^a03\n\n## 周三 12-23\n- [ ] d ^a04\n"
        var doc = WeekDoc.parse(src, weekId: "2026-W52")
        XCTAssertTrue(doc.reorder("a01", relativeTo: "a03", after: true))
        XCTAssertEqual(doc.sections[0].items.map(\.id), ["a02", "a03", "a01"])
        XCTAssertTrue(doc.serialize().contains("- [ ] a ^a01\n    备注\n"))
        XCTAssertTrue(doc.reorder("a01", relativeTo: "a02", after: false))
        XCTAssertEqual(doc.sections[0].items.map(\.id), ["a01", "a02", "a03"])
        // 跨节、自己对自己都不动
        XCTAssertFalse(doc.reorder("a01", relativeTo: "a04", after: false))
        XCTAssertFalse(doc.reorder("a01", relativeTo: "a01", after: true))
        XCTAssertEqual(doc.serialize(), WeekDoc.parse(src, weekId: "2026-W52").serialize())
    }

    func testItemMarkdownRoundTrip() {
        let doc = WeekDoc.parse("## 待排\n- [!] fix: 🚩 修登录 #web @claude ↩12-20 ^a01\n    要你做：看一下\n\n      缩进更深\n一段原始文字\n", weekId: "2026-W52")
        let it = doc.sections[0].items[0]
        let back = Item.fromMarkdown(it.markdown)
        XCTAssertEqual(back, it)
    }

    func testNoKindsByDefault() {
        Kinds.names = []
        let it = WeekDoc.parse("## 待排\n- [ ] fix: 修一个问题\n", weekId: "2026-W52").sections[0].items[0]
        XCTAssertNil(it.kind)
        XCTAssertEqual(it.text, "fix: 修一个问题")
    }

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

    func testAgentStatuses() {
        var cur = WeekDoc.parse("## 周一\n- [>] feature: AI 在写 ^a01\n- [!] fix: 等我拍板 ^a02\n- [x] 做完了 ^a03\n", weekId: "2026-W52")
        XCTAssertEqual(cur.sections[0].items.map(\.status), [.doing, .waiting, .done])
        // 旧版 [>] 并入进行中，写回时变成 [~]
        XCTAssertTrue(cur.serialize().contains("- [~] feature: AI 在写 ^a01"))
        XCTAssertTrue(cur.serialize().contains("- [!] fix: 等我拍板 ^a02"))
        var prev: [WeekDoc] = []
        let wed = Week.day(2, from: cur.monday)
        Rollover.run(current: &cur, previous: &prev, today: wed)
        XCTAssertEqual(cur.sections[cur.sectionIndex(.day(wed))!].items.map(\.id), ["a01", "a02"])
        XCTAssertEqual(Status.waiting.next, .done)
    }

    func testMarks() {
        let saved = Marks.marks
        defer { Marks.marks = saved }
        Marks.marks = ["🔥", "🚩", "P2"]
        XCTAssertEqual(Item(text: "fix: 🚩 修登录 #web").markIndex, 1)
        XCTAssertEqual(Item(text: "🚩修登录").markIndex, 1)
        XCTAssertEqual(Item(text: "修登录 🚩 🔥").markIndex, 0)
        XCTAssertEqual(Item(text: "升级 P2 接口").markIndex, 2)
        XCTAssertNil(Item(text: "升级 P23 接口").markIndex)
        XCTAssertNil(Item(text: "普通事项").markIndex)
        let it = Item(text: "🚩 修登录 🔥 #web")
        XCTAssertEqual(it.textWithMark("🔥"), "🔥 修登录 #web")
        XCTAssertEqual(it.textWithMark(nil), "修登录 #web")
    }

    func testRenameKeepsFormerName() {
        var it = Item(text: "feature: 🚩 登录页重构 #web @claude", notes: ["要你做：看效果"])
        it.rename(to: "fix: 🚩 登录页重构 #web #ui @claude")
        XCTAssertEqual(it.kind, "fix")
        XCTAssertEqual(it.notes, ["要你做：看效果"], "只改类别和标签不算改名")
        it.rename(to: "fix: 🚩 登录页改版 #web @claude")
        XCTAssertEqual(it.notes, ["要你做：看效果", "曾用名：登录页重构"])
        it.rename(to: "fix: 登录页重构 #web")
        it.rename(to: "fix: 登录页改版 #web")
        XCTAssertEqual(it.formerNames, ["登录页重构", "登录页改版"], "同一个旧名只记一次")
        XCTAssertEqual(it.visibleNotes, ["要你做：看效果"])
        it.setVisibleNotes(["已经看过了"])
        XCTAssertEqual(it.notes, ["已经看过了", "曾用名：登录页重构", "曾用名：登录页改版"], "窗口里改说明不会丢曾用名")
    }

    func testWeekIds() {
        XCTAssertEqual(Week.shift("2026-W52", by: 1), "2026-W53")
        XCTAssertEqual(Week.shift("2026-W53", by: 1), "2027-W01")
        XCTAssertEqual(Week.mmdd(Week.monday(ofId: "2026-W52")!), "12-21")
    }
}
