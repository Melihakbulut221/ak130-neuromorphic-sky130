# AK130: Akida benzeri olay tabanlı sinir işlemcileri, SKY130 (130 nm)

BrainChip Akida ailesinin (AKD1000, AKD1500, Akida Pico) kamuya açık belgelerden çıkarılan
çalışma ilkesiyle, açık kaynak SkyWater 130 nm sürecinde baştan tasarlanmış üç çip.
Akida'nın kopyası değildir: yayımlanmamış her ayrıntı (veri yolu, olay ağı, öğrenme devresi)
burada yeniden tasarlanmıştır ve ölçek 130 nm'ye göre küçültülmüştür. Kaynaklar: [docs/arastirma.md](docs/arastirma.md).

Bütün hesap (eğitim, benzetim, RTL'den GDS'ye akış) GitHub Actions üzerinde koşar; yerelde yalnız kaynak dosyalar durur.

| Çip | Karşılığı | İçerik |
|---|---|---|
| AK130-Pico | Akida Pico | 1 sinirsel işlemci, 2 × 1 kB SRAM, SPI |
| AK130-1500 | AKD1500 | 4 işlemci, olay ağı, 8 × 2 kB SRAM, SPI + paralel olay kapıları (çipler zincirlenebilir) |
| AK130-1000 | AKD1000 | 4 işlemci + RISC-V (PicoRV32) + 4 kB program belleği + çip üstü öğrenme, UART/GPIO |

Mimari: [docs/mimari.md](docs/mimari.md).

## Ortak çekirdek

- **Olay tabanlı evrişim.** Giriş olayı (x, y, kanal, 1–4 bit değer) çekirdek ağırlıklarını komşu nöronların
  potansiyeline ekler; sıfır giriş hiç iş üretmez. Çerçeve sonunda her potansiyel eşiklenir ve 1–4 bit olaya çevrilir.
- **Ağırlıklar** 1, 2, 4 ya da 8 bit; **aktivasyonlar** 1–4 bit; potansiyel 16 bit, doyurmalı.
- **Zamansal katmanlar** (2/4/8 adım): potansiyeller halka düzlemlerde tutulur, geçmiş çerçeve saklanmaz.
- **Katman zaman paylaşımı:** bir işlemci, ağırlık belleğindeki tanımlayıcılarla birden çok katmanı sırayla yürütür.
- **Çip üstü öğrenme** (yalnız AK130-1000): son katmanda 1 bit ağırlık taşıma kuralı, etiketli birkaç örnekle.

## Doğrulama

Her çip, bit düzeyinde aynı sonucu veren bir yazılım modeliyle ([model/aknet.py](model/aknet.py)) karşılaştırılır.
Tüm testler her itmede CI'da koşar ([tools/ci_sim.sh](tools/ci_sim.sh)).

RESULTS_VERIFICATION

## RTL'den GDS'ye

LibreLane 3.0.17, sky130A, sky130_fd_sc_hd, OpenRAM SRAM makroları. Saat 20 MHz (50 ns).

RESULTS_TABLE

Yerleşim resimleri (hücreler bloğa göre renkli): `results/<çip>/layout.svg`.

## Sınırlar

LIMITS

## Depo düzeni

| Klasör | İçerik |
|---|---|
| `rtl/` | Verilog: çekirdek (`ak_core`, `ak_acc`, `ak_scan`, `ak_learn`), olay ağı, bellek sarmalayıcıları, üç üst modül |
| `model/` | Yazılım modeli, niceleme duyarlı eğitim, ağ derleyicisi, test vektörü üreticileri |
| `tb/` | Çip düzeyi test tezgâhları (SPI üzerinden uçtan uca) |
| `fw/` | AK130-1000 yazılımı (C, RV32I) |
| `flow/` | LibreLane yapılandırmaları, kapı düzeyi benzetim ve güç betikleri |
| `results/` | CI'ın yazdığı imza sayıları, yerleşim resimleri, raporlar |
| `nets/` | CI'da eğitilmiş ağlar |

PicoRV32 (ISC lisansı, YosysHQ) depoda tutulmaz; CI sabit bir sürümü indirir.
