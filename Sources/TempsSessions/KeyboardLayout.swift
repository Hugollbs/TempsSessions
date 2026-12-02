import Carbon.HIToolbox

enum KeyboardLayout {
    /// Pour chaque lettre (en majuscule), le code de la touche qui la produit
    /// sur la disposition de clavier active (AZERTY, QWERTY…).
    ///
    /// Les raccourcis globaux raisonnent en codes de touche physiques : sans cette
    /// traduction, « A » ouvrirait la touche Q sur un clavier français.
    static func letterToKeyCode() -> [String: UInt32] {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return [:] }

        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        let layout = unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
        // `layout` pointe dans `data`, lui-même rattaché à `source` : on les garde vivants
        // jusqu'à la fin de la fonction, sinon ARC pourrait les libérer pendant la boucle.
        defer { withExtendedLifetime((source, data)) {} }

        var map: [String: UInt32] = [:]
        for keyCode in 0..<UInt16(128) {
            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            // Sans modificateur : on veut la lettre imprimée sur la touche.
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState,
                characters.count, &length, &characters)
            guard status == noErr, length > 0 else { continue }
            let text = String(utf16CodeUnits: characters, count: length).uppercased()
            if text.count == 1, map[text] == nil { map[text] = UInt32(keyCode) }
        }
        return map
    }
}
