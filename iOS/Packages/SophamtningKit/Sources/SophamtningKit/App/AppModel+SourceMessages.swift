import Foundation

/// Var `refreshAll` körs. Avgör om ett nytt meddelande från källan ger en notis.
public enum RefreshContext: Sendable {
    /// Appen är öppen. Ett nytt meddelande visas som kort och räknas som sett utan notis.
    case foreground
    /// Bakgrundsuppdateringen. Ett nytt meddelande ger en notis, om valet är på och iOS tillåter notiser.
    case background
}

extension AppModel {
    /// Rubriken på notisen när källans namn inte är känt.
    static let sourceMessageFallbackTitle = "Sophämtning"

    /// Meddelandena som gäller i dag för någon sparad adress och inte är stängda, för startsidan.
    public var visibleSourceMessages: [ActiveSourceMessage] {
        // Schemana är inte observerade, men räknaren är det.
        _ = scheduleRevision
        return activeSourceMessages().filter { !AreaChanges.isAreaMessage($0.message) && !sourceMessageMemory.isDismissed($0.key) }
    }

    /// Korten för adresser vars område flyttar eller läggs ner, i adresslistans ordning. Områdesmeddelandena visas här
    /// och inte i `visibleSourceMessages`.
    public var visibleAreaChanges: [AreaChangeCard] {
        _ = scheduleRevision
        var responses: [AddressKey: AddressResponse] = [:]
        for address in addresses {
            if let response = schedules[address.key]?.response { responses[address.key] = response }
        }
        return AreaChanges.cards(addresses: addresses, responses: responses, memory: sourceMessageMemory, today: StockholmClock.today(now: now()))
    }

    /// Källans namn från den sparade källistan, eller `nil` när listan inte har hämtats.
    public func sourceName(for source: String) -> String? {
        store.sources()?.response.sources.first { $0.id == source }?.name
    }

    /// Stänger kortet. Går minnet inte att läsa stängs det bara tills appen startas om, och filen skrivs inte över.
    public func dismissSourceMessage(_ item: ActiveSourceMessage) {
        sourceMessageMemory.dismiss(item.key)
        saveSourceMessageMemory()
    }

    /// Bara för kort om flyttade områden (`.moved`): ett nedlagt område går inte att stänga bort utan att välja nytt.
    /// Samma område valt igen: kortet stängs och meddelandet räknas som sett, så att ingen notis kommer för det.
    public func confirmArea(_ card: AreaChangeCard) {
        guard let message = card.message else { return }
        markAreaMessageHandled(SourceMessageKey(source: card.address.source, id: message.id))
    }

    /// Ett nytt område har sparats av adressflödet, och den gamla adressen byts mot det. `newWasSaved` säger om nyckeln
    /// fanns sparad innan flödet öppnades: då behåller den sitt namn men tar den gamlas huvudadress och notisval.
    /// Meddelandet om det nya området stängs och räknas som sett.
    /// Är den gamla delad i hushållet går hushållet först: den nya delas och den gamla slutar delas, och först sedan byts
    /// adressen lokalt. Annars skulle hushållet lägga tillbaka den gamla bredvid den nya. Går något av stegen fel ändras
    /// inget lokalt, och en ny adress som flödet nyss sparade tas bort igen. Svaret är om bytet lyckades.
    @discardableResult
    public func replaceArea(_ card: AreaChangeCard, with new: AddressKey, newWasSaved: Bool) async -> Bool {
        let old = card.address
        if isShared(old) {
            // Hushållet ska få den sammanslagna adressen, så den nya får den gamlas namn innan den delas.
            if !newWasSaved, let name = addresses.first(where: { $0.key == old })?.displayName {
                rename(new, to: name)
            }
            // En adress som redan var delad före bytet ska vara delad även om bytet misslyckas.
            let newWasShared = isShared(new)
            var failed = !(await setShared(true, for: new))
            if !failed, !(await setShared(false, for: old)) {
                // Den nya delas nu: den slutar delas igen, så att den inte läggs tillbaka bredvid den gamla.
                if !newWasShared { _ = await setShared(false, for: new) }
                failed = true
            }
            if failed {
                if !newWasSaved { remove(new) }
                lastStorageError = "Kunde inte byta området i hushållet. Försök igen."
                return false
            }
        }
        guard replaceAddress(old, with: new, keepingNewName: newWasSaved) else { return false }
        if let message = card.message, let id = AreaChanges.messageId(message.id, movedFrom: old.id, to: new.id) {
            markAreaMessageHandled(SourceMessageKey(source: new.source, id: id))
        }
        return true
    }

    private func markAreaMessageHandled(_ key: SourceMessageKey) {
        sourceMessageMemory.markSeen([key])
        sourceMessageMemory.dismiss(key)
        saveSourceMessageMemory()
    }

    /// Valet Meddelanden från källan. Frågar aldrig om tillstånd för notiser.
    @discardableResult
    public func setSourceMessages(_ on: Bool) -> Bool {
        var updated = settings
        updated.sourceMessagesOn = on
        return saveSettings(updated)
    }

    func loadSourceMessageMemory() {
        switch store.sourceMessageMemoryState() {
        case .value(let memory):
            sourceMessageMemory = memory
            sourceMessageMemoryKnown = true
        case .missing:
            sourceMessageMemory = SourceMessageMemory()
            sourceMessageMemoryKnown = true
        case .unreadable, .unavailable:
            sourceMessageMemoryKnown = false
        }
    }

    /// Körs efter varje uppdatering. Meddelanden som inte är sedda räknas som sedda, och i bakgrunden ges först en notis
    /// per meddelande. Går minnet inte att läsa händer ingenting, så att ingen får samma notis två gånger.
    func noteSourceMessages(context: RefreshContext) async {
        if !sourceMessageMemoryKnown { loadSourceMessageMemory() }
        await fetchMissingSourceNames()
        guard sourceMessageMemoryKnown else { return }
        let fresh = SourceMessages.unseen(activeSourceMessages(), memory: sourceMessageMemory)
        guard !fresh.isEmpty else { return }
        // Sett först, så att en notis aldrig skickas för ett meddelande som inte gick att spara som sett.
        var updated = sourceMessageMemory
        updated.markSeen(fresh.map(\.key))
        do {
            try store.setSourceMessageMemory(updated)
        } catch {
            return
        }
        sourceMessageMemory = updated
        guard context == .background, settings.sourceMessagesOn, await scheduler.authorization() == .authorized else { return }
        for item in fresh {
            await scheduler.deliverNow(
                identifier: SourceMessages.notificationId(item.key),
                title: sourceName(for: item.source) ?? Self.sourceMessageFallbackTitle,
                body: item.message.title
            )
        }
    }

    /// Länken ("Läs mer hos …") och notisens rubrik behöver källans namn, som bara finns i källistan. Den hämtas när ett
    /// meddelande som gäller saknar namnet, högst en gång i timmen, och sparas av `sourceList()` i ett dygn.
    private func fetchMissingSourceNames() async {
        guard activeSourceMessages().contains(where: { sourceName(for: $0.source) == nil }) else { return }
        if let last = sourceNamesFetchedAt, now().timeIntervalSince(last) < Self.sourcesRetryAfter { return }
        sourceNamesFetchedAt = now()
        _ = await sourceList()
        // Namnet läses från lagringen, som vyn inte observerar.
        scheduleRevision += 1
    }

    private func activeSourceMessages() -> [ActiveSourceMessage] {
        let input = addresses.compactMap { address -> (source: String, messages: [SourceMessage])? in
            guard let response = schedules[address.key]?.response else { return nil }
            return (address.key.source, response.messages)
        }
        return SourceMessages.active(in: input, today: StockholmClock.today(now: now()))
    }

    private func saveSourceMessageMemory() {
        guard sourceMessageMemoryKnown else { return }
        try? store.setSourceMessageMemory(sourceMessageMemory)
    }
}
