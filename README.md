# UZHarf

**UZHarf** — yangi o‘zbek lotin harflarini yozayotganda darhol almashtiradigan, macOS menu bar’da ishlaydigan ochiq kodli ilova. Xcode loyihasidagi ilova nomi hozircha `UzbekAutoConverter`.

`o'` → `ö`, `g'` → `ğ`, `sh` → `ş`, `ch` → `ç`. Almashtirish ikkinchi belgi yozilishi bilan bajariladi; Space bosish shart emas.

## Talablar

- macOS 13 yoki undan yangi versiya.
- Manba kodidan yig‘ish uchun Xcode va uning macOS SDK’si.
- Boshqa ilovalarda matn almashtirish uchun **Accessibility** ruxsati.

## O‘rnatish

### Tayyor ilova (v1.0.0)

1. [Releases](https://github.com/mukhammadxuja/UZHarf/releases/latest) sahifasidan `UZHarf-v1.0.0-macOS-universal.zip` faylini yuklab oling va oching.
2. `UzbekAutoConverter.app` faylini **Applications** papkasiga ko‘chiring va shu yerdan oching. Ilova menu bar’da paydo bo‘ladi.
3. Bu build Apple Developer ID bilan imzolanmagan va notarizatsiya qilinmagan. macOS uni bloklasa, bir marta ochishga urinib ko‘ring, keyin **System Settings → Privacy & Security → Open Anyway** orqali tasdiqlang. Ilovani faqat ushbu repo release sahifasidan olganingizga ishonch hosil qiling.
4. **System Settings → Privacy & Security → Accessibility** bo‘limida ilovaga ruxsat bering; kerak bo‘lsa, ilovani qayta ishga tushiring.

ZIP faylining SHA-256 qiymati release yozuvida beriladi. Apple Silicon va Intel Mac’lar uchun bitta universal fayl ishlatiladi.

### Xcode orqali

1. Reponi yuklab oling: `git clone https://github.com/mukhammadxuja/UZHarf.git`. Git ishlatmasangiz, GitHub’dagi **Code → Download ZIP** orqali yuklab, ZIP faylni oching.
2. `UzbekAutoConverter.xcodeproj` faylini Xcode’da oching.
3. Yuqoridan `UzbekAutoConverter` scheme va `My Mac` qurilmasini tanlang.
4. `▶ Run` bosing. Ilova Dock’da emas, menu bar’da ochiladi.
5. **System Settings → Privacy & Security → Accessibility** bo‘limida ilovaga ruxsat bering. Kerak bo‘lsa, Xcode’da Stop va qayta Run bosing.

### `.app` faylini Terminalda yig‘ish

Repo papkasida `./Scripts/build.sh` ishga tushiring. Skript Apple Silicon va Intel uchun universal, lokal imzolangan `.build/UzbekAutoConverter.app` yaratadi. Ilovani doimiy ishlatish uchun tayyor `.app` faylini `Applications` papkasiga ko‘chiring, o‘sha yerdan oching va keyin Accessibility ruxsatini bering. Ilovani boshqa joyga ko‘chirish yoki qayta imzolash macOS’dan ruxsatni qayta so‘rashga olib kelishi mumkin.

Apple Development sertifikatingiz bo‘lsa: `SIGN_IDENTITY="Apple Development: Ismingiz (TEAMID)" ./Scripts/build.sh`. Ad-hoc imzolangan lokal build boshqa Mac’larga tarqatish uchun notarizatsiya qilingan release o‘rnini bosmaydi.

## Ishlatish

Menu bar’dagi `O‘Z` yoki `EN` ustiga bosib ilovani boshqaring. `O‘Z` — klaviatura almashtirishi ishlayapti. `EN` — hozir ishlamayapti: ilova pauzada, joriy ilovada qoidalar o‘chirilgan, Settings oynasi faol yoki klaviatura ruxsati mavjud emas. Menyudagi **Pause/Activate** bilan umumiy rejimni almashtiring. Standart hotkey `⌃⌥U`, uni **Settings → General** bo‘limida o‘zgartirish mumkin.

| Kiritish | Natija |
| --- | --- |
| `o'`, `o’`, o + backtick | `ö` |
| `O'`, `O’`, O + backtick | `Ö` |
| `g'`, `g’`, g + backtick | `ğ` |
| `G'`, `G’`, G + backtick | `Ğ` |
| `sh`, `Sh`, `SH` | `ş`, `Ş`, `Ş` |
| `ch`, `Ch`, `CH` | `ç`, `Ç`, `Ç` |

Almashtirishdan **darhol keyin Backspace** bosilsa, avvalgi ikki belgi tiklanadi. Keyin boshqa tugma bosilsa, bu imkoniyat tugaydi.

| Tugma | Vazifa |
| --- | --- |
| `⌃⌥U` | Almashtirishni yoqish/o‘chirish; General’da sozlanadi |
| `⌃⌥Y` | Joriy ilovada belgilangan matnni o‘girish |
| `⌃⌥B` | Keyingi bitta so‘zni almashtirmasdan yozish |

**Convert Selection** avval Accessibility orqali matnni o‘zgartiradi. Bu usul qo‘llanmaydigan maydonlarda clipboard yordamida joylaydi va oldingi clipboard ma’lumotini tiklashga urinadi. Bunda boy formatlangan matn oddiy matnga aylanishi mumkin.

## Sozlamalar

- **General:** launch at login, hotkey, Accessibility holati va tugmasi.
- **Apps:** har bir ilovada almashtirishni alohida yoqish/o‘chirish va to‘rtta harf qoidasini alohida tanlash. Ro‘yxatda yo‘q ilovalarda umumiy qoidalar ishlaydi.
- **Rules:** `ö`, `ğ`, `ş`, `ç` qoidalarini alohida yoqish/o‘chirish va **Try it** maydonida natijani darhol ko‘rish.

Sozlamalar qayta ishga tushirilganda ham saqlanadi. Ilova menu bar agenti sifatida ishlaydi; Settings ochilganda ham Dock’da ikonka chiqmaydi. Chiqish uchun menu bar menyusidagi **Quit** ni tanlang.

## Loyiha tarkibi

- `Sources/` — Swift/AppKit/SwiftUI kodi.
- `Configuration/` — `Info.plist` va App Sandbox o‘chirilgan entitlement.
- `Resources/` va `logo.png` — ilova ikonkasining resurslari.
- `UzbekAutoConverter.xcodeproj` — Xcode loyihasi.
- `Scripts/build.sh` — universal `.app` yig‘ish va lokal imzolash skripti.

## GitHub About

**Description:** Instant Uzbek Latin text conversion for macOS — a lightweight menu bar app with per-app rules and keyboard shortcuts.

**Topics:** `uzbek`, `uzbek-latin`, `macos`, `menu-bar-app`, `swift`, `swiftui`, `appkit`, `text-expander`, `keyboard-shortcuts`, `open-source`

## License

MIT. Batafsil [LICENSE](LICENSE) faylida.
