# Noob Ducky: tasarım

Sıra tabanlı, 1'e 1, 3D tavuk düellosu. Hedef: Android ve iOS.
Oynanabilir web denemesi: `prototype/index.html` (görünüm ve his için referans).

## Oyun kuralı: "Yürü ya da Uç"

- 6x6 tahta. Dört karede **saman balyası** durur, oraya basılamaz (32 kare kalır). Balyalar her maçta başka yere konur ve maç boyunca yerinde kalır; sunucu seçer, iki oyuncu aynı tahtayı görür. İkisi rastgele, diğer ikisi merkeze göre karşılarındadır, böylece tahta iki tarafa da eşittir ve hiçbir kare sıkışıp kalmaz (`Bales`). 25 Aralık 2026'da göletin yerine tahta, ördeğin yerine tavuk geldi; kural aynı kaldı.
- Sırası gelen tavuk ya **yürür** (8 yönde 1 kare) ya da **uçar** (düz çizgide tam 3 kare, aradakilerin üstünden geçer).
- Kalktığı kareye yumurta bırakır, oraya bir daha basılamaz.
- Rakibin üstüne konan raundu kazanır: **GÜM!** Hamlesi kalmayan kaybeder.
- 2 raunt alan maçı kazanır. İlk başlayan rastgele seçilir, sonra her rauntta değişir.
- Tavuklar merkeze göre simetrik başlar ve ilk hamlede birbirine ulaşamaz.
- Hamle süresi 10 saniye. Süre dolarsa sunucu oynar; üst üste 3. kez dolarsa maç hükmen kaybedilir. Bağlantısı kopan oyuncu için de aynı kural geçerli.

Neden bu kural: botların 3.000 maçında ilk başlayan %54 kazandı, rauntlar ortalama 25 hamle sürdü, üçte biri çarpmayla bitti. Satrançtaki L hamlesinde ise çarpma hakkı hep tek oyuncuda kalıyordu.

### Boss'lar

İki oyuncu oynarken tahtada bir de boss vardır ve ikisinin de işini zorlaştırır. Bot, arkadaş ve online maçlarda çıkar; **dereceli maçta yoktur**. Bir maçın rauntlarında sırayla başka bir boss gelir.

| Boss | Görünüşü | Ne yapar | Tahtaya etkisi |
|---|---|---|---|
| Kurbağa Kral (`frog`) | Mor, taçlı, asık suratlı kurbağa | Tavuk gibi 1 kare yürür ya da düz 3 kare uçar, bir kareye atlar; uçarken üstünden geçtiği iki kare de tehlikelidir | Kalktığı kare kırılır |
| Kızgın Boğa (`bull`) | Kızıl kahve, beyaz boynuzlu, altın burun halkalı | Sekiz yönden birine, çaprazlar dahil, sonuna kadar koşar, saman balyası onu durdurur; o çizgideki her kare tehlikelidir. Başka yolu varken geldiği yere geri koşmaz | Hiçbir şey kırmaz |
| Köstebek (`mole`) | Sarı baretli, pembe pençeli, toprak yığınında | Toprağa girer, boş bir kareden çıkar; o kare ve dört yanı tehlikelidir | Girdiği yer çukur olur |
| Kara Karga (`crow`) | Lacivert, kırmızı atkılı, tahtanın arka kenarında durur | Tahtada yer tutmaz, iki kareye taş düşürür | Taş düşen iki kare kırılır |

- Hepsi vuracağı kareleri önceden **mor karelerle** gösterir, üstlerinde kalan hamle sayısı yazar. İki tavuk da birer hamle yapınca vurur ve yeni hedefini seçer; seçebiliyorsa bir tavuğun gidebileceği yeri seçer.
- Mor karede duran, yani boss'un geçtiği yolda kalan raundu kaybeder; yalnızca kalkan kurtarır. İkisi birden yakalanırsa son oynayan kaybeder, çünkü tehlikeyi en son o gördü. Boss'un üstüne konulamaz.
- Rakibin üstüne konmak boss'tan önce sayılır: hamle raundu bitirirse boss vurmaz.
- Orta botların boss başına 600 rauntunda (`TestBossesAreFair`; ilk başlayanın payı %40 ile %60 arasında kalmak zorundadır):

| Boss | İlk başlayan kazandı | Ortalama hamle | Boss'un bitirdiği raunt |
|---|---|---|---|
| Kurbağa Kral | %53 | 14 | %8 |
| Kızgın Boğa | %58 | 16 | %18 |
| Köstebek | %53 | 13 | %27 |
| Kara Karga | %54 | 11 | %41 |

Bu sayılar tahtada güçler varken ölçüldü. Boğa önceden yalnızca satır ve sütun boyunca, hep sonuna kadar koştuğu için tahtanın kenarında kalıyor, koşularının %39'unda geldiği yere dönüyordu. Şimdi koşularının %40'ı çapraz (`TestBullGoesEverywhere`).

Karga üç taş atınca ilk başlayan %61 kazanıyordu, bu yüzden iki taş atar.

### Güçler

Tahtada güçler belirir (`Drop`), üstüne konan alır. Dereceli maçta boss gibi bunlar da **yoktur**: lig puanı şansa bağlı olmasın.

| Güç | Görünüşü | Ne yapar |
|---|---|---|
| Altın kanat (`wings`) | Altın tüylü bir çift kanat, alanın sırtına takılır | Bir kez her yöne, çapraz dahil, 1 ile 3 kare arası uçar. Normal bir hamle onu harcamaz |
| Kalkan (`shield`) | Mavi beyaz şövalye kalkanı; alan yanında taşır, açılınca çevresinde enerji kubbesi olur | Tavukta bekler, ilk tehlikede kendiliğinden açılır: rakip üstüne konabilecekken ya da boss vururken. Açılınca tavuğun bir sonraki hamlesine kadar, yani **bir el**, ne rakip ne boss zarar verebilir; sonra biter. Boss vurursa altındaki kare sağlam kalır, boss geri seker |
| Mısır (`corn`) | Yapraklı koçan | Hemen bir hamle daha yapar. Boss bu hamleyi saymaz, çünkü rakip daha cevap vermedi |

- Raunt bir güçle başlar, her 4 hamlede bir yenisi gelir, tahtada en çok 2 tane durur. Olabiliyorsa iki tavuğun da hemen ulaşamayacağı bir kareye konur.
- Boss güç duran bir karede durmaz; karganın taşı düştüğü karedeki gücü yok eder.
- Hareket kuralı değişmedi: kanat, tek hamlelik bir istisnadır.

### Karelerdeki işaretler

Yuvarlak halka yoktur, ışık karenin kendisine oturur (`app/mark.gd`, `app/shaders/mark.gdshader`):

| İşaret | Görünüşü |
|---|---|
| Yürü | Mavi kare, köşe çizgileri, gidilecek yöne bakan tavuk ayak izi |
| Uç | Altın sarısı kare, köşe çizgileri, kanat |
| GÜM! | Kırmızı, hızlı atan kare; rakibin başının üstünde kırmızı rozet |
| Boss yolu | Mor kapalı çerçeve; oklar boğanın koştuğu, kurbağanın uçtuğu yöne ya da köstebeğin çıktığı yerden dışarı akar |
| Boss'un ineceği yer | Mor kapalı çerçeve, içe kapanan kareler |

Tehlikeli kareye gidilebiliyorsa hamle işareti küçülür, mor çerçeve çevresinde görünür kalır. Konunca karelerin kenarları dışa doğru parlayıp söner.

### Ses

`app/sound.gd` çalar, dosyaları `python3 app/tools/sounds.py` üretir. Hayvan, kanat, vuruş ve taş sesleri bigsoundbank.com'daki CC0 kayıtlardan kesilir (liste `app/sounds/LICENSE.txt`); kalanı kodla üretilen hışırtıdır. Müzik, ezgi, çan ve düğme sesi yoktur (Beko, 2026-12-25 ve 26): yalnızca hayvanların ve eşyaların çıkardığı sesler duyulur. Ses profildeki **Ayarlar** sekmesinden ya da maçtaki hoparlör düğmesinden kapatılır; seçim telefonda saklanır.

### Kazanma sahnesi

Maç bitince tahta kapanır, kutlama alanı açılır: kazanan yüksek kürsüde, üstünde taç, arkasında ışık ve konfeti; kaybeden alçak kürsüdedir (`app/stage.gd`). Telefon az hareket istiyorsa konfeti yağmaz.

Kaybeden tavuğun kafasına bir yumurta düşer ve kırılır; şapkası varsa önce o uçar (`Chicken.egg`, `models/splat.scn`). Son raunt dışında hamlesi kalmadığı için kaybeden tavuğun başına da tahtada aynı şey gelir.

## Değişebilen tavuk ve kozmetikler

Kural: **kozmetik yalnızca görünüştür**, oyunu etkilemez.

Tavuk tek parça model değildir, yuvalardan oluşur:

| Yuva | Ne değişir |
|---|---|
| `chicken` | Tavuğun kendisi (başka bir tavuk modeli) |
| `color` | Gövde ve kanat rengi |
| `hat` | Şapka |
| `neck` | Boyun aksesuarı |
| `splash` | GÜM! efekti |
| `theme` | Oyunun teması: ekranlar, yazı tipi, tahta ve bahçe renkleri. Yalnızca seçen görür |
| `versus` | VS ekranındaki arka plan. Herkes kendi yarısını seçer, rakip de görür |

- Liste `config/cosmetics.json` içindedir. Yeni eşya veya yeni yuva (örneğin uçuş izi) oraya eklenir, sunucu kodu değişmez.
- Sunucu seçimi listeden doğrular ve iki oyuncunun görünümünü maç bilgisiyle gönderir.
- **Her tavuk modelinin uyması gereken şartlar:**
  - Bağlantı noktaları: `socket_hat`, `socket_neck`. İbik `comb` adlı parçadır, şapka takılınca gizlenir.
  - Malzeme adları: `body`, `wing` (renk bunlara uygulanır).
  - Animasyon adları: `idle`, `walk` (1 kare yürüme), `hop` (yandaki rakibin üstüne atlama), `fly`, `land`, `fall`, `wet`, `win`, `sad`. `wet` tahtadan düştükten sonraki halidir: tavuk baş aşağı, ayakları yukarıda; `fall` bu duruşta biter.
  - Bu şartları `app/tests/check.gd` denetler.
- Uygulamada her eşya bir sahnedir: `app/cosmetics/<yuva>/<id>.scn`. Renk yalnızca listedeki iki değerdir.
- **VS arka planı** bir gölgelendiricidir: `app/cosmetics/versus/<id>.gdshader`. Listedeki `ink`, üstündeki yazının rengidir. 2'si herkesindir (Güneş Işınları, Su Halkaları), 4'ü satılıktır. Bota karşı maçtan önce de 3 saniye görünür; mağazada ve profilde dokununca tam ekran açılır.
- Şapkalar bir kez yapılır, bu şartlara uyan her tavuğa takılır. Büyük kafalı bir tavuk için ölçek, bağlantı noktasında ayarlanır.

## Temalar

Üç tema herkesindir, oyuncu profilinden değiştirir: **Güneşli Bahçe**, **Fener Gecesi**, **Nilüfer Bahçesi**. Tavuklar temayla değişmez.

- Renkler, kutu biçimleri ve yazı tipleri `app/look.gd` içindedir. Ekranlar renk yazmaz, temadan alır.
- Her temanın ana menüsü ayrı bir sahnedir: `app/cosmetics/theme/<id>.tscn`.
  - Bir düğmenin nereye gittiğini `go` bilgisi söyler: `ranked`, `online`, `friend`, `bot`, `board`, `profile`, `shop`.
  - `Name` ve `Rank` yazıları zorunlu, `Face` ve `Bar` isteğe bağlıdır.
- Bu şartları `app/tests/check.gd` denetler.
- Tema renkleri tek seferde değişir (`Look.paint`): her değişiklik ayrı bildirilirse bütün ekranlar yeniden çizilir ve telefon donar.
- Fener Gecesi'nin fenerleri ışık kaynağı değildir, yalnızca parlak görünür. Ek ışıklar telefona pahalıdır.

### Görüntü

Uygulama Compatibility (OpenGL) ile çizer. [Godot'nun listesine](https://github.com/godotengine/godot-docs/blob/4.7/tutorials/rendering/renderers.rst) göre hacimsel sis ve ekran yansıması burada yoktur; ışık geçirgenliğinin yalnızca sade bir hali vardır. Karşılıkları:

| Başlık | Nasıl yapıldı |
|---|---|
| Texture | Ahşap, boyalı tahta, çatı, çim, ağaç kabuğu ve saman gerçek yüzey fotoğraflarından gelir (`app/textures`); taş ve tüy `app/tools/bake.gd` içinde üretilir |
| Shadow | Tek güneş gölgesi ve SSAO; çalı, ot ve tüylerin dibi köşe renkleriyle, eşyaların altındaki çim `ground.res` ile koyulaşır |
| Normal map | Bütün bu yüzeyler |
| Subsurface scattering | Yerine `backlight` ve kenar ışığı: yaprak, tüy, kumaş |
| Planar reflection, water caustics | Su kalkınca ikisi de kaldırıldı |
| Volumetric fog | Yerine saydam ışık huzmeleri (`shafts.gdshader`) ve uzaklık sisi |
| Emissive bloom | `Environment` parlaması; 1'den parlak renkler parlar: kurbağanın atlayış yolu, fenerler |

120 karenin ortalaması saniyede 40 karenin altında kalırsa `main.gd` sırayla SSAO, parlama ve huzmeleri, sonra çözünürlüğü azaltır.

**Hazır malzemeler** kalkan dışında [Poly Haven](https://polyhaven.com/license)'dan gelir ve CC0'dır: ticari kullanım serbesttir, isim yazmak gerekmez. Listesi `app/textures/LICENSE.txt` içindedir; `app/tools/assets.py` indirir ve telefona göre küçültür. Fıçı, kova, sepet, sandık, sulama kabı, merdiven, kütük ve elma da oradandır (`app/tools/props`). Tavuk, boss'lar, kümes ve ağaçlar bizimdir: tavuğun tüyleri tek tek dizilir (`coat`, `cover`). Kalkan modeli Kay Lousberg'in [KayKit Adventurers](https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0) paketindendir (CC0; kırmızısını maviye çevirdik). Enerji kubbesi nojoule'ün [energy-shield](https://github.com/nojoule/energy-shield) gölgelendiricisidir (MIT, lisansı `app/addons/nojoule-energy-shield` içinde): ticari kullanım serbesttir, lisans metni oyunla birlikte durmalıdır.

## İfadeler ve sohbet

- Maçta 8 tavuk yüzünden biri gönderilir, tavuğun üstünde belirir. Liste iki yerdedir: `internal/match/talk.go` ve `app/talk.gd`; resimler `app/emotes/`. Bota da gönderilir, bot bazen karşılık verir.
- Yazılı sohbet yalnızca iki insan arasındadır. En çok 80 karakter; oyuncu başına arka arkaya 4, sonra 1,5 saniyede bir ileti.
- **Yazışma yalnızca maç odasının belleğindedir**, veritabanına ve kayıtlara yazılmaz. Maç bitince iki ekrandan da silinir. Sunucu onu, son anda yazılan da şikâyet edilebilsin diye oda kapanana kadar (1 dakika) tutar.
- Küfür, link ve telefon numarası yıldızlanır (`internal/words`). Aynı liste kötü kullanıcı adlarını ve profil isimlerini reddeder.
- **Engelle:** o maçta konuşma biter, iki oyuncu bir daha rastgele eşleşmez. Arkadaş odasında karşılaşırlarsa sohbet kapalıdır. Engel profildeki "Engellediklerim" listesinden kalkar.
- **Şikâyet et:** oyuncuyu engeller ve o maçın yazışmasını 90 gün saklar.
- Sohbeti ilk açan oyuncu kuralları kabul eder. Kural kabulü, süzgeç, şikâyet, engelleme ve uygulamadan hesap silme mağazaların şartıdır ([Google Play](https://support.google.com/googleplay/android-developer/answer/9876937), [App Store 1.2 ve 5.1.1](https://developer.apple.com/app-store/review/guidelines/)).

### Şikâyetler

Yeni şikâyet `ORDEK_REPORTS_TO` adresine mail olarak haber verilir. Mağazalar makul sürede bakılmasını bekler. Bakmak ve gerekirse sohbeti kapatmak için:

```sql
SELECT r.id, r.created_at, p.username AS reported, r.talk FROM reports r JOIN players p ON p.id = r.reported_id ORDER BY r.id DESC;
UPDATE players SET muted = true WHERE username = '…'; -- ifade gönderebilir, yazamaz
```

## Gelir

Karar 25 Aralık 2026'da verildi. Cüzdan, Ekmek kırıntısı ve mağaza ekranı hazır; İnci satışı, reklamlar ve reklamsız paket mağaza hesaplarını bekliyor.

- **İki para:** *Ekmek kırıntısı* (oyun parası) oynayarak ve ödüllü reklamla kazanılır. *İnci* (özel para) yalnızca gerçek parayla satılır.
- **Kazanç:** kazanan 20, kaybeden 8 Ekmek kırıntısı alır, 24 saatte en çok 300. Maçı bırakan ya da süresi üç kez dolan almaz. Online'da gelen bota karşı da kazanılır; menüdeki bot maçı telefonda oynandığı için kazandırmaz. Sayılar `config/cosmetics.json` içinde, `earn` altındadır.
- **Kozmetikler** İnci ile alınır, satılık VS arka planları dahil. Birkaç basit eşya Ekmek kırıntısıyla alınır: şimdilik dört tavuk rengi, 300 ile 600 arası. Her eşyanın para birimi (`currency`) ve fiyatı (`price`) `config/cosmetics.json` içinde durur; İnci fiyatları satış başlayana kadar taslaktır. Dosya değişince uygulamadaki kopyası da değişir ve sunucu yeniden başlatılır.
- **Ödüllü reklam:** oyuncu isterse izler, Ekmek kırıntısı alır.
- **Geçiş reklamı:** 5 maçta bir, yalnızca maç bittikten sonra. Sayı sunucu ayarıdır, sürüm çıkmadan değişir.
- **Reklamsız paket:** İnci ile bir kez alınır, geçiş reklamını kaldırır. Ödüllü reklam isteğe bağlı kalır.
- **Satılmaz:** maçı ya da ligi etkileyen hiçbir şey.

Sunucuda (`internal/store/wallet.go`):

- Cüzdan sunucudadır, uygulama yalnızca gösterir. Her artış ve azalış bir deftere yazılır (`wallet_entries`: oyuncu, para birimi, miktar, sebep, tekil kaynak kimliği); bakiye `players` tablosundadır ve defterin toplamıyla tutar.
- Tekil kaynak kimliği aynı ödemenin ya da aynı reklam ödülünün iki kez yazılmasını engeller.
- Eşya alımı tek veritabanı işlemidir: bakiye denetlenir, düşülür, `player_items` satırı eklenir.
- İnci ancak mağaza makbuzu sunucuda doğrulanınca, reklam ödülü ancak reklam ağının sunucuya imzalı bildirimiyle yazılır. İade edilen ödeme geri düşülür.

## Yaklaşımlar

**Motor**
- **Godot 4.7 (seçildi):** `pirateria-godot` ile aynı araçlar. Sahne dosyaları metin olduğu için depoda okunup değiştirilebilir.
- Unity: hazır 3D paketi çok, ama projede yeni bir araç seti demek.
- Flutter: 3D için uygun değil, elendi.

**Reklam ve satın alma (Godot)**
- Ödüllü reklam: [Poing Studios AdMob](https://github.com/poingstudios/godot-admob-plugin), Android ve iOS.
- Satın alma: [godot-iap](https://store.godotengine.org/asset/hyodotdev/godot-iap/), Google Play Billing ve StoreKit 2. Eklenti iOS 17 ve üstünü istiyor.
- Sunucu doğrulaması: `pirateria-godot` içindeki `purchase` ve `admob` paketleri örnek alınır.
- **Erken kontrol:** oyunun kalanı yapılmadan önce ikisi gerçek bir Android telefonda ve iPhone'da test ürünü ve test reklamıyla denenir. Takılırsa motor kararı o noktada yeniden konuşulur.

**Canlı bağlantı**
- **HTTP yayını (SSE) + POST (seçildi):** sunucu her değişiklikte maçın tam halini gönderir. Kopan oyuncu yeniden bağlanınca kaldığı yerden görür. Go'nun standart kütüphanesi yeter.
- WebSocket: sıra tabanlı oyunda ek fayda getirmiyor, bir bağımlılık ekliyor.

## Sunucu

- Kurallar `internal/duel` içinde, dış dünyaya dokunmaz.
- Odalar ve süreler `internal/match`, HTTP `internal/api`.
- Son sözü sunucu söyler; uygulama yalnızca niyet gönderir (`seq` + hedef kare).
- Maç bilgisindeki `boss` hangi boss olduğunu (`kind`), yerini (`at`, tahtada değilse -1), vuruştan sonra duracağı yeri (`goal`), vuracağı kareleri (`danger`, boşsa daha seçmedi), kaç hamle sonra vuracağını (`wait`) ve boss'ların kırdığı kareleri (`broken`) söyler. Vuruş izlenirken hamle süresi işlemez.
- `items` tahtadaki güçlerdir (`kind`, `at`); `bales` saman balyalarının kareleridir; `shield` her koltuğun kalkanıdır (0 yok, 1 bekliyor, 2 açık), `wings` kanadının olup olmadığıdır.

| Çağrı | İş |
|---|---|
| `POST /v1/auth/code` | E-postaya kayıt (`signup`) ya da yeni şifre (`reset`) kodu yollar |
| `POST /v1/auth/register`, `/login`, `/reset` | Kayıt, giriş, yeni şifre; oturum anahtarını verir |
| `POST /v1/auth/with/{google,apple}` | Google ya da Apple kimlik belgesiyle giriş ve kayıt |
| `POST /v1/auth/logout` | Oturumu kapatır |
| `GET /v1/me` | Profil: isim, görünüm, sahip olunanlar, lig, maç sayıları |
| `PUT /v1/me` | İsmi ve görünümü değiştirir |
| `DELETE /v1/me` | Hesabı ve ona ait her şeyi siler; onay için kullanıcı adı yazılır |
| `GET /v1/blocks`, `DELETE /v1/blocks/{ad}` | Engellenenler; engeli kaldırma |
| `POST /v1/shop` | Bir eşyayı (`slot`, `id`) listedeki fiyatıyla alır |
| `GET /v1/leaderboard` | Dünya sıralamasının ilk 100'ü |
| `GET /j/{kod}` | Davet linkinin sayfası |
| `GET /v1/cosmetics` | Kozmetik listesi |
| `POST /v1/rooms` | `mode`: `friend` oda açar, `online` ve `ranked` rakip arar, `bot` sunucuda bot maçı başlatır |
| `POST /v1/rooms/{kod}/join` | Arkadaşın odasına girer |
| `GET /v1/rooms/{kod}/stream` | Maçı canlı izler |
| `POST /v1/rooms/{kod}/moves` | Hamle yapar |
| `POST /v1/rooms/{kod}/say` | Yazı (`text`) ya da ifade (`emote`) gönderir |
| `POST /v1/rooms/{kod}/block`, `/report` | Rakibi engeller; sohbeti şikâyet eder |
| `POST /v1/rooms/{kod}/leave` | Bırakır; maç başladıysa hükmen kaybedilir |

## Oyuncu ve ligler

- Oyuncular PostgreSQL'de durur (`internal/store`), şema sunucu açılırken güncellenir.
- Bota karşı hesapsız oynanır. Online, arkadaş ve dereceli maç hesap ister.
- Hesapta iki isim vardır: **kullanıcı adı** tavuğun adıdır, benzersizdir ve rakipler onu görür; **profil ismi** serbesttir.
- Dünya sıralaması herkes için tektir: önce lig, sonra puan, sonra galibiyet. Eşitler aynı sırayı paylaşır. Bir oyuncunun sırası bellekteki puan dağılımından bulunur; başkalarının puanı en çok 10 saniye eskidir (`internal/store/ladder.go`).
- İnsanlar arasındaki ve online bot maçı 5 saniyelik geri sayımla başlar; ekranda iki tavuk, adları ve sıraları, dereceli maçta ligleri görünür.
- Başlangıç eşyaları herkesindir. Satın alınanlar `player_items` tablosunda durur ve yalnızca sahibi giyebilir.
- Ligler: Bronz, Gümüş, Altın, Platin, Elmas. Kurallar ve sayılar `internal/league` içinde:
  - Galibiyet +25, mağlubiyet -20 puan.
  - 100 puanda üst lige çıkılır, artan puan taşınır.
  - Puan önce 0'da durur. 0 puandayken kaybeden bir alt lige 90 puanla düşer.
  - Bronz'dan aşağısı yok, Elmas'ta puan sınırsız artar.
- Dereceli maça bot girmez. Online'da 10 saniyede rakip çıkmazsa bot gelir, adı "Bot" yazar.
- Eşleşme şimdilik lige bakmaz; oyuncu sayısı artınca yakın ligler eşleştirilecek.

## Hesap güvenliği

- E-postayla kayıtta önce adrese 8 haneli kod gider, hesap ancak kodla açılır. Doğrulanmamış adresle hesap yoktur.
- Kod 30 dakika, 5 deneme ve tek kullanımlıktır; aynı adrese dakikada en çok bir, günde en çok beş kod gider.
- Sunucu bir adresin kayıtlı olup olmadığını söylemez; bunu yalnızca adrese giden mail söyler.
- Şifreler Argon2id ile, kodlar ve oturum anahtarları özet olarak saklanır. Oturum 60 gün kullanılmazsa kapanır.
- Yeni şifre bütün oturumları kapatır ve sahibine mail gider.
- Google ve Apple belgesinin imzası, kime verildiği, süresi ve tek seferlik sayısı (nonce) denetlenir. Doğrulanmış aynı adres var olan hesaba bağlanır.
- Kayıt, giriş ve kod denemeleri IP başına, şifre denemeleri ayrıca hesap başına sınırlıdır (`internal/api/auth.go`).

## Uygulama

- `app/` bir Godot 4.7 projesidir, çizim için Compatibility (OpenGL) kullanır. Dikey ekran.
- Bota karşı maç telefonda, internetsiz oynanır. Bu maçta hamle süresi yoktur. Kurallar bu yüzden `app/duel.gd` içinde de var; asıl kaynak `server/internal/duel`.
- Online maçta kurallara yalnızca sunucu karar verir.
- Modeller koddan üretilir: `app/tools/bake.gd`; sesler: `app/tools/sounds.py`.

### Google ve Apple ile giriş

- **Google, Android:** Google'ın kendi penceresi açılır (Credential Manager). Kodu `app/addons/google_sign_in` içindedir, her dışa aktarmada Android sürümüne eklenir. Yeni oyuncu ardından tavuğunun adını ve profil ismini seçer.
- Google Cloud'da iki kimlik gerekir:
  - **Android:** paket adı `com.berkanyldrim.noobducky` ve imzanın SHA-1'i. Kodda yazmaz. Play Store imzası için ikinci bir tane açılır.
  - **Web application:** kimliği `noobducky/google_client_id` ayarına ve sunucuda `ORDEK_GOOGLE_CLIENT_IDS` değişkenine yazılır. Gizli anahtarı (client secret) kullanılmaz.
- **Apple:** iPhone sürümüyle birlikte yapılır, ücretli Apple Developer hesabı ister. Android'de ayrıca sunucuda bir web sayfası gerekir.
- Kimlikler yazılana kadar düğmeler görünür ve girişin henüz açılmadığını söyler.

## Sıra

1. ~~Sunucu: kurallar, bot, arkadaş odası, süre, yeniden bağlanma, kozmetik listesi~~
2. Uygulama: ~~3D tahta, parçalı tavuk, bota karşı maç~~; ardından gerçek telefonda reklam ve satın alma kontrolü
3. ~~Uygulamada arkadaşla maç~~
4. ~~Rastgele eşleşme, kalıcı hesap ve veritabanı, ligler~~
5. ~~Hesaplar, davet linki, VS ekranı, dünya sıralaması~~
6. ~~Temalar ve VS arka planları~~
7. ~~Uygulamada Google ve Apple düğmeleri, Android'de Google girişi~~; Google ve Apple kimlikleri, Apple girişi, iPhone'da Google girişi ve davet linki
8. ~~İfadeler, maç sohbeti, engelleme ve şikâyet, uygulama içinden hesap silme~~; Google Play bir de hesap silme isteği için web sayfası ister, alan adıyla birlikte yapılacak
9. ~~Cüzdan, Ekmek kırıntısı, mağaza ekranı~~
10. ~~Tahta arena, boss, kazanma sahnesi, ördek yerine tavuk~~; ibik çeşitleri, oyunun yeni adı
11. İnci satışı, reklamlar ve reklamsız paket (bkz. Gelir), sunucunun yayına alınması, yayın

İlk sürümde yok: maç dışı sohbet, klan, bölümler, özel güçler.
