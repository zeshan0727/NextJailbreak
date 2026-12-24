// AttributedString on iOS 16.0: giving attributes to part of a text looks for the paragraph around it (_getBlock) and can stop the app
// there. Apple's published code (swift-foundation, spring 2023) does nothing for an empty part and allows for one beyond the text, and
// this does so before the system's function is called. EncoreRHFix points a converted app's imports here (kReplaced).
//
// What is being changed is noted (TextNotes.c), so that a report tells what kind of text a crash was about. Never the text itself.
import Foundation

@_silgen_name("encoreTextBegin")
private func textBegin(_ what: Int32, _ before: UInt32, _ first: UInt32, _ last: UInt32, _ after: UInt32, _ length: Int) -> Int32
@_silgen_name("encoreTextLeftOut") private func textLeftOut(_ what: Int32, _ beyond: Int32)
@_silgen_name("encoreTextEnd") private func textEnd(_ line: Int32)

/// Nil: there is nothing to change.
@inline(never) private func begin(_ what: Int32, _ part: AttributedSubstring) -> Int32? {
    let base = part.base, lower = part.startIndex, upper = part.endIndex
    let beyond = lower < base.startIndex || upper > base.endIndex
    if beyond || lower >= upper { textLeftOut(what, beyond ? 1 : 0); return nil }
    let all = base.unicodeScalars, none = UInt32.max
    return textBegin(what, lower > base.startIndex ? all[all.index(before: lower)].value : none, all[lower].value, all[all.index(before: upper)].value,
                     upper < base.endIndex ? all[upper].value : none, all.distance(from: lower, to: upper))
}

extension AttributedSubstring {
    @_silgen_name("encoreSubstringSet") public mutating func encoreSet(_ attributes: AttributeContainer) {
        guard let line = begin(0, self) else { return }
        setAttributes(attributes); textEnd(line)
    }
    @_silgen_name("encoreSubstringMerge")
    public mutating func encoreMerge(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy) {
        guard let line = begin(1, self) else { return }
        mergeAttributes(attributes, mergePolicy: mergePolicy); textEnd(line)
    }
    @_silgen_name("encoreSubstringReplace") public mutating func encoreReplace(_ attributes: AttributeContainer, with others: AttributeContainer) {
        guard let line = begin(2, self) else { return }
        replaceAttributes(attributes, with: others); textEnd(line)
    }
}

extension AttributedString {
    @_silgen_name("encoreStringSet") public mutating func encoreSet(_ attributes: AttributeContainer) {
        guard let line = begin(3, self[startIndex..<endIndex]) else { return }
        setAttributes(attributes); textEnd(line)
    }
    @_silgen_name("encoreStringMerge")
    public mutating func encoreMerge(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy) {
        guard let line = begin(4, self[startIndex..<endIndex]) else { return }
        mergeAttributes(attributes, mergePolicy: mergePolicy); textEnd(line)
    }
    @_silgen_name("encoreStringReplace") public mutating func encoreReplace(_ attributes: AttributeContainer, with others: AttributeContainer) {
        guard let line = begin(5, self[startIndex..<endIndex]) else { return }
        replaceAttributes(attributes, with: others); textEnd(line)
    }
}

extension AttributedStringProtocol {
    @_silgen_name("encoreSetting") public func encoreSetting(_ attributes: AttributeContainer) -> AttributedString {
        var new = AttributedString(self[startIndex..<endIndex]); new.encoreSet(attributes); return new
    }
    @_silgen_name("encoreMerging")
    public func encoreMerging(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy) -> AttributedString {
        var new = AttributedString(self[startIndex..<endIndex]); new.encoreMerge(attributes, mergePolicy: mergePolicy); return new
    }
    @_silgen_name("encoreReplacing")
    public func encoreReplacing(_ attributes: AttributeContainer, with others: AttributeContainer) -> AttributedString {
        var new = AttributedString(self[startIndex..<endIndex]); new.encoreReplace(attributes, with: others); return new
    }
}
