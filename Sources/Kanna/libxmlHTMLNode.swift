/**@file libxmlHTMLNode.swift

Kanna

Copyright (c) 2015 Atsushi Kiwaki (@_tid_)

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
import Foundation
import libxml2

/**
libxmlHTMLNode
*/
final class libxmlHTMLNode: XMLElement {
    var text: String? {
        return libxmlGetNodeContent(nodePtr)
    }

    var toHTML: String? {
        guard let buf = xmlBufferCreate() else {
            return nil
        }
        defer { xmlBufferFree(buf) }

        htmlNodeDump(buf, docPtr, nodePtr)
        guard let content = buf.pointee.content else {
            return nil
        }
        let html = String(cString: UnsafePointer<UInt8>(content))
        return html
    }

    var toXML: String? {
        guard let buf = xmlBufferCreate() else {
            return nil
        }
        defer { xmlBufferFree(buf) }

        xmlNodeDump(buf, docPtr, nodePtr, 0, 0)
        guard let content = buf.pointee.content else {
            return nil
        }
        let html = String(cString: UnsafePointer<UInt8>(content))
        return html
    }

    var innerHTML: String? {
        guard let html = toHTML else { return nil }
        return html
            .replacingOccurrences(of: "</[^>]*>$", with: "", options: .regularExpression, range: nil)
            .replacingOccurrences(of: "^<[^>]*>", with: "", options: .regularExpression, range: nil)
    }

    var className: String? {
        self["class"]
    }

    var tagName: String? {
        get {
            guard let name = nodePtr.pointee.name else {
                return nil
            }
            return String(cString: name)
        }
        set {
            if let newValue = newValue {
                xmlNodeSetName(nodePtr, newValue)
            }
        }
    }

    var content: String? {
        get { text }
        set {
            if let newValue = newValue {
                // xmlNodeSetContent frees the previous children. Preserve any
                // child with a live wrapper (including retained descendants).
                if nodePtr.pointee.type == XML_ELEMENT_NODE || nodePtr.pointee.type == XML_ATTRIBUTE_NODE {
                    detachReferencedChildren()
                }
                xmlNodeSetContent(nodePtr, escape(newValue))
            }
        }
    }

    var parent: XMLElement? {
        get {
            node(from: nodePtr.pointee.parent)
        }
        set {
            if let node = newValue as? libxmlHTMLNode {
                node.addChild(self)
            }
        }
    }

    var children: [XMLElement] {
        var result: [XMLElement] = []
        var child = nodePtr.pointee.children
        while let current = child {
            if current.pointee.type == XML_ELEMENT_NODE {
                result.append(Self.wrap(current, in: doc))
            }
            child = current.pointee.next
        }
        return result
    }

    var nextSibling: XMLElement? {
        node(from: xmlNextElementSibling(nodePtr))
    }

    var previousSibling: XMLElement? {
        node(from: xmlPreviousElementSibling(nodePtr))
    }

    private var doc: LibxmlDocument
    private var docPtr: xmlDocPtr? { doc.docPtr }
    private let nodePtr: xmlNodePtr
    // Retaining the immediate parent keeps the entire path to a detached
    // root alive. Only the wrapper for that root owns the native tree.
    private var parentNode: libxmlHTMLNode?
    private var ownsTree = false

    subscript(attributeName: String) -> String? {
        get {
            var attr = nodePtr.pointee.properties
            while attr != nil {
                let mem = attr!.pointee
                let prefix = mem.ns.flatMap { $0.pointee.prefix.string }
                let tagName = [prefix, mem.name.string].compactMap { $0 }.joined(separator: ":")
				if attributeName == tagName {
					if let children = mem.children {
						return libxmlGetNodeContent(children)
					} else {
						return ""
					}
				}
                attr = attr!.pointee.next
            }
            return nil
        }
        set(newValue) {
            if let newValue = newValue {
                xmlSetProp(nodePtr, attributeName, newValue)
            } else {
                xmlUnsetProp(nodePtr, attributeName)
            }
        }
    }

    var attributes: [String: String] {
        var result: [String: String] = [:]
        var attribute = nodePtr.pointee.properties

        while let attr = attribute {
            let mem = attr.pointee
            let prefix = mem.ns.flatMap { $0.pointee.prefix.string }
            let attributeName = [prefix, mem.name.string].compactMap { $0 }.joined(separator: ":")

            if let children = mem.children,
               let value = libxmlGetNodeContent(children) {
                result[attributeName] = value
            } else {
                result[attributeName] = ""
            }

            attribute = attr.pointee.next
        }

        return result
    }

    private init(_ ptr: xmlNodePtr, document: LibxmlDocument, parent: libxmlHTMLNode?) {
        nodePtr = ptr
        doc = document
        parentNode = parent
        document.nodes[ptr] = WeakNode(value: self)
    }

    static func wrap(_ ptr: xmlNodePtr, in document: LibxmlDocument) -> libxmlHTMLNode {
        if let existing = document.nodes[ptr]?.value { return existing }

        var parent: libxmlHTMLNode?
        if let ancestor = ptr.pointee.parent, ancestor.pointee.type != XML_DOCUMENT_NODE,
           ancestor.pointee.type != XML_HTML_DOCUMENT_NODE {
            parent = wrap(ancestor, in: document)
        }
        return libxmlHTMLNode(ptr, document: document, parent: parent)
    }

    deinit {
        doc.nodes[nodePtr] = nil
        if ownsTree { xmlFreeNode(nodePtr) }
    }

    // MARK: Searchable
    func xpath(_ xpath: String, namespaces: [String: String]? = nil) -> XPathObject {
        guard let docPtr = docPtr else { return .none }
        return XPath(doc: doc, docPtr: docPtr, nodePtr: nodePtr).xpath(xpath, namespaces: namespaces)
    }

    func css(_ selector: String, namespaces: [String: String]? = nil) -> XPathObject {
        guard let docPtr = docPtr else { return .none }
        return XPath(doc: doc, docPtr: docPtr, nodePtr: nodePtr).css(selector, namespaces: namespaces)
    }

    func addPrevSibling(_ node: XMLElement) {
        insert(node, at: .before)
    }

    func addNextSibling(_ node: XMLElement) {
        insert(node, at: .after)
    }

    func addChild(_ node: XMLElement) {
        insert(node, at: .child)
    }

    private enum Position { case before, after, child }

    private func isAncestor(of node: libxmlHTMLNode) -> Bool {
        var ancestor: libxmlHTMLNode? = node
        while let current = ancestor {
            if current === self { return true }
            ancestor = current.parentNode
        }
        return false
    }

    private func insert(_ element: XMLElement, at position: Position) {
        guard let node = element as? libxmlHTMLNode, node !== self,
              let parent = position == .child ? self : parentNode,
              parent.nodePtr.pointee.type == XML_ELEMENT_NODE,
              !node.isAncestor(of: parent) else { return }

        switch node.nodePtr.pointee.type {
        case XML_ELEMENT_NODE, XML_TEXT_NODE, XML_CDATA_SECTION_NODE, XML_COMMENT_NODE, XML_PI_NODE:
            break
        default:
            return
        }

        if node.doc !== doc {
            guard node.adopt(into: doc, parent: parent) else { return }
        } else {
            node.detach()
        }

        // The xmlAdd* functions can merge and free an incoming text node.
        // Insert a placeholder and swap it out to preserve the node's identity.
        let isText = node.nodePtr.pointee.type == XML_TEXT_NODE
        guard let incoming = isText ? xmlNewDocComment(docPtr, "") : node.nodePtr else { return }
        let result: xmlNodePtr?
        switch position {
        case .child: result = xmlAddChild(nodePtr, incoming)
        case .before: result = xmlAddPrevSibling(nodePtr, incoming)
        case .after: result = xmlAddNextSibling(nodePtr, incoming)
        }
        if isText {
            defer { xmlFreeNode(incoming) }
            guard result != nil, xmlReplaceNode(incoming, node.nodePtr) != nil else {
                xmlUnlinkNode(incoming)
                return
            }
        }
        guard result != nil else { return }
        node.parentNode = parent
        node.ownsTree = false
    }

    private func adopt(into destination: LibxmlDocument, parent: libxmlHTMLNode) -> Bool {
        let source = doc
        // Adoption transfers dictionary-backed names and namespace bindings
        // as well as updating the native document of every descendant.
        guard xmlDOMWrapAdoptNode(nil, source.docPtr, nodePtr, destination.docPtr, parent.nodePtr, 0) == 0 else {
            return false
        }
        let moved = source.nodes.values.compactMap { $0.value }.filter { isAncestor(of: $0) }
        for wrapper in moved {
            source.nodes[wrapper.nodePtr] = nil
            wrapper.doc = destination
            destination.nodes[wrapper.nodePtr] = WeakNode(value: wrapper)
        }
        parentNode = nil
        ownsTree = true
        return true
    }

    func removeChild(_ node: XMLElement) {
        guard let node = node as? libxmlHTMLNode, node.doc === doc else { return }
        node.detach()
    }

    private func detach() {
        guard nodePtr.pointee.parent != nil else { return }
        xmlUnlinkNode(nodePtr)
        if nodePtr.pointee.type == XML_ELEMENT_NODE {
            // The previous parent may own an inherited namespace declaration.
            xmlReconciliateNs(docPtr, nodePtr)
        }
        parentNode = nil
        ownsTree = true
    }

    private func detachReferencedChildren() {
        var child = nodePtr.pointee.children
        while let current = child {
            child = current.pointee.next
            doc.nodes[current]?.value?.detach()
        }
    }

    func cloneNode(deep: Bool) -> XMLElement? {
        guard let copy = xmlDocCopyNode(nodePtr, docPtr, deep ? 1 : 2) else { return nil }
        let cloned = Self.wrap(copy, in: doc)
        cloned.ownsTree = true
        return cloned
    }

    private func node(from ptr: xmlNodePtr?) -> XMLElement? {
        ptr.map { Self.wrap($0, in: doc) }
    }
}

private func libxmlGetNodeContent(_ nodePtr: xmlNodePtr) -> String? {
    guard let content = xmlNodeGetContent(nodePtr) else {
        return nil
    }
    defer {
        #if swift(>=4.1)
        content.deallocate()
        #else
        content.deallocate(capacity: 1)
        #endif
    }
#if swift(>=6.0)
    if let result  = String(validatingCString: UnsafeRawPointer(content).assumingMemoryBound(to: CChar.self)) {
        return result
    }
#else
    if let result  = String(validatingUTF8: UnsafeRawPointer(content).assumingMemoryBound(to: CChar.self)) {
        return result
    }
#endif
    return nil
}

let entities = [
    ("&", "&amp;"),
    ("<", "&lt;"),
    (">", "&gt;")
]

private func escape(_ str: String) -> String {
    var newStr = str
    for (unesc, esc) in entities {
        newStr = newStr.replacingOccurrences(of: unesc, with: esc, options: .literal, range: nil)
    }
    return newStr
}

fileprivate extension UnsafePointer<UInt8> {
	var string: String? {
#if swift(>=6.0)
        let string = String(validatingCString: UnsafePointer<CChar>(OpaquePointer(self)))
#else
        let string = String(validatingUTF8: UnsafePointer<CChar>(OpaquePointer(self)))
#endif
		return string
	}
}
