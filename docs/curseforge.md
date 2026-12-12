# Bag Forever

**All your bags in one window, and every item on every character one search away.** For WoW Forever (1.60.1) and WoW Classic Era (1.15.9).

Bag Forever puts your bags in one window and your bank in another, and remembers what each of your characters carries: bags, bank, equipped gear, mail and gold. Hover an item to see who has it, search for it on all your characters at once, or open your bank and your alts' bags from anywhere.

## What it does

- **One bag window**: all your bags in one grid, with quality borders, quest items marked (with crisp native `!` on unread quest starters), subtle golden glow on newly acquired items, `BoE` / `BoU` badges on unbound gear, and a smart search box (supports tags like `boe`, `bound`, `new`, `quest`, `oldquest`, `donequest`, `junk`, `green`, `blue`, `epic`, `equip`, `reagent`, `>50s`, and `!` exclusions). The bag bar at the bottom shows each bag's free slots; click a bag to see only its slots, drag it or Shift + right-click it to swap or take it off. The Keyring opens from the bar too.
- **Completed & stale quest item cleanup**: 3-layer detection (WoW Quest Log API + optional `QuestieDB` / `Questie` bridge + active quest objective scan) marks leftover quest items from completed or abandoned quests with a red/orange `×` and tooltip quest name, while protecting quest rewards, permanent tools/keys (*Goblin Transponder*, *Scepter of Celebras*, etc.), repeatable quests, and unread quest starters. Open the safe cleanup window via the contextual **`Quest (N)`** button or `/bagf questclean` (every deletion asks for a Blizzard-style confirmation popup, plus a **Keep** ignore list).
- **Color-coded profession & specialty bags**: Herb, Mining, Skinning / Leatherworking (including WoW Forever's Apprentice gathering satchels), Soul, Enchanting, Engineering, Gem, Inscription, Fishing, Cooking, Quiver, Ammo, Reagent, and Keyring bags each get distinct slot tints, colored dividers, and separate free-slot badges in the footer so profession space is never mistaken for normal bag space.
- **Bank anywhere**: at the banker the bank window is live; anywhere else it shows what was there on your last visit. You can buy a new bank bag slot from the window. Hold Shift when you open the banker to get Blizzard's own bank window instead.
- **All your characters**: bags, bank, equipped gear, mail in your inbox (with expiry timers and attached gold), mail you sent to your alts, and gold are remembered for every character. Open any alt's bags, bank or mailbox with the Characters and Mail buttons.
- **Mailbox viewer & live countdowns**: click the envelope button or type `/bagf mail` to inspect one character's or all characters' cached mailboxes, sorted soonest expiring first. Tooltips, search and chat show how many days remain and whether expired mail returns to the sender or is deleted; a red alert dot and login notice warn when mail expires within 3 days.
- **Counts in tooltips**: hover an item in your bags, a quest, a trade skill or a chat link to see how many each character has, where (including remaining mail days), and the total.
- **Search All Characters**: type an item name or ID and see every match with its count on each character. Click a row to open it on that character, Shift + click to link it in chat. `/bagf silk` prints the same in chat.
- **Gold**: hover your gold to see every character's gold (plus uncollected gold waiting in mail) and the total.
- **Sort**: one click sorts by item type and fills up part stacks, with gray junk at the bottom. You can still drag items where you want them.
- **Junk & auto-repair**: optionally sell all gray items and/or repair gear automatically when you open a vendor (both off until you turn them on), plus a Del Junk button that deletes your cheapest gray item below a price limit you pick (0c to 10s), one item per click.
- **Smart Loot** (off until you turn it on): gray items worth less than your price limit stay in the corpse when you loot. Hold Shift to loot everything. The loot window can close by itself afterwards.
- **Opens with the vendor, the bank and the mailbox**, closes with Esc. Key bindings for bags, bank, mailbox, search, sort and Del Junk, and a minimap button.

## What it does not do

- It sells and deletes only gray items, never quest items, and only when you ask: selling when you turn it on, deleting when you click Del Junk.
- It cannot read a character you are not logged in on. Each character's bags are saved when you play it, its bank when you visit a banker, its mail when you open a mailbox.
- It does not bundle other addons or libraries.

## Getting started

1. Install and log in. Your bag key (B) now opens Bag Forever.
2. Log in once on each character and visit the bank and a mailbox, so Bag Forever knows what they have.
3. Hover an item, or open Search All Characters from the top of the bag window, to find it on every character.

`/bagf` opens the bags, `/bagf help` lists the commands, and the Settings button at the top of the window holds the options. The interface is in English and Turkish (`/bagf lang en`, `/bagf lang tr`).

## Feedback

Bugs and ideas: https://github.com/aktalaybilisim/BagForever/issues. If something goes wrong, `/bagf log` shows the last errors.

---

## Türkçe

**Bütün çantalarınız tek pencerede, her karakterinizdeki her eşya tek aramada.** WoW Forever (1.60.1) ve WoW Classic Era (1.15.9) için.

Bag Forever çantalarınızı tek pencerede, bankanızı ayrı bir pencerede toplar ve her karakterinizin taşıdıklarını hatırlar: çanta, banka, üstündeki ekipman, posta ve altın. Bir eşyanın üzerine gelince kimde olduğunu görürsünüz; bir eşyayı bütün karakterlerinizde birden arayabilir, bankanızı ve diğer karakterlerinizin çantalarını her yerden açabilirsiniz.

### Neler yapar

- **Tek çanta penceresi**: bütün çantalarınız tek bir ızgarada; kalite çerçeveleri, işaretli görev eşyaları (okunmamış görev başlatıcılarda net `!` işareti), yeni gelen eşyalarda hafif altın parlama, satılabilir eşyalarda `BoE` / `BoU` etiketi ve akıllı arama kutusuyla (`boe`, `bagli`, `yeni`, `gorev`, `eskigorev`, `bitengorev`, `cop`, `yesil`, `mavi`, `mor`, `ekipman`, `malzeme`, `>50s`, `!cop`). Alttaki çanta çubuğu her çantanın boş yerini gösterir; bir çantaya tıklayınca yalnızca onun yuvaları görünür, sürükleyerek ya da Shift + sağ tıkla değiştirir veya çıkarırsınız. Keyring de çubuktan açılır.
- **Eski / tamamlanmış görev eşyası tespiti ve güvenli temizleme**: 3 katmanlı tespit (WoW Görev Günlüğü API + opsiyonel `QuestieDB` / `Questie` desteği + aktif görev hedef taraması) tamamlanmış veya bırakılmış görevlerden kalan eşyaları kırmızı/turuncu `×` ve tooltip görev adıyla işaretler; görev ödüllerini, kalıcı zindan/ışınlama araçlarını (*Goblin Transponder*, *Scepter of Celebras*, anahtarlar vb.), tekrar edilebilir görevleri ve okunmamış görev başlatıcıları korur. Çanta altındaki **`Görev (N)`** düğmesi veya `/bagf gorevtemizle` ile güvenli temizleme penceresini açın (her silme işlemi Blizzard tarzı onay penceresi ister, ayrıca **Sakla** koruma listesi vardır).
- **Renkli ve ayrılmış meslek çantaları**: Bitki (Herb), Maden (Mining), Deri / Yüzme (Skinning / Leatherworking — WoW Forever başlangıç toplama çantaları dahil), Ruh (Soul), Büyüleme (Enchanting), Mühendislik (Engineering), Mücevher (Gem), Yazıt (Inscription), Balıkçılık, Aşçılık, Ok/Mermi, Malzeme (Reagent) ve Anahtarlık çantalarının her biri kendi rengiyle boyanır, ayrı bölümde gösterilir ve alttaki boş slot sayacında normal çantalardan ayrı sayılır.
- **Her yerden banka**: bankacıdayken banka penceresi canlıdır; başka her yerde son ziyaretinizde orada olanları gösterir. Yeni banka çanta yuvasını pencereden satın alabilirsiniz. Blizzard'ın kendi banka penceresi için bankacıyı Shift'e basılı tutarak açın.
- **Bütün karakterleriniz**: her karakterin çantası, bankası, üstündeki ekipman, gelen kutusundaki posta (kalan gün sayaçları ve ekli altınla), diğer karakterlerinize gönderdiğiniz posta ve altını hatırlanır. Characters ve Posta düğmeleriyle herhangi bir karakterin çantasını, bankasını ya da posta kutusunu açın.
- **Posta kutusu ve canlı geri sayım**: zarf düğmesine tıklayın ya da `/bagf posta` yazın; tek karakterin ya da bütün karakterlerin kayıtlı posta kutularını süresi en yakın olan en üstte olacak şekilde görün. İpuçları, arama ve sohbet kalan gün sayısını ve sürenin sonunda postanın iade mi edileceğini yoksa silineceğini mi gösterir; 3 günden az kalan posta olunca zarfta kırmızı nokta ve girişte uyarı çıkar.
- **İpuçlarında adetler**: çantanızdaki, bir görevdeki, bir meslek penceresindeki ya da sohbetteki bir eşyanın üzerine gelince hangi karakterde kaç tane olduğunu, nerede durduğunu (postadaki kalan günle birlikte) ve toplamı görürsünüz.
- **Search All Characters**: bir eşya adı ya da ID yazın, her eşleşmeyi her karakterdeki adediyle görün. Bir satıra tıklayınca o karakterde açılır, Shift + tık sohbete bağlantısını koyar. `/bagf silk` aynısını sohbete yazar.
- **Altın**: altınınızın üzerine gelince bütün karakterlerin altınını (postada bekleyen altınla birlikte) ve toplamı görürsünüz.
- **Düzenleme**: tek tıkla eşyalar türüne göre dizilir, yarım yığınlar birleşir, gri çöpler en alta iner. Eşyaları yine istediğiniz yere sürükleyebilirsiniz.
- **Çöp ve otomatik onarım**: satıcıyı açınca bütün gri eşyaları satar ve/veya ekipmanı otomatik onarır (ikisi de siz açana kadar kapalı); Del Junk düğmesi seçtiğiniz fiyat sınırının (0c ile 10s arası) altındaki en ucuz gri eşyayı siler, her tıkta bir eşya.
- **Smart Loot** (siz açana kadar kapalı): fiyat sınırınızın altındaki gri eşyalar loot sırasında cesette kalır. Hepsini almak için Shift'e basılı tutun. Loot penceresi ardından kendiliğinden kapanabilir.
- **Satıcı, banka ve posta kutusuyla birlikte açılır**, Esc ile kapanır. Çanta, banka, posta, arama, düzenleme ve Del Junk için tuş atamaları, bir de minimap düğmesi var.

### Neleri yapmaz

- Yalnızca gri eşyaları satar ve siler, görev eşyalarına hiç dokunmaz; bunu da yalnızca siz isteyince yapar: satışı siz açınca, silmeyi Del Junk'a tıklayınca.
- O an oynamadığınız bir karakteri okuyamaz. Her karakterin çantası onu oynarken, bankası bankacıya uğrayınca, postası posta kutusunu açınca kaydedilir.
- Başka eklenti ya da kütüphane içermez.

### Başlarken

1. Kurun ve oyuna girin. Çanta tuşunuz (B) artık Bag Forever'ı açar.
2. Her karakterle bir kez girip bankaya ve bir posta kutusuna uğrayın, böylece Bag Forever neleri olduğunu öğrenir.
3. Bir eşyanın üzerine gelin ya da çanta penceresinin üstünden Search All Characters'ı açın, eşyayı bütün karakterlerinizde bulun.

`/bagf` çantaları açar, `/bagf help` komutları listeler, ayarlar pencerenin üstündeki Settings düğmesindedir. Arayüz İngilizce ve Türkçedir (`/bagf lang en`, `/bagf lang tr`).

### Geri bildirim

Hata ve öneriler: https://github.com/aktalaybilisim/BagForever/issues. Bir sorun olursa `/bagf log` son hataları gösterir.
