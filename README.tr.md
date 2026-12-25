<p align="center"><img src="media/BagForever_logo-400.png" alt="Bag Forever" width="220"></p>

# Bag Forever

Sürüm 0.5.5 · WoW Forever (1.60.1) & Classic Era (1.15.9) · [English README](README.md)

**Bütün çantaların tek pencerede, her karakterindeki her eşya tek aramada.**

Bag Forever çantalarını tek pencerede, bankanı ayrı bir pencerede toplar ve her karakterinin taşıdıklarını hatırlar: çanta, banka, üstündeki ekipman, posta ve altın. Bir eşyanın üzerine gelince kimde olduğunu görürsün; bir eşyayı bütün karakterlerinde birden arayabilir, bankanı ve diğer karakterlerinin çantalarını her yerden açabilirsin.

<p align="center"><img src="media/shot_bags.png" alt="Bag Forever çanta penceresi"></p>

## Özellikler

### Çanta ve banka
- **Tek çanta penceresi:** bütün çantaların tek bir ızgarada; kalite çerçeveleri, işaretli görev eşyaları, yeni gelen eşyalarda hafif altın parlama, satılabilir eşyalarda `BoE` / `BoU` etiketi ve akıllı arama kutusuyla.
- **Akıllı arama etiketleri:** çanta, banka ve *Tüm Karakterlerde Ara* kutularında eşya adı veya `#ID` yanında Türkçe ve İngilizce etiketlerle süz (`boe`/`satilabilir`, `bagli`, `yeni`, `gorev`, `eskigorev`, `bitengorev`, `cop`, `yesil`, `mavi`, `mor`, `ekipman`, `malzeme`, `>50s`, `!cop`).
- **Eski / tamamlanmış görev eşyası tespiti ve güvenli temizleme:** 3 katmanlı tespit (WoW Görev Günlüğü API + opsiyonel `QuestieDB` / `Questie` desteği + aktif hedef taraması) tamamlanmış veya bırakılmış görevlerden kalan eşyaları kırmızı/turuncu `×` ve tooltip görev adıyla işaretler; görev ödüllerini, kalıcı zindan/ışınlama araçlarını (*Goblin Transponder*, *Scepter of Celebras*, anahtarlar vb.), tekrar edilebilir görevleri, okunmamış görev başlatıcıları (`!`) ve günlüğündeki bir görevin hâlâ isteyebileceği her şeyi korur (kuşkuda kalınan eşya işaretlenmez). Çanta altındaki **`Görev (N)`** düğmesi veya `/bagf gorevtemizle` ile güvenli temizleme penceresini aç (her silme işlemi Blizzard tarzı onay penceresi ister, ayrıca **Sakla** koruma listesi vardır).
- **Renkli ve ayrılmış meslek çantaları:** Bitki (Herb), Maden (Mining), Deri / Yüzme (Skinning / Leatherworking — WoW Forever'ın başlangıç toplama çantaları dahil), Ruh (Soul), Büyüleme (Enchanting), Mühendislik (Engineering), Mücevher (Gem), Yazıt (Inscription), Balıkçılık (Tackle Box), Aşçılık (Cooking), Ok/Mermi, Malzeme (Reagent) ve Anahtarlık (Keyring) çantalarının her biri kendi rengiyle boyanır, ayrı bölümde gösterilir ve alttaki boş slot sayacında normal çantalardan ayrı sayılır.
- **Çanta çubuğu:** her çantanın boş yerini gösterir. Bir çantaya tıklayınca yalnızca onun yuvaları görünür; sürükleyerek ya da Shift + sağ tıkla değiştirir veya çıkarırsın. Keyring de çubuktan açılır.
- **Her yerden banka:** bankacıdayken banka penceresi canlıdır; başka her yerde son ziyaretinde orada olanları gösterir. Yeni banka çanta yuvasını pencereden satın alabilirsin. Blizzard'ın kendi banka penceresi için bankacıyı Shift'e basılı tutarak aç.
- **Satıcı, banka ve posta kutusuyla** birlikte açılır, Esc ile kapanır.
- **Minimap düğmesi:** sol tık çantayı, sağ tık bütün karakterlerde aramayı, Shift + sağ tık bankayı açar. Minimapin çevresinde sürükleyerek yerini değiştirirsin. Shift + sol tık düğmeyi gizler; `/bagf minimap` ya da Ayarlar'daki kutu geri getirir.

<p align="center"><img src="media/shot_bag_bar.png" alt="Çanta çubuğunda bir çantanın üzerine gelince boş yerleri görünür ve eşyaları parlar" width="52%"> <img src="media/shot_keyring.png" alt="Çantaların altında Keyring" width="43%"></p>

<p align="center"><img src="media/shot_bank_offline.png" alt="Bankacıdan uzaktayken çantanın yanında kayıtlı banka"></p>

### Bütün karakterlerin
- **Kendi ayarları:** her karakterin ayarları, pencere yerleri ve rezerve slotları kendine aittir. Yalnız dil ortaktır.
- **Her karakter için hatırlanır:** çanta, banka, üstündeki ekipman, gelen kutusundaki posta (kalan gün sayaçları ve ekli altınla), diğer karakterlerine gönderdiğin posta ve altın. Characters ve Posta düğmeleriyle herhangi bir karakterin çantasını, bankasını ya da posta kutusunu aç.
- **Posta kutusu ve canlı geri sayım:** zarf düğmesine tıkla ya da `/bagf posta` yaz; tek karakterin ya da bütün karakterlerin kayıtlı posta kutularını süresi en yakın olan en üstte olacak şekilde gör. İpuçları, arama ve sohbet kalan gün sayısını ve sürenin sonunda postanın iade mi edileceğini yoksa silineceğini mi gösterir; 3 günden az kalan posta olunca zarfta kırmızı nokta ve girişte uyarı çıkar.
- **İpuçlarında adetler:** çantandaki, bir görevdeki, bir meslek penceresindeki ya da sohbetteki bir eşyanın üzerine gelince hangi karakterde kaç tane olduğunu, nerede durduğunu (postadaki kalan günle birlikte) ve toplamı görürsün. Sayım bu realm ya da kendi tarafınla sınırlanabilir.
- **Search All Characters:** bir eşya adı ya da ID yaz, her eşleşmeyi her karakterdeki adediyle gör. Bir satıra tıklayınca o karakterde açılır, Shift + tık sohbete bağlantısını koyar.
- **Altın:** altınının üzerine gelince bütün karakterlerin altınını (postada bekleyen altınla birlikte) ve toplamı görürsün.

<p align="center"><img src="media/shot_bank_tooltip.png" alt="Bir eşyanın her karakterde çantada ve bankada kaç tane olduğunu gösteren ipucu"></p>

<p align="center"><img src="media/shot_search.png" alt="Search All Characters penceresi" width="47%"> <img src="media/shot_characters.png" alt="Characters düğmesi kayıtlı her karakteri altınıyla listeler" width="49%"></p>

<p align="center"><img src="media/shot_mailbox.png" alt="Canlı kalan gün sayaçlı çevrimdışı posta kutusu penceresi" width="52%"></p>

### Düzenleme, çöp ve loot
- **Düzenleme:** tek tıkla eşyalar türüne göre dizilir, yarım yığınlar birleşir, gri çöpler en alta iner. Eşyaları yine istediğin yere sürükleyebilirsin. Düzenleme düğmesine sağ tıklamak görsel sıralamayı açar ya da kapatır.
- **Rezerve slotlar:** Alt'a basılı tutup bir slota tıkla, slot rezerve olur. Rezerve slottaki eşya çanta penceresinden satılamaz, disenchant edilemez ve bankaya konamaz; bunun yerine uyarı çıkar. Asma kilit düğmesi korumayı açar (kapalı kilit) ve kapatır (açık kilit); farenle üzerine gelince rezerve slotlar parlar. Neyin engelleneceğini Ayarlar'dan seçersin. Olta, trinket ve yedek ekipman için birebir: rezerve slottan taktığın eşya üstündekiyle yer değiştirir, çift elli silahın çıkardığı off-hand de korunur. Eşyayı başka bir slota sürüklersen ya da oyunun kendi çanta düzenlemesi yerini değiştirirse kilidi de onunla gider.
- **Çöp satışı ve otomatik onarım:** satıcıyı açınca bütün gri eşyaları satar ve/veya ekipmanı otomatik onarır (ikisi de sen açana kadar kapalı).
- **Del Junk:** fiyat sınırının (0c ile 10s arası, `/bagf fiyat` ile istediğin değer) altındaki en ucuz gri eşyayı siler, her tıkta bir eşya.
- **Smart Loot** (sen açana kadar kapalı): fiyat sınırının altındaki gri eşyalar loot sırasında cesette kalır. Hepsini almak için Shift'e basılı tut. Loot penceresi ardından kendiliğinden kapanabilir.

Bag Forever yalnızca gri eşyaları satar ve siler, görev eşyalarına hiç dokunmaz ve bunu yalnızca sen isteyince yapar.

<p align="center"><img src="media/shot_sort.png" alt="Düzenleme düğmesi ve tıklamalarının yaptığı" width="52%"> <img src="media/shot_settings.png" alt="Bag Forever ayarları" width="43%"></p>

## Komutlar

| Komut | Türkçe karşılığı | Ne yapar |
|---|---|---|
| `/bagf` | | Çantayı aç/kapat |
| `/bagf bank` | `banka` | Bankayı aç/kapat (bankacıda canlı, başka yerde kayıtlı hali) |
| `/bagf mail [all]` | `posta` | Çevrimdışı posta kutusu penceresini kalan gün sayaçlarıyla aç |
| `/bagf search [isim]` | `ara` | Search All Characters'ı aç |
| `/bagf <eşya adı>` | | Bütün karakterlerdeki adetleri sohbete yaz |
| `/bagf gold` | `altin` | Her karakterin altınını yaz |
| `/bagf sort` | `duzenle` | Çantayı düzenle (banka için `/bagf duzenle banka`) |
| `/bagf reserve on\|off` | `rezerv ac\|kapat` | Rezerve slot korumasını aç ya da kapat |
| `/bagf deljunk` | `copsil` | Fiyat sınırının altındaki en ucuz gri eşyayı sil |
| `/bagf questclean` | `gorevtemizle` | Eski / tamamlanmış görev eşyası temizleme penceresini aç |
| `/bagf price 1s` | `fiyat` | Del Junk ve Smart Loot için fiyat sınırını ayarla |
| `/bagf loot on\|off` | `ac\|kapat` | Smart Loot'u aç ya da kapat |
| `/bagf repair on\|off` | `onar` | Satıcıda otomatik onarımı aç ya da kapat |
| `/bagf minimap [on\|off]` | `ac\|kapat` | Minimap düğmesini gizle ya da göster |
| `/bagf settings` | `ayar` | Ayarları aç |
| `/bagf cols 6-16` | `sutun` | Çanta sütun sayısını ayarla |
| `/bagf lang tr\|en` | `dil` | Arayüz dilini değiştir |
| `/bagf reset` | | Pencere konumlarını sıfırla |
| `/bagf log` | | Son hataları göster |
| `/bagf help` | `yardim` | Komutları listele |

`/bagforever` da `/bagf` ile aynı işi yapar. Çanta, banka, posta, arama, düzenleme ve Del Junk için tuş atamaları Esc > Key Bindings > Bag Forever altındadır.

## Kurulum

1. `BagForever-0.5.5.zip` dosyasını [sürümler](https://github.com/aktalaybilisim/BagForever/releases) sayfasından indir (ya da [CurseForge](https://www.curseforge.com/wow/addons/bag-forever)'dan kur).
2. `BagForever` klasörünü oyunun `Interface\AddOns\` klasörüne çıkar:
   - WoW Forever: `...\World of Warcraft\_forever_\Interface\AddOns\BagForever`
   - WoW Classic Era: `...\World of Warcraft\_classic_era_\Interface\AddOns\BagForever`
3. Oyunu başlat. Her karakterle bir kez girip bankaya ve bir posta kutusuna uğra, böylece Bag Forever neleri olduğunu öğrenir.

## Geliştirme

```powershell
cd tools\test
npm install   # yalnızca ilk sefer
npm test
npm run globals

# Sürüm zip'ini oluştur (.release\BagForever-0.5.5.zip)
powershell -NoProfile -File tools\package.ps1
```

## Lisans

MIT, bkz. [LICENSE](LICENSE).
