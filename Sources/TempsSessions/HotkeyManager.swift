import AppKit
import Carbon.HIToolbox

/// Raccourcis globaux ⌃⌥ + lettre, via l'API Carbon `RegisterEventHotKey`.
/// Avantage : aucune permission système à demander (contrairement à une surveillance
/// du clavier avec `NSEvent.addGlobalMonitor`, qui exige l'accès Accessibilité).
final class HotkeyManager {
    struct Binding {
        let letter: String
        let action: () -> Void
    }

    private static let signature: OSType = 0x5453_5353 // 'TSSS', identifie nos raccourcis
    private static let modifiers = UInt32(controlKey | optionKey)

    private var bindings: [Binding] = []
    private var references: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var layoutObserver: NSObjectProtocol?

    /// Lettres dont l'enregistrement a échoué (touche inconnue ou déjà prise par une autre app).
    private(set) var failedLetters: [String] = []

    init() {
        installEventHandler()
        // Si l'utilisateur change de disposition de clavier, les codes de touche changent.
        layoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            // La notification peut arriver avant que le système indique la nouvelle disposition :
            // on laisse un court instant avant de relire les codes de touche.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.registerAll() }
        }
    }

    deinit {
        unregisterAll()
        if let layoutObserver { DistributedNotificationCenter.default().removeObserver(layoutObserver) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    func setBindings(_ newBindings: [Binding]) {
        bindings = newBindings
        registerAll()
    }

    // MARK: - Privé

    private func installEventHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // La closure ne capture rien (exigé par l'API C) : l'objet passe par `userData`.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            manager.fire(identifier: hotKeyID.id)
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }

    private func fire(identifier: UInt32) {
        let index = Int(identifier) - 1
        guard bindings.indices.contains(index) else { return }
        bindings[index].action()
    }

    private func registerAll() {
        let keyCodes = KeyboardLayout.letterToKeyCode()
        // Pas de disposition lisible (état transitoire) : on garde les raccourcis actuels
        // plutôt que de tous les perdre.
        if keyCodes.isEmpty, !references.isEmpty { return }
        unregisterAll()
        failedLetters = []
        for (index, binding) in bindings.enumerated() {
            guard let keyCode = keyCodes[binding.letter] else {
                failedLetters.append(binding.letter)
                continue
            }
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            let status = RegisterEventHotKey(keyCode, Self.modifiers, id, GetApplicationEventTarget(), 0, &reference)
            if status == noErr, let reference {
                references.append(reference)
            } else {
                failedLetters.append(binding.letter)
            }
        }
    }

    private func unregisterAll() {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
    }
}
