# Noob Ducky

1'e 1, sıra tabanlı 3D tavuk oyunu. Tasarım ve kararlar: [docs/DESIGN.md](docs/DESIGN.md)

## Sunucuyu çalıştırma

```sh
cd server
docker run -d --name ordek-db -p 5432:5432 -e POSTGRES_PASSWORD=ordek postgres:17
export ORDEK_DATABASE_URL=postgres://postgres:ordek@localhost:5432/postgres
go run ./cmd/api   # :8080
ORDEK_TEST_DATABASE_URL=$ORDEK_DATABASE_URL go test -race ./...   # adres verilmezse veritabanı testleri atlanır
```

Maille kayıt ve şifre yenileme için bir posta sunucusu gerekir (`ORDEK_SMTP_ADDR`, `ORDEK_SMTP_FROM`, `ORDEK_SMTP_USER`, `ORDEK_SMTP_PASSWORD`). Google ve Apple girişi ile davet linklerinin ayarları `server/cmd/api/main.go` dosyasının başında yazar. Sunucu canlıda HTTPS sağlayan bir vekil sunucunun (Caddy gibi) arkasında çalışmalıdır.

## Uygulamayı çalıştırma

Godot 4.7 ile `app/project.godot` dosyasını aç ve F5'e bas. Komut satırından:

```sh
godot --headless --path app --import              # ilk açılışta bir kez
godot --path app
ORDEK_SERVER=http://localhost:8080 godot --path app   # kendi sunucunla
godot --headless --path app -s tests/check.gd     # kurallar, botlar, kozmetik şartları
godot --path app -s tools/bake.gd                 # modelleri yeniden üretir
godot --headless --path app --install-android-build-template --export-debug Android build/noobducky.apk
```

Uygulamanın bağlandığı adres `app/project.godot` içindeki `noobducky/server_url` ayarıdır. Boşken yalnızca bota karşı oynanır. Davet linklerinin adresi de budur; değişince Android sürümü yeniden çıkarılmalıdır. Google girişi için `noobducky/google_client_id` ayarına Google'ın web kimliği yazılır (bkz. `docs/DESIGN.md`).
