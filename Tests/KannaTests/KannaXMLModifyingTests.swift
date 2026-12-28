/**@file KannaXMLModifyingTests.swift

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

class KannaXMLModifyingTests: XCTestCase {
    func testXML_MovingNode() {
        let xml = "<?xml version=\"1.0\"?><all_item><item><title>item0</title></item><item><title>item1</title></item></all_item>"
        let modifyPrevXML = "<all_item><item><title>item1</title></item><item><title>item0</title></item></all_item>"
        let modifyNextXML = "<all_item><item><title>item1</title></item><item><title>item0</title></item></all_item>"

        do {
            guard let doc = try? XML(xml: xml, encoding: .utf8) else {
                return
            }
            let item0 = doc.css("item")[0]
            let item1 = doc.css("item")[1]
            item0.addPrevSibling(item1)
            XCTAssert(doc.at_css("all_item")!.toXML == modifyPrevXML)
        }

        do {
            guard let doc = try? XML(xml: xml, encoding: .utf8) else {
                return
            }
            let item0 = doc.css("item")[0]
            let item1 = doc.css("item")[1]
            item1.addNextSibling(item0)
            XCTAssert(doc.at_css("all_item")!.toXML == modifyNextXML)
        }
    }

    func testMovingSiblingsAcrossDocumentsRetainsDescendants() throws {
        let dst = try XML(xml: "<root><marker/></root>", encoding: .utf8)
        let marker = try XCTUnwrap(dst.at_xpath("//marker"))
        func move() throws -> Kanna.XMLElement {
            let src = try XML(xml: "<src xmlns:p='urn:test'><a><p:x id='1'>A</p:x></a><b>B</b></src>", encoding: .utf8)
            let x = try XCTUnwrap(src.at_xpath("//p:x"))
            marker.addPrevSibling(try XCTUnwrap(src.at_xpath("//a")))
            marker.addNextSibling(try XCTUnwrap(src.at_xpath("//b")))
            XCTAssertEqual(src.xpath("/src/*").count, 0)
            return x
        }
        let x = try move()
        XCTAssertEqual(dst.xpath("/root/*").map { $0.tagName }, ["a", "marker", "b"])
        XCTAssertEqual(x["id"], "1")
        XCTAssertEqual(x.at_xpath("../../b")?.text, "B")
        XCTAssertEqual(dst.at_xpath("//p:x", namespaces: ["p": "urn:test"])?.text, "A")
    }

    func testReplacingDocumentContentKeepsDetachedDescendants() throws {
        var doc = try XML(xml: "<root xmlns:p='urn:test'><group><p:x>old</p:x></group></root>", encoding: .utf8)
        let x = try XCTUnwrap(doc.at_xpath("//p:x"))
        doc.content = "new"
        XCTAssertEqual(doc.text, "new")
        XCTAssertNil(doc.at_xpath("//group"))
        XCTAssertEqual(x.text, "old")
        XCTAssertEqual(x.parent?.tagName, "group")
        XCTAssertNil(x.parent?.parent)
        XCTAssertEqual(x.parent?.at_xpath("./p:x")?.text, "old")
    }

    func testMovingTextAndCommentKeepsExistingReferences() throws {
        let dst = try XML(xml: "<root>A</root>", encoding: .utf8)
        let root = try XCTUnwrap(dst.at_xpath("/root"))
        let first = try XCTUnwrap(root.at_xpath("text()"))
        func move() throws -> (Kanna.XMLElement, Kanna.XMLElement) {
            let src = try XML(xml: "<src>B<!--note--></src>", encoding: .utf8)
            var text = try XCTUnwrap(src.at_xpath("/src/text()"))
            let comment = try XCTUnwrap(src.at_xpath("/src/comment()"))
            text.parent = root
            text.addNextSibling(comment)
            XCTAssertNil(src.at_xpath("/src/node()"))
            return (text, comment)
        }
        let (second, comment) = try move()
        XCTAssertEqual(root.toXML, "<root>AB<!--note--></root>")
        XCTAssertEqual(first.text, "A")
        XCTAssertEqual(second.text, "B")
        XCTAssertEqual(second.parent?.tagName, "root")
        XCTAssertEqual(comment.text, "note")
        first.addPrevSibling(second)
        XCTAssertEqual(root.text, "BA")
        XCTAssertEqual(second.text, "B")
    }
}

extension KannaXMLModifyingTests {
    static var allTests: [(String, (KannaXMLModifyingTests) -> () throws -> Void)] {
        [
            ("testMovingTextAndCommentKeepsExistingReferences", testMovingTextAndCommentKeepsExistingReferences),
            ("testMovingSiblingsAcrossDocumentsRetainsDescendants", testMovingSiblingsAcrossDocumentsRetainsDescendants),
            ("testReplacingDocumentContentKeepsDetachedDescendants", testReplacingDocumentContentKeepsDetachedDescendants),
            ("testXML_MovingNode", testXML_MovingNode)
        ]
    }
}
