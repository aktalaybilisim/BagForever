# Bag Forever

**All your bags in one window, and every item on every character one search away.** For WoW Forever (1.60.1) and WoW Classic Era (1.15.9).

Bag Forever puts your bags in one window and your bank in another using Blizzard's own native WoW interface art, and remembers what each of your characters carries: bags, bank, equipped gear, mail (with live expiry timers) and gold. Hover an item to see who has it, search across all your characters at once, clean up leftover quest items safely, or inspect your bank and alts from anywhere.

## What it does

- **One bag window**: all your bags in one grid, with quality borders, crisp native `!` markers on unread quest starters, soft yellow mist on active quest items, subtle golden glow on newly acquired items, `BoE` / `BoU` corner badges on unbound gear, and a smart search box (supports English & Turkish tags like `boe`, `bound`, `new`, `quest`, `oldquest`, `donequest`, `junk`, `green`, `blue`, `epic`, `equip`, `reagent`, `>50s`, and `!` exclusions). The bag bar at the bottom shows each bag's free slots; click a bag to filter, drag it or Shift + right-click it to swap or remove it. The Keyring opens from the bar too.
- **Color-coded profession & specialty bags**: Herb, Mining, Skinning / Leatherworking (including WoW Forever's Apprentice gathering satchels), Soul, Enchanting, Engineering, Gem, Inscription, Fishing, Cooking, Quiver, Ammo, Reagent, and Keyring bags each get distinct slot tints, colored dividers, and separate free-slot badges in the footer so profession space is never mistaken for normal bag space.
- **Completed & stale quest item cleanup**: 3-layer detection (WoW Quest Log API + optional `QuestieDB` / `Questie` bridge + active objective scan) marks leftover quest items from completed or abandoned quests with a red/orange `×` and tooltip quest name, while protecting quest rewards, permanent utilities & keys (*Goblin Transponder*, *Cenarion Beacon*, *Scepter of Celebras*, *Mallet of Zul'Farrak*, dungeon keys, usable tools), repeatable quests, and unread quest starters. Open the safe cleanup window from the contextual **`Quest (N)`** button or `/bagf questclean` — every deletion asks for a Blizzard-style confirmation popup, and any item can be permanently protected via **Keep**.
- **Bank anywhere (with WoW Forever `C_Bank` & Classic Era support)**: at the banker the bank window is live; anywhere else it shows what was there on your last visit. Unpurchased bank bag slots display the exact gold price in tooltips and enable the **Buy Slot** button, opening a Blizzard-style confirmation dialog before purchase. Hold Shift when talking to the banker to open Blizzard's own bank window instead.
- **All your characters**: bags, bank, equipped gear, inbox mail (with live expiry countdowns and attached gold), mail you sent to your alts, and gold are remembered for every character. Open any alt's bags, bank or mailbox from the Characters and Mail buttons.
- **Mailbox viewer & live countdowns**: click the envelope button or type `/bagf mail` to inspect one character's or all characters' cached mailboxes, sorted soonest expiring first. Tooltips, search and chat show how many days remain and whether expired mail returns to the sender or is deleted; a red alert dot and login notice warn when mail expires within 3 days.
- **Counts in tooltips**: hover an item in your bags, a quest, a trade skill or a chat link to see how many each character has, where (including remaining mail days), and the total.
- **Search All Characters**: type an item name, `#ID`, or filter tag and see every match with its count on each character. Click a row to open it on that character, Shift + click to link it in chat. `/bagf silk` prints the same in chat.
- **Gold**: hover your gold to see every character's gold (plus uncollected gold waiting in mail) and the total.
- **Instant zero-lag sort**: one click visually groups items by type with gray junk separated at the bottom and merges partial stacks only (no full-bag shuffling). You can still drag items wherever you want.
- **Junk & auto-repair**: optionally sell all gray items and/or repair gear automatically when you open a vendor (both off until you turn them on), plus a **Del Junk** button that deletes your cheapest gray item below a price limit you pick (`0c` to `10s`, or any amount with `/bagf price`), one item per click.
- **Smart Loot** (off until you turn it on): gray items worth less than your price limit stay in the corpse when you loot. Hold Shift to loot everything. The loot window can close automatically after 1 second when only skipped junk remains.
- **Native integration & dynamic minimap button**: opens automatically with the vendor, bank and mailbox, closes with Esc, provides key bindings for bags, bank, mailbox, quest cleanup, search, sort and Del Junk, and places a draggable minimap button dynamically aligned to both round (WoW Forever 198px & Classic Era 140px) and square minimaps.

## What it does not do

- It sells and deletes only gray items automatically when you enable it (and only deletes stale quest items when you explicitly click Delete and confirm the popup). It never flags quest rewards, permanent tools/keys, repeatable quests, or unread quest starters.
- It cannot read a character you are not logged in on. Each character's bags are saved when you play it, its bank when you visit a banker, its mail when you open a mailbox.
- It bundles no other addons or libraries (QuestieDB / Questie integration is read-only and optional at runtime).

## Getting started

1. Install and log in. Your bag key (`B`) now opens Bag Forever.
2. Log in once on each character and visit the bank and a mailbox so Bag Forever knows what they carry.
3. Hover any item, or open **Search All Characters** from the top toolbar, to find items across every character.

**Commands:** `/bagf` (bags), `/bagf bank` (bank), `/bagf mail` (mailbox & timers), `/bagf questclean` (stale quest cleanup), `/bagf search [query]` (all characters), `/bagf sort`, `/bagf deljunk`, `/bagf price 1s`, `/bagf loot on|off`, `/bagf repair on|off`, `/bagf settings`, `/bagf lang en|tr`, `/bagf help`. Key bindings live under `Esc > Key Bindings > Bag Forever`. Full **English and Turkish** interface.

## Feedback

Bugs and ideas: https://github.com/aktalaybilisim/BagForever/issues or the comments on this page. If something goes wrong, `/bagf log` shows the last logged actions and errors.

Bag Forever is free. If it helps you, you can support its development on [Buy Me a Coffee](https://buymeacoffee.com/plusworks).

---

## Türkçe

**Bütün çantalarınız tek pencerede, her karakterinizdeki her eşya tek aramada.** WoW Forever (1.60.1) ve WoW Classic Era (1.15.9) için.

Bag Forever çantalarınızı tek pencerede, bankanızı ayrı bir pencerede Blizzard'ın kendi yerel WoW arayüz görünümüyle toplar ve her karakterinizin taşıdıklarını hatırlar: çanta, banka, üstündeki ekipman, posta (canlı kalan gün sayaçlarıyla) ve altın. Bir eşyanın üzerine gelince kimde olduğunu görürsünüz; bütün karakterlerinizde birden arama yapabilir, tamamlanmış görevlerden kalan eşyaları güvenle temizleyebilir, bankanızı ve diğer karakterlerinizi her yerden inceleyebilirsiniz.

### Neler yapar

- **Tek çanta penceresi**: bütün çantalarınız tek bir ızgarada; kalite çerçeveleri, okunmamış görev başlatıcılarda net `!` işareti, aktif görev eşyalarında yumuşak sarı sis, yeni gelen eşyalarda hafif altın parlama, satılabilir eşyalarda `BoE` / `BoU` etiketi ve akıllı arama kutusuyla (`boe`, `bagli`, `yeni`, `gorev`, `eskigorev`, `bitengorev`, `cop`, `yesil`, `mavi`, `mor`, `ekipman`, `malzeme`, `>50s`, `!cop`). Alttaki çanta çubuğu her çantanın boş yerini gösterir; tıklayarak filtreleyin, sürükleyerek ya da Shift + sağ tıkla değiştirip çıkarın. Anahtarlık (Keyring) de çubuktan açılır.
- **Renkli ve ayrılmış meslek çantaları**: Bitki (Herb), Maden (Mining), Deri / Yüzme (Skinning / Leatherworking — WoW Forever başlangıç toplama çantaları dahil), Ruh (Soul), Büyüleme (Enchanting), Mühendislik (Engineering), Mücevher (Gem), Yazıt (Inscription), Balıkçılık, Aşçılık, Ok/Mermi, Malzeme (Reagent) ve Anahtarlık çantalarının her biri kendi rengiyle boyanır, ayrı bölümde gösterilir ve alttaki boş slot sayacında normal çantalardan ayrı sayılır.
- **Eski / tamamlanmış görev eşyası tespiti ve güvenli temizleme**: 3 katmanlı tespit (WoW Görev Günlüğü API + opsiyonel `QuestieDB` / `Questie` köprüsü + aktif görev hedef taraması) tamamlanmış veya bırakılmış görevlerden kalan eşyaları kırmızı/turuncu `×` ve tooltip görev adıyla işaretler; görev ödüllerini, kalıcı zindan/ışınlama araçlarını ve anahtarları (*Goblin Transponder*, *Cenarion Beacon*, *Scepter of Celebras*, *Mallet of Zul'Farrak*, zindan anahtarları, `Use:` etkili araçlar), tekrar edilebilir görevleri ve okunmamış görev başlatıcıları korur. Çanta altındaki **`Görev (N)`** düğmesinden veya `/bagf gorevtemizle` ile güvenli temizleme penceresini açın — her silme işleminde Blizzard tarzı onay penceresi çıkar ve istediğiniz eşyayı **Sakla** ile kalıcı olarak koruyabilirsiniz.
- **Her yerden banka (WoW Forever `C_Bank` & Classic Era uyumlu)**: bankacıdayken banka penceresi canlıdır; başka her yerde son ziyaretinizde orada olanları gösterir. Satın alınmamış banka slotlarında tam altın ücreti tooltip'te ve **Slot Al** düğmesinde görünür, tıklayınca Blizzard tarzı onay penceresi açılır. Blizzard'ın kendi banka penceresi için bankacıyı Shift'e basılı tutarak açın.
- **Bütün karakterleriniz**: her karakterin çantası, bankası, üstündeki ekipman, gelen kutusundaki posta (canlı kalan gün sayaçları ve ekli altınla), diğer karakterlerinize gönderdiğiniz posta ve altını hatırlanır. Karakterler ve Posta düğmeleriyle herhangi bir karakterin çantasını, bankasını ya da posta kutusunu açın.
- **Posta kutusu ve canlı geri sayım**: zarf düğmesine tıklayın ya da `/bagf posta` yazın; tek karakterin ya da bütün karakterlerin kayıtlı posta kutularını süresi en yakın olan en üstte olacak şekilde görün. İpuçları, arama ve sohbet kalan gün sayısını ve sürenin sonunda postanın iade mi edileceğini yoksa silineceğini mi gösterir; 3 günden az kalan posta olunca zarfta kırmızı nokta ve girişte uyarı çıkar.
- **İpuçlarında adetler**: çantanızdaki, bir görevdeki, bir meslek penceresindeki ya da sohbetteki bir eşyanın üzerine gelince hangi karakterde kaç tane olduğunu, nerede durduğunu (postadaki kalan günle birlikte) ve toplamı görürsünüz.
- **Tüm Karakterlerde Ara**: bir eşya adı, `#ID` ya da filtre etiketi yazın; her eşleşmeyi her karakterdeki adediyle görün. Bir satıra tıklayınca o karakterde açılır, Shift + tık sohbete bağlantısını koyar. `/bagf silk` aynısını sohbete yazar.
- **Altın**: altınınızın üzerine gelince bütün karakterlerin altınını (postada bekleyen altınla birlikte) ve toplamı görürsünüz.
- **Anlık sıfır-yük düzenleme**: tek tıkla eşyalar türüne göre görsel olarak dizilir, gri çöpler en alta ayrılır ve yalnızca yarım yığınlar birleştirilir. Eşyaları yine istediğiniz yere sürükleyebilirsiniz.
- **Çöp ve otomatik onarım**: satıcıyı açınca bütün gri eşyaları satar ve/veya ekipmanı otomatik onarır (ikisi de siz açana kadar kapalı); **Çöp Sil** düğmesi seçtiğiniz fiyat sınırının (`0c`–`10s` veya `/bagf fiyat` ile istediğiniz tutar) altındaki en ucuz gri eşyayı siler, her tıkta bir eşya.
- **Akıllı Loot** (siz açana kadar kapalı): fiyat sınırınızın altındaki gri eşyalar loot sırasında cesette kalır. Hepsini almak için Shift'e basılı tutun. Yalnızca atlanan çöpler kalınca loot penceresi 1 saniye sonra kendiliğinden kapanabilir.
- **Yerel entegrasyon ve dinamik minimap düğmesi**: satıcı, banka ve posta kutusuyla birlikte açılır, Esc ile kapanır; çanta, banka, posta, görev temizleme, arama, düzenleme ve Çöp Sil için tuş atamaları ile yuvarlak (WoW Forever 198px & Classic Era 140px) ve kare minimap'lerin dış halkasına otomatik oturan minimap düğmesi içerir.

### Neleri yapmaz

- Yalnızca siz açtığınızda gri eşyaları satar; eski görev eşyalarını ise yalnızca siz temizleme penceresinden Sil'e basıp onay penceresini kabul ettiğinizde siler. Görev ödüllerini, kalıcı araç/anahtarları, tekrar edilebilir görevleri ve okunmamış görev başlatıcıları asla işaretlemez.
- O an oynamadığınız bir karakteri okuyamaz. Her karakterin çantası onu oynarken, bankası bankacıya uğrayınca, postası posta kutusunu açınca kaydedilir.
- Başka eklenti ya da kütüphane içermez (`QuestieDB` / `Questie` desteği isteğe bağlı ve yalnızca okuma amaçlıdır).

### Başlarken

1. Kurun ve oyuna girin. Çanta tuşunuz (`B`) artık Bag Forever'ı açar.
2. Her karakterle bir kez girip bankaya ve bir posta kutusuna uğrayın; böylece Bag Forever neleri taşıdıklarını öğrenir.
3. Bir eşyanın üzerine gelin ya da üst çubuktan **Tüm Karakterlerde Ara** penceresini açarak eşyayı bütün karakterlerinizde bulun.

**Komutlar:** `/bagf` (çanta), `/bagf banka` (banka), `/bagf posta` (posta kutusu & sayaçlar), `/bagf gorevtemizle` (eski görev eşyaları), `/bagf ara [sorgu]` (tüm karakterler), `/bagf duzenle`, `/bagf copsil`, `/bagf fiyat 1s`, `/bagf loot ac|kapat`, `/bagf onar ac|kapat`, `/bagf ayar`, `/bagf dil tr|en`, `/bagf yardim`. Tuş atamaları `Esc > Key Bindings > Bag Forever` altındadır. Tam **Türkçe ve İngilizce** arayüz.

### Geri bildirim

Hata ve öneriler: https://github.com/aktalaybilisim/BagForever/issues ya da bu sayfanın yorumları. Bir sorun olursa `/bagf log` son kaydedilen işlemleri ve hataları gösterir.

Bag Forever ücretsizdir. İşinize yaradıysa geliştirmeye [Buy Me a Coffee](https://buymeacoffee.com/plusworks) üzerinden destek olabilirsiniz.
