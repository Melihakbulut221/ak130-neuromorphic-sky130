# AK130 mimarisi

Üç çip aynı sinirsel işlemci çekirdeğini (`rtl/ak_core.v`) kullanır. Fark, çekirdek sayısı, bellek boyu ve çevresindeki sistemdir.

| Çip | Karşılığı | İçerik |
|---|---|---|
| AK130-Pico | Akida Pico | 1 işlemci (tüm katmanlar sırayla aynı donanımda), 2 × 1 kB SRAM, SPI |
| AK130-1500 | AKD1500 | 4 işlemci, olay ağı, 8 × 2 kB SRAM, SPI + paralel olay giriş/çıkışı, CPU yok |
| AK130-1000 | AKD1000 | AK130-1500 + RISC-V CPU (PicoRV32), 4 kB program belleği, UART/GPIO, çip üstü öğrenme |

## Olay

23 bitlik sözcük: `{eof, c[7:0], y[4:0], x[4:0], v[3:0]}`. `v` 1–4 bitlik aktivasyon, `eof` çerçeve sonu işaretidir.
Sıfır değerli piksel ya da nöron olay üretmez; hesap yükü olay sayısıyla orantılıdır.

## Sinirsel işlemci

İki yarım vardır ve aynı iki belleği paylaşırlar (ağırlık belleği 32 bit sözcük, potansiyel belleği 16 bit).

**Toplayıcı (`ak_acc.v`).** Gelen her olay (x, y, c, v) için çekirdeğin kapsadığı her nöronun potansiyeline `v × w` ekler.
Evrişimde hedef nöron `((y+pad−ky)/s, (x+pad−kx)/s)`, ağırlık dizini `f·(C·K²) + c·K² + ky·K + kx` olur.
Tam bağlı katmanda ağırlık dizini `f·N + (y·W + x)·C + c`. Ağırlıklar 1, 2, 4 ya da 8 bittir (sözcük başına 32/16/8/4 ağırlık);
çarpıcı 4×8 bittir. Güncelleme boru hattıdır: saat çevrimi başına bir çekirdek hücresi (n. hücrenin okuması,
n−1. hücrenin yazmasıyla aynı çevrimdedir); potansiyel 16 bitte doyurulur.

**Zamansal katman.** Bir katmanın T = 2, 4 ya da 8 zaman adımı olabilir. Her (süzgeç, giriş) çifti için T çekirdek vardır.
Potansiyeller T düzlemde halka olarak tutulur: t anındaki bir olayın kt gecikmeli katkısı, t + kt anında taranacak
düzleme yazılır. Geçmiş çerçeveler saklanmaz; bu, Akida 2'deki tamponlu zamansal evrişimin nedensel karşılığıdır.
`k1d` seçeneğiyle çekirdek K × 1 olur (satırlar bir boyutlu işaretin zaman adımlarıdır). `keep` seçeneğiyle
son katman potansiyeli çerçeveler boyunca biriktirir (dizi sonunda tek karar).

**Tarayıcı (`ak_scan.v`).** Çerçeve sonu geldiğinde her nöronu bir kez dolaşır:
`a = clamp((potansiyel + bias[f]) >> shift, 0, amax)`. `a ≠ 0` ise (x, y, f, a) olayı gönderir, potansiyeli sıfırlar.
En güçlü nöronu (sınıflandırma sonucu) da tutar.

**Sıralayıcı (`ak_core.v`).** Katman tanımlayıcıları ağırlık belleğinin başında durur (katman başına 8 sözcük).
Bir işlemci birden çok katman yürütüyorsa, L katmanı taranırken çıkan her olay doğrudan L+1 katmanının
potansiyellerine dağıtılır; katmanlar arasında olay tamponu gerekmez. Açılışta tüm potansiyeller sıfırlanır.

## Olay ağı (`ak_mesh.v`)

Her alıcı bir kaynak seçer (alıcı başına 3 bit). Bir kaynağı birden çok alıcı dinleyebilir (yayın).
İki birleştirici, iki kaynağın çerçevelerini tek çerçevede toplar. Böylece bir katman iki işlemciye bölünebilir:
ikisi de aynı girişi alır, her biri süzgeçlerin yarısını hesaplar, çıkış kanalına bir kayma eklenir.

## Çip üstü öğrenme (`ak_learn.v`, yalnız AK130-1000)

Son tam bağlı katman 1 bit ağırlık ve 1 bit girişle çalışır. Etiketli bir çerçevede:

1. Etiketin sınıfına ait nöronlardan en güçlüsü seçilir (daha önce çok öğrenmiş nöronlar ceza alır: rekabet).
2. Bu nöronun en çok `n_swap` ağırlığı, bu çerçevede susmuş girişlerden ateşlemiş girişlere taşınır.
   Nöron başına ağırlık sayısı değişmez.
3. `n_swap` (plastisite) her öğrenmede bir tabana doğru azalır; öğrenme sayacı bir artar.

Hiç öğrenmemiş nöronlar sınıflandırmada kazanamaz. Devre bit-seridir: ağırlık satırı üzerinde iki geçiş (say, taşı).

## AK130-1000 sistemi

CPU ham 8 bit pikselleri posta kutusu yazmacından alır, olaya çevirir (`piksel >> 4`, sıfırlar atlanır),
çerçeveyi işlemcilere gönderir, gerekirse öğrenmeyi açar, sonucu ana bilgisayara, UART'a ve GPIO'ya yazar.
SPI kapısı önyükleme içindir: program belleğini ve sinir belleklerini doldurur, CPU'yu serbest bırakır.

## Pad halkalı tam çip (`rtl/ak130_pico_chip.v`, `flow/pico_chip/`)

AK130-Pico çekirdeği, sky130 G/Ç kitaplığının hücreleriyle çevrilerek tam çip olarak da serilmiştir (1,90 × 1,18 mm).

| Kenar | Padler (artan x ya da y yönünde) |
|---|---|
| Kuzey | vddio, sck, csn, mosi, vssio |
| Güney | vccd, clk, rst_n, miso, vssd |
| Batı | vssa, irq, vccd |
| Doğu | vdda, busy, vssd |

- İşaret padi `sky130_ef_io__gpiov2_pad_wrapped`; giriş için `DM = 001`, çıkış için `DM = 110`.
  3,3 V etkinleştirme uçları Caravel'deki gibi padin kendi `TIE_HI_ESD` / `TIE_LO_ESD` çıkışlarına bağlıdır.
  Açılış sıfırlama (POR) hücresi yoktur; padler besleme gelince etkindir.
- Besleme padleri, köşeler ve halka dolguları yalnız fizikseldir; `pad_ring.tcl` bunları veritabanına doğrudan yerleştirir
  (kuzey sıra R0, batı R90, güney R180, doğu R270; hücrelerin dış kenarı kalıp sınırındadır) ve halka uçlarını adlarına göre bağlar.
- Çekirdek halkası (met4/met5), vccd ve vssd padlerinin çekirdeğe bakan met3 uçlarına şeritlerle bağlanır (`pdn_cfg.tcl`).
- Pad hücrelerinin içi DRC/LVS'de soyut alınır. Magic, pad kitaplığının kullanılmayan `sio` hücrelerini okuyamadığı için
  GDS'yi yalnız KLayout yazar; bu çipte Magic–KLayout XOR karşılaştırması yoktur.

## Akida'dan farklar

- Ölçek: 80 (AKD1000) ya da 32 (AKD1500) yerine 4 işlemci; işlemci başına 100 kB yerine 4 kB bellek.
- Giriş 4 bit piksel (Akida 8 bit). İşlemci başına 8 paralel motor yerine tek seri motor.
- Havuzlama yok (adım 2 evrişim kullanılır). Akida 2'den 8 bit ağırlık ve zamansal katman alındı;
  atlama bağlantıları, ViT bloğu ve çok terimli (polinom) zamansal çekirdekler yok.
- Cortex-M4 yerine açık kaynak PicoRV32. PCIe/USB yok; SPI, UART ve paralel olay kapıları var.
- Öğrenme kuralının rastgele seçimi basitleştirildi: başlangıç sözcüğü 16 bit LFSR ile seçilir, sözcük içinde sıra sabittir.
