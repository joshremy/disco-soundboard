import Foundation
import CoreGraphics

/// One key on the on-screen keyboard.
struct KeyDef: Identifiable, Hashable {
    /// macOS virtual key code, or nil for a blank spacer.
    let code: UInt16?
    /// Text printed on the keycap (may be two lines, e.g. "page\nup").
    let label: String
    /// Shifted symbol printed above the main legend ("!" over "1"), like real keycaps.
    let shiftLabel: String?
    /// Descriptive name used in lists and the remote API ("Num 5", "Space").
    let name: String
    /// Width in key units (a letter key is 1.0).
    let width: CGFloat
    /// Whether a sound can be assigned to this key.
    let assignable: Bool
    let id: String

    static func key(_ code: UInt16, _ label: String, _ width: CGFloat = 1, name: String? = nil, shift: String? = nil) -> KeyDef {
        KeyDef(code: code, label: label, shiftLabel: shift, name: name ?? label, width: width, assignable: true, id: "k\(code)")
    }

    /// A key Disco shows but never assigns (modifiers, Escape).
    static func fixed(_ code: UInt16?, _ label: String, _ width: CGFloat = 1, id: String? = nil) -> KeyDef {
        KeyDef(code: code, label: label, shiftLabel: nil, name: label.replacingOccurrences(of: "\n", with: " / "),
               width: width, assignable: false, id: id ?? "f\(label)\(code ?? 0)")
    }

    static func gap(_ width: CGFloat, id: String) -> KeyDef {
        KeyDef(code: nil, label: "", shiftLabel: nil, name: "", width: width, assignable: false, id: "gap-\(id)")
    }

    var isSpacer: Bool { code == nil && label.isEmpty }
}

/// A full-size US Mac keyboard laid out like a Macally / Apple extended keyboard:
/// main block, navigation cluster with inverted-T arrows, and numeric keypad.
/// Key codes are layout-independent physical positions.
enum KeyboardLayout {
    static let escapeKeyCode: UInt16 = 53
    static let deleteKeyCode: UInt16 = 51
    /// Keys that stop every sound (never assignable): esc and delete.
    static let stopKeyCodes: Set<UInt16> = [escapeKeyCode, deleteKeyCode]

    static func isStopKey(_ code: UInt16?) -> Bool { code.map { stopKeyCodes.contains($0) } ?? false }

    /// Widths of the three blocks, in key units, and the gap between blocks.
    static let mainWidth: CGFloat = 15
    static let navWidth: CGFloat = 3
    static let keypadWidth: CGFloat = 4
    static let blockGap: CGFloat = 0.5
    static let totalWidth: CGFloat = mainWidth + blockGap + navWidth + blockGap + keypadWidth

    // MARK: Main block

    static let functionRow: [KeyDef] = {
        let f: CGFloat = 14.0 / 12.0
        return [
            .fixed(escapeKeyCode, "esc", 1),
            .key(122, "F1", f), .key(120, "F2", f), .key(99, "F3", f), .key(118, "F4", f),
            .key(96, "F5", f), .key(97, "F6", f), .key(98, "F7", f), .key(100, "F8", f),
            .key(101, "F9", f), .key(109, "F10", f), .key(103, "F11", f), .key(111, "F12", f),
        ]
    }()

    static let mainRows: [[KeyDef]] = [
        [
            .key(50, "`", shift: "~"), .key(18, "1", shift: "!"), .key(19, "2", shift: "@"), .key(20, "3", shift: "#"),
            .key(21, "4", shift: "$"), .key(23, "5", shift: "%"), .key(22, "6", shift: "^"), .key(26, "7", shift: "&"),
            .key(28, "8", shift: "*"), .key(25, "9", shift: "("), .key(29, "0", shift: ")"), .key(27, "-", shift: "_"),
            .key(24, "=", shift: "+"), .fixed(deleteKeyCode, "delete", 2),
        ],
        [
            .key(48, "tab", 1.5, name: "Tab"), .key(12, "Q"), .key(13, "W"), .key(14, "E"), .key(15, "R"),
            .key(17, "T"), .key(16, "Y"), .key(32, "U"), .key(34, "I"), .key(31, "O"), .key(35, "P"),
            .key(33, "[", shift: "{"), .key(30, "]", shift: "}"), .key(42, "\\", 1.5, shift: "|"),
        ],
        [
            .fixed(57, "caps lock", 1.75), .key(0, "A"), .key(1, "S"), .key(2, "D"), .key(3, "F"),
            .key(5, "G"), .key(4, "H"), .key(38, "J"), .key(40, "K"), .key(37, "L"), .key(41, ";", shift: ":"),
            .key(39, "'", shift: "\""), .key(36, "return", 2.25, name: "Return"),
        ],
        [
            .fixed(56, "shift", 2.25), .key(6, "Z"), .key(7, "X"), .key(8, "C"), .key(9, "V"),
            .key(11, "B"), .key(45, "N"), .key(46, "M"), .key(43, ",", shift: "<"), .key(47, ".", shift: ">"),
            .key(44, "/", shift: "?"), .fixed(60, "shift", 2.75, id: "f-rshift"),
        ],
        [
            .fixed(59, "control", 1.25), .fixed(63, "fn", 1.25), .fixed(58, "opt\nwin", 1.25), .fixed(55, "cmd\nalt", 1.5),
            .key(49, "space", 4.5, name: "Space"),
            .fixed(54, "cmd\nalt", 1.5, id: "f-rcmd"), .fixed(61, "opt\nwin", 1.25, id: "f-ropt"),
            .fixed(63, "fn", 1.25, id: "f-rfn"), .fixed(62, "control", 1.5, id: "f-rctrl"),
        ],
    ]

    // MARK: Navigation cluster

    static let navFunctionRow: [KeyDef] = [.key(105, "F13"), .key(107, "F14"), .key(113, "F15")]

    static let navRows: [[KeyDef]] = [
        [.key(114, "insert", name: "Insert"), .key(115, "home", name: "Home"), .key(116, "page\nup", name: "Page Up")],
        [.key(117, "del ⌦", name: "Forward Delete"), .key(119, "end", name: "End"), .key(121, "page\ndown", name: "Page Down")],
    ]

    static let upArrow: KeyDef = .key(126, "↑", name: "Up")
    static let arrowRow: [KeyDef] = [.key(123, "←", name: "Left"), .key(125, "↓", name: "Down"), .key(124, "→", name: "Right")]

    // MARK: Numeric keypad

    /// The first three columns, top to bottom (the 0 key is double width).
    static let keypadRows: [[KeyDef]] = [
        [.key(71, "clear", name: "Num Clear"), .key(81, "=", name: "Num ="), .key(75, "/", name: "Num /")],
        [.key(89, "7", name: "Num 7"), .key(91, "8", name: "Num 8"), .key(92, "9", name: "Num 9")],
        [.key(86, "4", name: "Num 4"), .key(87, "5", name: "Num 5"), .key(88, "6", name: "Num 6")],
        [.key(83, "1", name: "Num 1"), .key(84, "2", name: "Num 2"), .key(85, "3", name: "Num 3")],
        [.key(82, "0", 2, name: "Num 0"), .key(65, ".", name: "Num .")],
    ]

    /// The right-hand column: * − + and a tall enter (spanning the last two rows).
    static let keypadColumn: [KeyDef] = [
        .key(67, "*", name: "Num *"), .key(78, "-", name: "Num -"), .key(69, "+", name: "Num +"),
    ]
    static let keypadEnter: KeyDef = .key(76, "enter", name: "Num Enter")

    /// Keys that exist on some keyboards but aren't drawn; still assignable via the recorder.
    private static let extraKeys: [KeyDef] = [
        .key(106, "F16"), .key(64, "F17"), .key(79, "F18"), .key(80, "F19"),
    ]

    // Joined from a list of groups (one long `+` chain is too slow for some compilers to type-check).
    private static let allKeys: [KeyDef] = {
        let groups: [[KeyDef]] = [
            functionRow, mainRows.flatMap { $0 }, navFunctionRow, navRows.flatMap { $0 }, [upArrow], arrowRow,
            keypadRows.flatMap { $0 }, keypadColumn, [keypadEnter], extraKeys,
        ]
        return groups.flatMap { $0 }
    }()

    private static let byCode: [UInt16: KeyDef] = {
        var map: [UInt16: KeyDef] = [:]
        for key in allKeys {
            if let code = key.code, map[code] == nil { map[code] = key }
        }
        return map
    }()

    /// Every key a sound can be assigned to (used for the remote API and pickers).
    static let assignableKeys: [KeyDef] = allKeys.filter { $0.assignable && $0.code != nil }

    static func name(for code: UInt16) -> String {
        byCode[code]?.name ?? "Key \(code)"
    }

    static func isAssignable(_ code: UInt16) -> Bool {
        guard !stopKeyCodes.contains(code) else { return false }
        if let key = byCode[code] { return key.assignable }
        // Unknown keys (international layouts etc.) are fine as long as they're not modifiers.
        let modifiers: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        return !modifiers.contains(code)
    }

    /// Resolves a key name from the remote API ("Q", "f1", "space", "num5", "num-5") to a key code.
    static func keyCode(named raw: String) -> UInt16? {
        let wanted = normalize(raw)
        guard !wanted.isEmpty else { return nil }
        if let match = allKeys.first(where: { $0.code != nil && $0.assignable && normalize($0.name) == wanted }) {
            return match.code
        }
        let aliases: [String: UInt16] = [
            "spacebar": 49, "enter": 36, "backspace": 51, "grave": 50, "backtick": 50, "minus": 27,
            "equals": 24, "equal": 24, "leftbracket": 33, "rightbracket": 30, "backslash": 42,
            "semicolon": 41, "quote": 39, "comma": 43, "period": 47, "slash": 44,
            "left": 123, "right": 124, "up": 126, "down": 125, "numenter": 76, "kpenter": 76,
            "help": 114, "ins": 114, "del": 117, "forwarddel": 117, "pageup": 116, "pagedown": 121, "pgup": 116, "pgdn": 121,
            "numminus": 78, "numplus": 69, "numequals": 81, "numdivide": 75, "nummultiply": 67,
            "numdecimal": 65, "numclear": 71, "esc": escapeKeyCode, "escape": escapeKeyCode,
        ]
        if let code = aliases[wanted] { return code }
        if wanted.hasPrefix("kp"), let code = keyCode(named: "num" + wanted.dropFirst(2)) { return code }
        // Raw key codes: "code12".
        if wanted.hasPrefix("code"), let number = UInt16(wanted.dropFirst(4)) { return number }
        return nil
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" || s.count == 1 }
    }
}

// MARK: - Key positions (for the web remote)

/// A key with its rectangle on the keyboard, in key units (a letter key is 1 × 1).
struct PositionedKey {
    let key: KeyDef
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
}

extension KeyboardLayout {
    static let keyGap: CGFloat = 0.08
    private static let functionHeight: CGFloat = 0.72
    private static let functionGap: CGFloat = 0.2

    /// Overall size of the drawn keyboard, in key units.
    static var layoutWidth: CGFloat { totalWidth - keyGap }
    static var layoutHeight: CGFloat { functionHeight + functionGap + 4 * (1 + keyGap) + 1 }

    /// Every drawn key with its position — the same arrangement as the app's keyboard view.
    static func positionedKeys() -> [PositionedKey] {
        var result: [PositionedKey] = []
        func rowY(_ index: Int) -> CGFloat { functionHeight + functionGap + CGFloat(index) * (1 + keyGap) }
        func place(_ row: [KeyDef], x start: CGFloat, y: CGFloat, height: CGFloat) {
            var x = start
            for key in row {
                if !key.isSpacer {
                    result.append(PositionedKey(key: key, x: x, y: y, width: key.width - keyGap, height: height))
                }
                x += key.width
            }
        }
        place(functionRow, x: 0, y: 0, height: functionHeight)
        for (index, row) in mainRows.enumerated() { place(row, x: 0, y: rowY(index), height: 1) }

        let navX = mainWidth + blockGap
        place(navFunctionRow, x: navX, y: 0, height: functionHeight)
        for (index, row) in navRows.enumerated() { place(row, x: navX, y: rowY(index), height: 1) }
        place([upArrow], x: navX + 1, y: rowY(3), height: 1)
        place(arrowRow, x: navX, y: rowY(4), height: 1)

        let padX = navX + navWidth + blockGap
        for (index, row) in keypadRows.enumerated() { place(row, x: padX, y: rowY(index), height: 1) }
        for (index, key) in keypadColumn.enumerated() { place([key], x: padX + 3, y: rowY(index), height: 1) }
        place([keypadEnter], x: padX + 3, y: rowY(3), height: 2 + keyGap)
        return result
    }
}
