// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les titres des discussions (voir titles.h), en Swift depuis Gulliver 7.39.0 (avant : titles.mm) : le texte passe
    par NSString, qui compte en unités UTF-16 comme JavaScript, et les expressions par NSRegularExpression (ICU), avec
    les espaces de JavaScript (js_text.swift).  Chaque fonction suit sa jumelle de la page ligne à ligne ; titles.cpp
    les donne au C++.
*/

import Foundation

// keepStart de web/js/context.js.
func keepStart(_ text: NSString, _ max: Int) -> NSString {
    if text.length <= max { return text }
    let head = text.substring(to: max) as NSString
    var end = 0.0
    for m in JS.matches(head, #"[.!?\x{2026}\x{3002}\x{FF01}\x{FF1F}]["'\x{00BB}\x{201D})\]]*[WS]+|\n[WS]*\n"#) {
        end = Double(NSMaxRange(m.range))
    }
    let half = Double(max) / 2
    if end < half {
        let space = head.range(of: " ", options: [.backwards, .literal])
        end = Swift.max(space.location == NSNotFound ? -1.0 : Double(space.location), half)
    }
    return JS.trim(head.substring(to: Int(end.rounded(.down))) as NSString).appending(" …") as NSString
}

// Les mots d'un texte tels que les titres sont comparés (titleWords) : repliés, coupés à leurs cinq premières unités.
private func titleWords(_ text: NSString) -> [[unichar]] {
    let folded = JS.fold(text)
    var out: [[unichar]] = []
    for m in JS.matches(folded, #"[\p{L}\p{N}]+"#) {
        let w = folded.substring(with: NSRange(location: m.range.location, length: min(5, m.range.length))) as NSString
        out.append((0..<w.length).map { w.character(at: $0) })
    }
    return out
}

private func joined(_ words: [[unichar]], _ count: Int) -> [unichar] {
    var out: [unichar] = []
    for i in 0..<min(count, words.count) {
        if i > 0 { out.append(0x20) }
        out += words[i]
    }
    return out
}

private func cleanTitle(_ text: NSString) -> NSString {
    var title: NSString = ""
    for line in text.components(separatedBy: "\n") {
        let l = JS.trim(line as NSString)
        if l.length > 0 {
            title = l
            break
        }
    }
    title = JS.replace(title, #"^(title|titre|titel|titolo|t[i\x{00ED}]tulo)[WS]*:[WS]*"#, "", .caseInsensitive)
    title = JS.replace(title, #"[*#_`]+"#, "")
    title = JS.replace(title, #"^["'\x{00AB}\x{201C}\x{201E}WS]+|["'\x{00BB}\x{201D}WS]+\z"#, "")
    title = JS.trim(JS.replace(title, #"[.!?:;,\x{2026}]+\z"#, ""))
    // Un identifiant écrit en guise de titre (ReverseWordsInSentence) devient des mots.
    if !JS.test(title, "[WS]") && JS.test(title, "[a-z][A-Z]") {
        title = JS.replace(title, "([a-z0-9])([A-Z])", "$1 $2")
    }
    title = JS.capitalized(title)
    if title.length > 70 { title = JS.replace(keepStart(title, 70), #"[WS]*\x{2026}\z"#, "") }
    return title
}

@_cdecl("gulliver_js_trim")
public func gulliverJSTrim(_ text: UnsafePointer<CChar>?, _ size: Int, _ out: UnsafeMutablePointer<Int>)
    -> UnsafeMutablePointer<CChar>?
{
    autoreleasepool { JS.give(JS.trim(JS.ns(text, size)), out) }
}

@_cdecl("gulliver_js_length")
public func gulliverJSLength(_ text: UnsafePointer<CChar>?, _ size: Int) -> Int {
    autoreleasepool { JS.ns(text, size).length }
}

@_cdecl("gulliver_keep_start")
public func gulliverKeepStart(_ text: UnsafePointer<CChar>?, _ size: Int, _ max: Int, _ out: UnsafeMutablePointer<Int>)
    -> UnsafeMutablePointer<CChar>?
{
    autoreleasepool { JS.give(keepStart(JS.ns(text, size), max), out) }
}

@_cdecl("gulliver_clean_title")
public func gulliverCleanTitle(_ text: UnsafePointer<CChar>?, _ size: Int, _ out: UnsafeMutablePointer<Int>)
    -> UnsafeMutablePointer<CChar>?
{
    autoreleasepool { JS.give(cleanTitle(JS.ns(text, size)), out) }
}

@_cdecl("gulliver_poor_title")
public func gulliverPoorTitle(_ title: UnsafePointer<CChar>?, _ titleSize: Int, _ question: UnsafePointer<CChar>?,
    _ questionSize: Int) -> Bool
{
    autoreleasepool {
        let words = titleWords(JS.ns(title, titleSize))
        if words.isEmpty || words.count > 10 { return true }
        let asked = titleWords(JS.ns(question, questionSize))
        return asked.count >= 3 && joined(words, words.count) == joined(asked, words.count)
    }
}
