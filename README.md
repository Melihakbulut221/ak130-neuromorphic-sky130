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
| AK130-1000X | AKD1000, tam ölçek | 80 işlemci: 20 düğüm × 4 işlemci, düğümler arası ızgara olay ağı, 162 SRAM makrosu, PicoRV32. Düğüm bir kez serilir, 20 kez makro olarak yerleştirilir ([sayfası](docs/ak130_1000x_cip.md)) |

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

| Test | Çip | Kapsam | Sonuç |
|---|---|---|---|
| Rastgele ağ taraması | Pico | 300 rastgele ağ (1–3 katman, her ağırlık genişliği, zamansal katmanlar), 2245 çerçeve | hepsi modelle bit düzeyinde aynı |
| El yazısı rakam (8×8) | Pico | 360 çerçeve | modelle aynı, 350 doğru |
| MNIST (28×28) | 1500 | 200 çerçeve, 4 işlemci olay ağı üzerinden | modelle aynı, 196 doğru, ~86 bin çevrim/çerçeve |
| İki çip zincir | 2 × 1500 | 50 çerçeve, ağ iki çipe bölünmüş, 10 328 olay çipler arası | modelle aynı, 49 doğru |
| 80 işlemci | 1000X | 20 düğüme yayın (60 sonuç) ve on zincirli düğüm çifti (30 sonuç), MNIST | modelle aynı, 60/60 ve 30/30 doğru |
| Zamansal ağ (satır satır MNIST) | 1500 | 100 dizi, 2800 çerçeve | modelle aynı, 99 doğru |
| Anahtar sözcük (yes/no/stop/go/diğer) | Pico | 100 kayıt, 5000 çerçeve | modelle aynı, 93 doğru, ~3650 çevrim/çerçeve |
| Yazılım + çip üstü öğrenme | 1000 | C yazılımı RISC-V'de, 300 çerçeve | modelle aynı; sınıf başına 20 örnekle 76/100 |
| Bellek kapısı çakışması | hepsi | aynı sözcüğe aynı çevrimde okuma + yazma | 0 |

Anahtar sözcük ağının 2071 kayıtlık test kümesindeki doğruluğu %85,1'dir (Speech Commands v0.02, 172 ağırlık sözcüğü, 453 potansiyel).
Yerleşim sonrası kapı düzeyi benzetim sonuçları: `results/<çip>/gls.log`.

## RTL'den GDS'ye

LibreLane 3.0.17, sky130A, sky130_fd_sc_hd, OpenRAM SRAM makroları. Saat 20 MHz (50 ns).

<!-- results:start -->
| | AK130-Pico | AK130-1500 | AK130-1000 | Pico tam çip (pad halkalı) |
|---|---|---|---|---|
| Standart hücre | 12538 | 66504 | 143461 | 14320 |
| SRAM makrosu | 2 | 8 | 10 | 2 |
| Kalıp alanı (mm²) | 0.84 | 4.80 | 6.48 | 2.24 |
| Tel uzunluğu (m) | 0.28 | 1.73 | 3.29 | 0.28 |
| Kurulum payı, tipik köşe (ns) | 15.10 | 13.76 | 13.59 | 16.13 |
| Kurulum payı, yavaş köşe (ns) | 5.97 | 3.80 | 3.61 | 6.80 |
| Tutma payı, hızlı köşe (ns) | 0.10 | 0.17 | 0.31 | 0.09 |
| Güç, yerleşim sonrası kestirim (mW) | 3.10 | 14.19 | 20.49 | 3.64 |
| Yönlendirme DRC | 0 | 0 | 0 | 0 |
| KLayout DRC | 0 | 0 | 0 | 0 |
| Magic DRC | 481 | 2675 | 3690 | 473 |
| LVS hatası | 0 | 0 | 0 | 0 |
| Magic–KLayout XOR farkı | 3652 | 14624 | 18284 | – |
| Güç ızgarası ihlali | 0 | 0 | 0 | 0 |
| En kötü IR düşümü (mV) | 0.19 | 0.37 | 0.38 | 0.56 |
| Anten ihlali (ağ) | 0 | 0 | 0 | 0 |
| Yavaş köşe eğim ihlali | 347 | 4415 | 8470 | 624 |
<!-- results:end -->

**AK130-1000X** ayrı bir akışla (`flow/tile` + `flow/m1000xt`, beş işe bölünmüş) serildi ve 16 MHz'de (62,5 ns) kapanır:

| AK130-1000X (koşu 51274688248) | |
|---|---|
| Kalıp | 14,7 × 10,9 mm, 20 karo (her biri 4 işlemci + 8 SRAM, 88 322 hücre) + 2 SRAM |
| Yönlendirme DRC | 0 |
| LVS (KLayout, hücre düzeyi) | eşleşiyor |
| Kurulum payı, yavaş / tipik / hızlı | +9,27 / +24,71 / +26,77 ns |
| Tutma payı, yavaş / tipik / hızlı | +1,44 / +0,36 / +0,019 ns |
| Anten ihlali (ağ) | 5 (sınırı az farkla aşar) |
| Yavaş köşe eğim ihlali | 7882 |
| Kapı düzeyi benzetim | geçti: yayın 20/20, zincirli çiftler 10/10, olay uçları (son netlist, `results/m1000xt/gls.log`) |

Tam çip KLayout/Magic DRC'si 6 saatlik iş sınırı yüzünden akışta kapalıdır; karo kendi akışında temizdir. Ayrıntılar ve denenip
bırakılan anten yolları: [docs/ak130_1000x_cip.md](docs/ak130_1000x_cip.md).

Tablodaki "–", o sayının üretilmediğini gösterir. Yerleşim resimleri (hücreler bloğa göre renkli): `results/<çip>/layout.svg`.
Kapı düzeyi benzetim ve etkinlik tabanlı güç: `results/<çip>/gls.log`. Türkçe rapor sayfası: [docs/rapor.html](docs/rapor.html).

### Pad halkalı tam çip

AK130-Pico ayrıca sky130 G/Ç hücreleriyle çevrilmiş tam çip olarak serildi ([rtl/ak130_pico_chip.v](rtl/ak130_pico_chip.v),
[flow/pico_chip](flow/pico_chip)): 8 işaret padi, 8 besleme padi, köşeler ve halka dolguları; 1,90 × 1,18 mm.
Çekirdek halkası vccd/vssd padlerine met3 şeritlerle bağlıdır. Kapı düzeyi benzetim padler üzerinden geçer.
Pad listesi, SPI komutları ve yazmaçlar: [docs/ak130_pico_cip.md](docs/ak130_pico_cip.md). Diğer iki çipin kullanım sayfaları: [docs/ak130_1500_cip.md](docs/ak130_1500_cip.md), [docs/ak130_1000_cip.md](docs/ak130_1000_cip.md).

## Çıkarım süresi ve enerji (kestirim)

Kapı düzeyi benzetimdeki çevrim sayıları ve etkinlik tabanlı güçten türetilmiştir (20 MHz, tipik köşe, 1,8 V); ölçüm değildir.
Süre, çerçevenin son olayından sonuca kadardır; olayların SPI üzerinden gönderilme süresi dahil değildir.

| Çip, ağ | Çevrim / çerçeve | Süre | Güç | Enerji / çerçeve |
|---|---|---|---|---|
| Pico, 8×8 rakam | 1 238 | 62 µs | 2,96 mW | ≈0,18 µJ |
| Pico, anahtar sözcük | 3 605 | 180 µs | 3,05 mW | ≈0,55 µJ |
| 1500, MNIST 28×28 (4 işlemci) | 87 937 | 4,4 ms | 13,5 mW | ≈59 µJ |

Gücün dağılımı (Pico / 1500): SRAM makroları %52 / %66, saat ağacı %22 / %18, flip-floplar %21 / %14, birleşik mantık %4 / %2.
Yani tüketimi veriye bağlı mantık değil, her çevrimde saatlenen bellekler ve saat ağacı belirler; etkinlik verisi olmadan yapılan
kestirim de neredeyse aynı sonucu verir (Pico'da 2,89 mW'a karşı 2,96 mW). Makro gücü OpenRAM kitaplığının iç güç tablosundan gelir.
Akida'nın olay tabanlı güç tasarrufuna yaklaşmak için saat kapılama ve boşta bellek saatini durdurma gerekir; bu tasarımda yoktur.

## Akida ile yan yana

| Çip | Süreç | Alan | Güç | Ölçek |
|---|---|---|---|---|
| Akida Pico (yayımlanan) | 22 nm | 0,12 mm² | 1 mW altı | tek işlem motoru, bellek hariç ~150 bin kapı |
| AK130-Pico | 130 nm | 0,84 mm² (pad halkalı 2,24) | ≈3,0 mW, 20 MHz | 1 işlemci, 12,5 bin hücre + 2 SRAM makrosu |
| AKD1500 (yayımlanan) | 22 nm | – | tipik 100 mW (SPI) | 32 işlemci |
| AK130-1500 | 130 nm | 4,80 mm² | ≈13,5 mW, 20 MHz | 4 işlemci, 8 SRAM makrosu |
| AKD1000 (yayımlanan) | 28 nm | – | – | 80 işlemci, Cortex-M4, 300–400 MHz |
| AK130-1000 | 130 nm | 6,48 mm² | ≈20 mW, 20 MHz | 4 işlemci, PicoRV32, çip üstü öğrenme |
| AK130-1000X | 130 nm | 160 mm² (14,7 × 10,9 mm) | –, 16 MHz | 80 işlemci (20 karo × 4), 162 SRAM makrosu, PicoRV32 |

Yayımlanan değerler üretici belgelerindendir (kaynaklar: [docs/arastirma.md](docs/arastirma.md)); AK130 değerleri akış raporlarındandır, silikon ölçümü değildir. Ölçek farkı büyük olduğu için bu bir başarım yarışı değil, boyut karşılaştırmasıdır.

## Sınırlar

- **Pad halkası:** yalnız Pico'da vardır. AK130-1500 ve AK130-1000 çekirdek (makro) düzeyinde serilmiştir; uçları metal iğnelerdir.
  Tam çipte pad hücrelerinin içi DRC/LVS'de soyut alınır, padlerde açılış sıfırlama (POR) hücresi yoktur, mühür halkası ve yoğunluk dolgusu eklenmemiştir.
  Magic pad kitaplığının kullanılmayan `sio` hücrelerini okuyamadığı için GDS'yi yalnız KLayout yazar (Magic–KLayout XOR yok);
  Magic çıkarımı 1067 örtüşme iletisi verir; hepsi güç ızgarasının halka–pad bağlantılarındaki metal 4 ve via'ların soyut pad hücrelerinin metal 4 engel alanına girdiği yerlerdir (`results/pico_chip/magic_overlaps.txt`). LVS yine de temizdir.
- **AK130-1000 akışı:** tutma ihlallerini kapatmak için tutma payları 0,7 / 0,6 ns'ye çıkarıldı (19 022 tutma tamponu); `Odb.CheckDesignAntennaProperties` adımı OpenROAD hatası yüzünden atlanır, anten denetiminin kendisi çalışır ve 0 ihlal verir.
- **SRAM zamanlaması:** OpenRAM makrolarının yalnız tipik köşe (TT, 1,8 V, 25 °C) kitaplığı vardır; yavaş ve hızlı köşe çözümlemelerinde makro gecikmeleri tipik değerdedir.
- **XOR:** Magic ve KLayout GDS çıktıları arasındaki farklar SRAM makrolarının iki araçta farklı yazılmasından gelir (Magic makroyu soyut alır).
- **Magic DRC:** kalan hataların hepsi soyut alınan SRAM makrolarının içindeki `nwell.4` kuralıdır (makro içi kuyu bağlantıları soyut görünümde yok). KLayout DRC tam GDS üzerinde koşar.
- **Yavaş köşe eğim ihlalleri:** tipik köşede onarılan ağların bir kısmı yavaş köşede eğim sınırını aşar; zamanlama payları yine de artıdır. Sayılar tabloda. Sınır 0,75 ns. 1500 ve 1000'de en kötüler `clk` ucu ve saat ağacının kök tamponunun girişidir (yavaş köşede 2,19 ns ve 2,49 ns): akış uçları varsayılan küçük bir standart hücrenin sürdüğünü varsayar ve saat ucundan köke giden uzun tel tamponsuzdur; pad halkası eklenince bu ağı pad sürer. Tam çipte en kötü sekiz değer (8,1 ns) pad'lerin dış (bağlantı teli) tarafındaki uçlardır; aynı varsayılan sürücü modelinin pad kapasitesini sürmesinden gelir, çip içi bir ağ değildir. `sdc` dalındaki deneme koşusu bunu doğrular: uçlara kart tarafı kısıtı verilince (`flow/pico_chip/chip.sdc`: 2 ns giriş kenarı, 5 pF çıkış yükü) 8,1 ns'lik değerler kaybolur, DRC/LVS/anten yine 0, tutma payı +0,09 ns kalır; pad çıkış gecikmesi hesaba girdiği için en kötü kurulum payı +6,80 ns'den +3,73 ns'ye iner. Çip içi eğim ihlali sayısı değişmez (yavaş köşede 639). Tablodaki sonuçlar varsayılan kısıtlarla alınmıştır. 1500 için `clkdrv` dalında saat ucuna güçlü sürücü varsayımıyla (`SYNTH_CLK_DRIVING_CELL` = clkbuf_16) yönlendirme öncesine kadar bir kısmi koşu yapıldı; ara zamanlama adımı yalnız tipik köşeyi çözdüğü için (0 eğim ihlali) yavaş köşedeki etkisi ölçülemedi, tam koşu gerekir.
- **Güç:** OpenSTA kestirimidir; ölçüm değildir. SRAM makrolarının gücü kitaplık değeridir.
- **Çip üstü öğrenme:** 1 bit ağırlıklı son katmanda sınıf başına 10–20 örnekle ~%75; aynı özniteliklerle en yakın merkez sınıflayıcısı %83 verir, yani sınır özniteliklerde ve 1 bit ağırlıktadır.
- **Akida ile fark:** gerçek Akida çipleri 28 nm'de 80 işlemci düğümü taşır; burada 130 nm'de 1, 4 ve 80 işlemci vardır (80 işlemcili sürüm 160 mm²). Yayımlanmamış ayrıntılar (veri yolu, olay ağı, öğrenme devresi) özgün tasarımdır, Akida'nınkiyle aynı olduğu iddia edilmez.
- Üretime gönderilmedi; silikon ölçümü yok.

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
