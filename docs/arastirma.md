# BrainChip Akida çipleri: açık kaynaklardan donanım özeti

Bu not, 130 nm tasarımın dayandığı kamuya açık bilgileri toplar. Her madde kaynağıyla verilmiştir.
Rakamların çoğu üretici ya da Linley raporu kaynaklıdır; bağımsız ölçüm bulunamadı.

## AKD1000 (Akida 1.0 SoC)

- 28 nm (TSMC), FCBGA-324, 15×15 mm; çekirdek 0,9 V; saat 300–400 MHz'e kadar. [Ürün özeti](https://brainchip.com/wp-content/uploads/2025/08/Akida-AKD1000-SoC-Product-Brief-V2.3-Aug.25.pdf)
- 80 sinirsel işlemci (NPU), paket tabanlı bir örgü ağ üzerinde; dörtlü gruplar (3 evrişim + 1 tam bağlı). [Linley raporu](https://d1io3yog0oux5.cloudfront.net/_6f0394e4e5062bd11e0b1c28d1fbc6e3/brainchipinc/db/262/1704/pdf/BrainChip+Akida+Is+a+Fast+Learner.pdf), [US 11,227,210](https://patents.google.com/patent/US11227210B2/en)
- Her NPU'da 8 işlem motoru; çekirdekler 1×1, 3×3, 5×5, 7×7; 2×2 ve 3×3 max-pool. (Linley)
- Bellek: toplam 8 MB SRAM, NPU başına ~100 KB (olay tamponu ~40 KB, ağırlık ~40 KB). (Linley)
- Ana işlemci Cortex-M4; arayüzler PCIe, USB 3.0, I3C, I2S, UART, SPI. (ürün özeti, Linley)
- Üretici iddiası: 1,2 M nöron, 10 milyar sinaps.
- Anahtar kelime tanıma: 500 kHz saatte ~200 µW (üretici tahmini, Linley).

## AKD1500 (yardımcı işlemci, CPU yok)

- GlobalFoundries 22FDX, 7×7 mm BGA-169, 5–400 MHz. [Ürün özeti](https://brainchip.com/wp-content/uploads/2026/07/AKD1500-M.2-Card-Product-Brief_V1.2-Feb.26.pdf)
- 32 NPU, PCIe Gen2 ve SPI; tipik 100 mW (SPI), 250 mW (400 MHz).

## Olay ve nöron modeli (Akida 1.0)

- Olay = (x, y, kanal, 1–4 bit değer). Olaylar paket (çerçeve) halinde gelir. (US 11,227,210)
- Olay tabanlı evrişim: her olay, çekirdek ağırlıklarını komşu nöronların potansiyeline ekler.
  Sessiz girişler hiç iş üretmez. 4×4 bit çarpıcı en iyi denge olarak anlatılır.
- Paket bitince her potansiyel eşiklenir ve 1/2/4 bit aktivasyona çevrilir; eşik altı nöron olay göndermez.
  Potansiyel çerçeveler arasında tutulmaz.
- Ağırlıklar işaretli 1/2/4 bit, aktivasyonlar işaretsiz 1/2/4 bit.
- Giriş katmanı 8 bit pikseli olaya çevirir (ayrıntısı yayımlanmamış).

## Çip üstü öğrenme

- Yalnızca son tam bağlı katman öğrenir; ağırlıklar ve girişler 1 bit. [MetaTF](https://doc.brainchipinc.com/user_guide/akida.html)
- Kural (patent): kazanan nöronda, olay gelmemiş girişlerdeki ağırlıklar olay gelmiş ama ağırlıksız girişlere taşınır.
  Nöron başına etkin ağırlık sayısı sabit kalır. Her pakette tek kazanan öğrenir; sınıf etiketi hangi nöron grubunun öğreneceğini seçer.
- Parametreler: `num_weights`, `num_classes`, `initial_plasticity`, `min_plasticity`, `plasticity_decay`, `learning_competition`.

## Akida 2.0 ve Pico

- Akida 2.0 (2023, yalnızca IP): 8 bit, zamansal ağlar (TENN), atlama bağlantıları, ViT bloğu. Düğüm sayısı 1–128. [brainchip.com/ip](https://brainchip.com/ip/)
- TENN çıkarımda son k çerçevenin FIFO'su ve bir iç çarpımdır. [MetaTF](https://doc.brainchipinc.com/examples/spatiotemporal/plot_0_introduction_to_spatiotemporal_models.html)
- Akida Pico (2024): tek işlem motoru, bellek hariç ~150 bin kapı, 22 nm'de 0,12 mm², 1 mW altı. [EE Journal](https://eejournal.com/article/taking-the-size-and-power-of-extreme-edge-ai-ml-to-the-extreme-minimum), [IEEE Spectrum](https://spectrum.ieee.org/neuromorphic-computing)
- AKD2500: Akida 2.0 çipi, TSMC 12 nm; özellikleri yayımlanmadı.

## Yayımlanmamış olanlar (kendi tasarım kararlarım)

Örgü ağın paket biçimi ve yönlendirmesi, işlem motorunun veri yolu ve durum makinesi, bir katmanın NPU'lara
bölünmesi, eşik/adım aritmetiği, giriş dönüştürücünün içi, öğrenme devresi (rastgele seçim, plastisite),
kapı sayıları ve kalıp alanı. AK130 tasarımında bunların hepsi baştan tasarlanmıştır; dolayısıyla bu çipler
Akida'nın kopyası değil, aynı fikirlerin 130 nm'de ölçeği küçültülmüş işlevsel karşılığıdır.
