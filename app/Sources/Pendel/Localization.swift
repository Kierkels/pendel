import Foundation

/// UI language. Resolved from the user's override or the system preference by
/// `DeparturesStore.lang`.
enum Lang { case nl, en }

/// Pick the Dutch or English variant for the given language. Used inline at every
/// call site instead of a string table, so translations live next to their usage
/// and switching is instant (driven by `DeparturesStore.languageOverride`).
func L(_ nl: String, _ en: String, _ lang: Lang) -> String { lang == .en ? en : nl }
