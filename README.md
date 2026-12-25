# Noob Ducky

1'e 1, sıra tabanlı 3D ördek oyunu. Tasarım ve kararlar: [docs/DESIGN.md](docs/DESIGN.md)

## Sunucuyu çalıştırma

```sh
cd server
ORDEK_SECRET=en-az-16-karakterlik-bir-sir go run ./cmd/api   # :8080
go test -race ./...
```

Canlıda `ORDEK_SECRET` rastgele ve gizli olmalı. Değişirse bütün misafirlerin anahtarı geçersiz olur.
