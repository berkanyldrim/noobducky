# Noob Ducky: tasarım

Sıra tabanlı, 1'e 1, 3D ördek düellosu. Hedef: Android ve iOS.
Oynanabilir web denemesi: `prototype/index.html` (görünüm ve his için referans).

## Oyun kuralı: "Yüz ya da Uç"

- 6x6 gölet, köşelerde yaprak yok (32 yaprak).
- Sırası gelen ördek ya **yüzer** (8 yönde 1 kare) ya da **uçar** (düz çizgide tam 3 kare, aradakilerin üstünden geçer).
- Kalktığı yaprak batar, oraya bir daha basılamaz.
- Rakibin üstüne konan raundu kazanır: **CUP!** Hamlesi kalmayan kaybeder.
- 2 raunt alan maçı kazanır. İlk başlayan rastgele seçilir, sonra her rauntta değişir.
- Ördekler merkeze göre simetrik başlar ve ilk hamlede birbirine ulaşamaz.
- Hamle süresi 10 saniye. Süre dolarsa sunucu oynar; üst üste 3. kez dolarsa maç hükmen kaybedilir. Bağlantısı kopan oyuncu için de aynı kural geçerli.

Neden bu kural: botların 3.000 maçında ilk başlayan %54 kazandı, rauntlar ortalama 25 hamle sürdü, üçte biri CUP! ile bitti. Satrançtaki L hamlesinde ise çarpma hakkı hep tek oyuncuda kalıyordu.

## Değişebilen ördek ve kozmetikler

Kural: **kozmetik yalnızca görünüştür**, oyunu etkilemez.

Ördek tek parça model değildir, yuvalardan oluşur:

| Yuva | Ne değişir |
|---|---|
| `duck` | Ördeğin kendisi (başka bir ördek modeli) |
| `color` | Gövde ve kanat rengi |
| `hat` | Şapka |
| `neck` | Boyun aksesuarı |
| `splash` | CUP! efekti |

- Liste `config/cosmetics.json` içindedir. Yeni eşya veya yeni yuva (örneğin uçuş izi) oraya eklenir, sunucu kodu değişmez.
- Sunucu seçimi listeden doğrular ve iki oyuncunun görünümünü maç bilgisiyle gönderir.
- **Her ördek modelinin uyması gereken şartlar:**
  - Bağlantı noktaları: `socket_hat`, `socket_neck`.
  - Malzeme adları: `body`, `wing` (renk bunlara uygulanır).
  - Animasyon adları: `idle`, `hop`, `fly`, `land`, `fall`, `wet`, `win`, `sad`. `wet` sudaki halidir: ördek baş aşağı, ayakları yukarıda; `fall` bu duruşta biter.
  - Bu şartları `app/tests/check.gd` denetler.
- Uygulamada her eşya bir sahnedir: `app/cosmetics/<yuva>/<id>.scn`. Renk yalnızca listedeki iki değerdir.
- Şapkalar bir kez yapılır, bu şartlara uyan her ördeğe takılır. Büyük kafalı bir ördek için ölçek, bağlantı noktasında ayarlanır.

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

| Çağrı | İş |
|---|---|
| `POST /v1/auth/code` | E-postaya kayıt (`signup`) ya da yeni şifre (`reset`) kodu yollar |
| `POST /v1/auth/register`, `/login`, `/reset` | Kayıt, giriş, yeni şifre; oturum anahtarını verir |
| `POST /v1/auth/with/{google,apple}` | Google ya da Apple kimlik belgesiyle giriş ve kayıt |
| `POST /v1/auth/logout` | Oturumu kapatır |
| `GET /v1/me` | Profil: isim, görünüm, sahip olunanlar, lig, maç sayıları |
| `PUT /v1/me` | İsmi ve görünümü değiştirir |
| `GET /v1/leaderboard` | Dünya sıralamasının ilk 100'ü |
| `GET /j/{kod}` | Davet linkinin sayfası |
| `GET /v1/cosmetics` | Kozmetik listesi |
| `POST /v1/rooms` | `mode`: `friend` oda açar, `online` ve `ranked` rakip arar, `bot` sunucuda bot maçı başlatır |
| `POST /v1/rooms/{kod}/join` | Arkadaşın odasına girer |
| `GET /v1/rooms/{kod}/stream` | Maçı canlı izler |
| `POST /v1/rooms/{kod}/moves` | Hamle yapar |
| `POST /v1/rooms/{kod}/leave` | Bırakır; maç başladıysa hükmen kaybedilir |

## Oyuncu ve ligler

- Oyuncular PostgreSQL'de durur (`internal/store`), şema sunucu açılırken güncellenir.
- Bota karşı hesapsız oynanır. Online, arkadaş ve dereceli maç hesap ister.
- Hesapta iki isim vardır: **kullanıcı adı** ördeğin adıdır, benzersizdir ve rakipler onu görür; **profil ismi** serbesttir.
- Dünya sıralaması herkes için tektir: önce lig, sonra puan, sonra galibiyet. Eşitler aynı sırayı paylaşır.
- İnsanlar arasındaki ve online bot maçı 5 saniyelik geri sayımla başlar; ekranda iki ördek, adları ve sıraları, dereceli maçta ligleri görünür.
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
- Modeller koddan üretilir: `app/tools/bake.gd`.

## Sıra

1. ~~Sunucu: kurallar, bot, arkadaş odası, süre, yeniden bağlanma, kozmetik listesi~~
2. Uygulama: ~~3D gölet, parçalı ördek, bota karşı maç~~; ardından gerçek telefonda reklam ve satın alma kontrolü
3. ~~Uygulamada arkadaşla maç~~
4. ~~Rastgele eşleşme, kalıcı hesap ve veritabanı, ligler~~
5. ~~Hesaplar, davet linki, VS ekranı, dünya sıralaması~~
6. Uygulamada Google ve Apple düğmeleri (mağaza hesaplarından kimlikler gerekir), iPhone'da davet linki, uygulama içinden hesap silme (mağazalar şart koşar)
7. Sunucunun yayına alınması, kozmetik mağazası, ödüllü reklam, ses, yayın

İlk sürümde yok: sohbet, klan, bölümler, boss, özel güçler.
