# Noob Ducky

1'e 1, sıra tabanlı 3D ördek oyunu. Tasarım ve kararlar: [docs/DESIGN.md](docs/DESIGN.md)

## Sunucuyu çalıştırma

```sh
cd server
ORDEK_SECRET=en-az-16-karakterlik-bir-sir go run ./cmd/api   # :8080
go test -race ./...
```

Canlıda `ORDEK_SECRET` rastgele ve gizli olmalı. Değişirse bütün misafirlerin anahtarı geçersiz olur.

## Uygulamayı çalıştırma

Godot 4.7 ile `app/project.godot` dosyasını aç ve F5'e bas. Komut satırından:

```sh
godot --headless --path app --import              # ilk açılışta bir kez
godot --path app
godot --headless --path app -s tests/check.gd     # kurallar, botlar, kozmetik şartları
godot --path app -s tools/bake.gd                 # modelleri yeniden üretir
godot --headless --path app --export-debug Android build/noobducky.apk
```
