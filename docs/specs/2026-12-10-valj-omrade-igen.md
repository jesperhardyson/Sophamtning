# Spec: Välj område igen när källan ändrar områdena

Status: godkänd 2026-12-10.

## Bakgrund

Sopor kan nu säga till när en källa med områdesval ändrar sina områden (spec `docs/specs/2026-12-09-andrade-omraden.md` i jesperhardyson/sopor, ärende #104 här). Det finns två fall:

- **Orter flyttar mellan områden.** Områdets id behålls. `/adress` får ett meddelande i `messages` vars id börjar på `omrade-`, till exempel `omrade-2027-trakt-8`, och det finns bara för de områden som berörs. Avesta har ett sådant för 2027 i dag. Texten slutar med "Bor du på någon av orterna, välj område igen."
- **Ett område läggs ner, delas eller slås ihop.** `area.retiredOn` och `area.replacedBy` sätts från dagen källan publicerar ändringen. Det gamla området har inga hämtningar från `retiredOn`. Ingen källa gör det än.

Appen visar redan meddelandet som kort på hemskärmen och skickar en notis i bakgrunden. Men kortet har ingen knapp, så den som har flyttats måste själv söka fram sitt område, spara det och ta bort det gamla. Avestas byte sker 1 januari 2027.

## Mål

- Kortet för ett områdesmeddelande har en knapp som leder till områdesvalet, och valet ersätter den sparade adressen.
- Ett nedlagt område ger ett kort som listar efterföljarna och inte går att stänga förrän man har valt.
- Bytet behåller namnet, huvudadressen och notisvalet, och följer med i hushållet.
- iOS släpps före 1 januari 2027 som 1.5.0. Android får samma beteende i en egen PR direkt efter.

## Inte mål

- Att välja område åt användaren. Sopor vet inte var någon bor.
- Ny design. Designen kan inte ändras just nu, så knappen står i kortets befintliga plats för länken ("Läs mer hos …"), och valen använder områdesvalet och bekräftelsen som redan finns.
- Ändringar i notiserna. De fungerar redan, en gång per meddelande.

## Får inte hända

- Att ett kort för ett nedlagt område försvinner innan användaren har valt.
- Att samma område sparas två gånger, eller att den gamla adressen blir kvar bredvid den nya.
- Att ett nytt kort visas direkt efter valet, för det område man just valde.
- Att appen slutar fungera mot ett äldre API eller med sparade svar som saknar de nya fälten.

## Tillvägagångssätt

Övervägda:

- **A. Knappen på kortet (valt).** Kortet på hemskärmen får en knapp som öppnar områdesvalet och använder samma byte som Sök igen. Minst att bygga, och samma som sopors spec och #104 beskriver.
- **B. Ändringen på adressens sida**, som "Adressen hittas inte längre" med Sök igen. Varje ruta hör tydligt till en adress, men kortet på hemskärmen finns redan, och då säger två ställen samma sak.
- **C. En länk till områdessidan på sopor-webben.** Valet sparas inte i appen.

Jesper valde A.

## Beteende

### Vilken adress kortet hör till

Ett meddelande vars id börjar på `omrade-` hör till den sparade adress vars `/adress`-svar hade det. Kortet bär den adressen. Har användaren fler än en sparad adress hos samma källa, säger knappen vilken: "Välj område igen för Stugan". Annars står bara "Välj område igen". Källans övriga meddelanden visas som i dag, utan knapp.

### Orter har flyttat (fall b)

- Kortet visar meddelandets rubrik och text som i dag. Knappen **Välj område igen** står där länken brukar stå. Kortet går att stänga som andra kort.
- Knappen öppnar adressflödet direkt i områdesvalet för adressens kommun (samma lista som "Välj område i Avesta kommun"), med Hitta område med senaste tömningen överst som vanligt. Den sparade adressen är markerad som ersättningen, som när Sök igen används.
- **Samma område valt:** inget byts. Kortet stängs, eftersom användaren har bekräftat området.
- **Annat område valt:** den nya adressen ersätter den gamla med samma namn, huvudadress och notisval (`AppModel.replace`). Områdesmeddelandena som gäller för det nya området just då stängs också, så att inget nytt kort dyker upp. De räknas också som sedda, så att ingen notis kommer för dem.
- Går listan inte att hämta visas samma fel som i adressflödet i övrigt, och inget ändras.

### Området läggs ner (fall a)

- Har adressens svar `area.replacedBy` som inte är `null` visas kortet **Välj nytt område**, oavsett om meddelandet fortfarande gäller. Texten är meddelandets när det finns, annars "{Område} läggs ner {datum}. Välj ditt nya område." Kortet har inget kryss.
- Knappen öppnar områdesvalet med bara efterföljarna, byggda ur `replacedBy` (namn, områdesnummer och hämtdag), och den vanliga bekräftelsen. Efterföljarna hämtas inte på nytt.
- Valet ersätter adressen som i fall b. Finns efterföljaren redan sparad tas den gamla bort, och den sparade efterföljaren får den gamlas huvudadress och notisval men behåller sitt namn.
- Har efterföljaren bara hämtningar från `retiredOn` ändras inget i appen: schemat visar det API:t ger.

### Hushållet

En delad adress som byts delas på nytt som den nya adressen, och den gamla slutar delas, i samma steg. De andra i hushållet får bytet med nästa hämtning. Har de kortet för samma område försvinner det, eftersom adressen inte längre finns hos dem.

### Avkodning

`area.retiredOn` (`YYYY-MM-DD`) och `area.replacedBy` (lista med `id`, `name`, `label`, `day`, `url`) avkodas och blir `nil` när de saknas, är `null` eller är trasiga. En efterföljare utan giltig `url` tas bort. Blir listan tom behandlas den som `nil`.

## Android

Samma beteende, med logiken i `Android/core` och vyerna i Compose, i en egen PR med `feat:`. PR:en släpper också Android som 1.0.0 med Release Please (`release-as: 1.0.0`), och 1.0.0 får raden "Första versionen av Sophämtning för Android" i changelogen. *(Jesper valde detta 2026-12-10.)*

## Tester

Logiken testas i paketet (`SophamtningKit`) och i `Android/core`: vilken adress ett meddelande hör till, knappens text, när kortet för ett nedlagt område visas, efterföljarna som träffar, att samma område stänger kortet, att det nya områdets meddelanden stängs efter bytet, bytet när efterföljaren redan är sparad, och avkodningen med och utan fälten. Ett UI-test för fall b körs mot en fast fixtur, om kärnflödestesterna redan kan lägga till ett område.

## Kvar till byggaren

- Hur adressflödet öppnas direkt i områdesvalet (en ny väg i `AddRoute` eller att listan hämtas innan arket öppnas).
- Ordningen mellan delningen av den nya adressen och slutet på delningen av den gamla, så länge den gamla aldrig försvinner ur hushållet utan att den nya finns där.
