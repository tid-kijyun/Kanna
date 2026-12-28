/**@file KannaHTMLModifyingTests.swift

 Kanna

 @Copyright (c) 2015 Atsushi Kiwaki (@_tid_)

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE.
 */
import XCTest
import Foundation
import CoreFoundation
@testable import Kanna

class KannaHTMLModifyingTests: XCTestCase {
    func testHTML_MovingNode() {
        let html = "<body><div>A love triangle.<h1>Three's Company</h1></div></body>"
        let modifyPrevHTML = "<body>\n<h1>Three's Company</h1>\n<div>A love triangle.</div>\n</body>"
        let modifyNextHTML = "<body>\n<div>A love triangle.</div>\n<h1>Three's Company</h1>\n</body>"

        do {
            guard let doc = try? HTML(html: html, encoding: .utf8),
                let h1 = doc.at_css("h1"),
                let div = doc.at_css("div") else {
                    return
            }
            div.addPrevSibling(h1)
            XCTAssert(doc.body!.toHTML == modifyPrevHTML)
        }

        do {
            guard let doc = try? HTML(html: html, encoding: .utf8),
                let h1 = doc.at_css("h1"),
                let div = doc.at_css("div") else {
                    return
            }
            div.addNextSibling(h1)
            XCTAssert(doc.body!.toHTML == modifyNextHTML)
        }
    }

    func testHTML_RemoveNode() {
        let html = "<body><div>A love triangle.<h1>Three's Company</h1></div></body>"

        let removedHTML = "<body><div>A love triangle.</div></body>"

        do {
            guard let doc = try? HTML(html: html, encoding: .utf8),
                let h1 = doc.at_css("h1") else {
                    return
            }

            doc.body?.removeChild(h1)
            XCTAssert(doc.body!.toHTML == removedHTML)
        }
    }

    func testHTML_RemovedNodeIsStillAccessible() {
        let html = "<body><div>A love triangle.<h1>Three's Company</h1></div></body>"

        guard let doc = try? HTML(html: html, encoding: .utf8),
              let h1 = doc.at_css("h1") else {
            XCTFail()
            return
        }

        doc.body?.removeChild(h1)

        XCTAssertEqual(h1.tagName, "h1")
        XCTAssertEqual(h1.text, "Three's Company")
    }

    func testHTML_RemovedNodeCanBeReattached() {
        let html = "<body><div><h1>Title</h1><p>Text</p></div></body>"

        guard let doc = try? HTML(html: html, encoding: .utf8),
              let h1 = doc.at_css("h1"),
              let p = doc.at_css("p") else {
            XCTFail()
            return
        }

        doc.at_css("div")?.removeChild(h1)
        p.addNextSibling(h1)

        XCTAssertNotNil(doc.at_css("h1"))
        XCTAssertEqual(doc.at_css("h1")?.text, "Title")
    }

    func testClonedDescendantsKeepTheirTreeAlive() throws {
        let doc = try HTML(html: "<div><p>A</p><p>B</p></div>", encoding: .utf8)
        let div = try XCTUnwrap(doc.at_css("div"))
        let first = try XCTUnwrap(div.cloneNode()?.children.first)
        let second = try XCTUnwrap(div.cloneNode()?.at_xpath("./p[2]"))
        let sibling = try XCTUnwrap(div.cloneNode()?.at_css("p")?.nextSibling)

        XCTAssertEqual(first.text, "A")
        XCTAssertEqual(first.parent?.children.count, 2)
        XCTAssertEqual(second.previousSibling?.text, "A")
        XCTAssertEqual(sibling.parent?.at_css("p")?.text, "A")
    }

    func testRemovedDescendantAndReattachmentThroughAnotherReference() throws {
        let doc = try HTML(html: "<div><p><b>A</b></p><hr></div>", encoding: .utf8)
        let div = try XCTUnwrap(doc.at_css("div"))
        let bold = try XCTUnwrap(doc.at_css("b"))
        let hr = try XCTUnwrap(doc.at_css("hr"))
        let p = try XCTUnwrap(div.children.first)
        div.removeChild(try XCTUnwrap(doc.at_css("p")))
        XCTAssertNil(p.parent)
        XCTAssertEqual(bold.parent?.text, "A")
        hr.addNextSibling(try XCTUnwrap(bold.parent))
        XCTAssertEqual(p.parent?.tagName, "div")
        XCTAssertEqual(div.children.map { $0.tagName }, ["hr", "p"])
        XCTAssertEqual(doc.at_css("b")?.text, "A")
    }

    func testMovedChildKeepsDestinationAlive() throws {
        weak var source: HTMLDocument?
        weak var destination: HTMLDocument?
        func move() throws -> Kanna.XMLElement {
            let src = try HTML(html: "<div><p><b>A</b></p></div>", encoding: .utf8)
            let dst = try HTML(html: "<main><div></div></main>", encoding: .utf8)
            source = src
            destination = dst
            var p = try XCTUnwrap(src.at_css("p"))
            let b = try XCTUnwrap(p.at_css("b"))
            p.parent = try XCTUnwrap(dst.at_css("div"))
            XCTAssertNil(src.at_css("p"))
            XCTAssertEqual(dst.at_css("p")?.text, "A")
            return b
        }
        var child: Kanna.XMLElement? = try move()
        XCTAssertNil(source)
        XCTAssertNotNil(destination)
        XCTAssertEqual(child?.parent?.parent?.tagName, "div")
        XCTAssertEqual(child?.at_xpath("../b")?.text, "A")
        child = nil
        XCTAssertNil(destination)
    }

    func testReplacingElementContentPreservesReferencedChildren() throws {
        let doc = try HTML(html: "<div>first<p><b>old</b></p>last</div>", encoding: .utf8)
        var div = try XCTUnwrap(doc.at_css("div"))
        let first = try XCTUnwrap(div.at_xpath("./text()[1]"))
        let bold = try XCTUnwrap(div.at_css("b"))
        div.content = "new & updated"
        XCTAssertEqual(div.text, "new & updated")
        XCTAssertTrue(div.children.isEmpty)
        XCTAssertEqual(first.text, "first")
        XCTAssertNil(first.parent)
        XCTAssertEqual(bold.text, "old")
        XCTAssertNil(bold.parent?.parent)
        var paragraph = try XCTUnwrap(bold.parent)
        paragraph.parent = div
        XCTAssertEqual(div.at_css("b")?.text, "old")
    }
}

extension KannaHTMLModifyingTests {
    static var allTests: [(String, (KannaHTMLModifyingTests) -> () throws -> Void)] {
        [
            ("testClonedDescendantsKeepTheirTreeAlive", testClonedDescendantsKeepTheirTreeAlive),
            ("testRemovedDescendantAndReattachmentThroughAnotherReference", testRemovedDescendantAndReattachmentThroughAnotherReference),
            ("testMovedChildKeepsDestinationAlive", testMovedChildKeepsDestinationAlive),
            ("testReplacingElementContentPreservesReferencedChildren", testReplacingElementContentPreservesReferencedChildren),
            ("testHTML_MovingNode", testHTML_MovingNode)
        ]
    }
}
