# Deney: bit-seri spike açılımı (SpikingBrain 2.0'dan)

SpikingBrain 2.0 (arXiv 2604.22575) INT8 aktivasyonları işaretli 7 adımlık ikili spike dizilerine açar; çarpma yerine
toplama yapılır, sıfır bitler iş üretmez. Bu dal aynı fikri AK130 toplayıcısına uygular: 1–4 bitlik bir olay `v`,
her 1 biti için bir ikili spike'a açılır ve her spike çekirdeğe `w << b` ekler (`rtl/ak_acc.v`, `AK_BITSER` tanımı).
4×8 çarpıcı 0–3 kaydırıcıya dönüşür; her 1 bit çekirdek üzerinden bir geçiş daha demektir. Varsayılan yapı değişmez.
SpikingBrain'in DSSA dikkat kısmı evrişim çipinde karşılığı olmadığı için alınmadı.

Bütün koşular GitHub Actions'ta: `tools/bitspike.sh` (model istatistiği, dört test, alan), `tools/bitspike4.sh`
(çipi bekleyen host ile Pico ve zamansal test).

## Doğruluk

Bir olayın kısmi toplamlarının hepsi `w` ile aynı işaretli olduğundan doyurmalı toplama aynı sonucu verir.

| Test | Normal | Bit-seri |
|---|---|---|
| 300 rastgele ağ, 2245 çerçeve (Pico) | modelle aynı | modelle aynı |
| 8×8 rakam, 360 çerçeve (Pico) | modelle aynı | modelle aynı* |
| MNIST, 200 çerçeve (1500, 4 işlemci) | modelle aynı | modelle aynı |
| Satır satır MNIST, 2800 çerçeve (1500) | modelle aynı | modelle aynı* |

\* Hazır test tezgâhlarıyla bu iki test bit-seri modda başarısız oldu. Pico tezgâhı olayları SPI hızında akıtır;
bir olay, tek olaylık giriş yazmacı dolu iken geldi ve kayboldu (1 taşma). Zamansal test tezgâhı ise çerçeve sonu
işaretini yolladıktan 2 µs sonra `irq`'ya bakıyordu; işaret henüz alınmadığı için önceki çerçevenin sonucunu okudu.
Giriş yazmacının boşalmasını bekleyen bir host ile ikisi de bit düzeyinde aynıdır. Normal tasarım da aynı
varsayıma yaslanıyor, sadece yetecek kadar hızlı olduğu için görünmüyor. Pico'nun dışarıya açık bir `in_rdy`
ucu yok.

## Maliyet

MNIST ağı, 200 görüntü (`model/bitspike_stats.py`):

| Katman girişi | Olay / görüntü | Spike / görüntü | Ort. 1 bit | 4 bitlik düzlemde sıfır bit |
|---|---|---|---|---|
| Piksel | 131 | 374 | 2,85 | %29 |
| Katman 1 çıkışı | 354 | 566 | 1,60 | %60 |
| Katman 2 çıkışı | 210 | 428 | 2,04 | %49 |
| Katman 3 çıkışı | 125 | 237 | 1,89 | %53 |

Çekirdek güncellemesi (her biri bir ağırlık okuma + potansiyel okuma + yazma): 22 934 → 43 605, **×1,90**.

| | Normal | Bit-seri | Fark |
|---|---|---|---|
| Toplayıcı alanı (yosys, sky130_fd_sc_hd, TT) | 17 878 µm², 3125 hücre | 16 988 µm², 2930 hücre | −%5,0 |
| Pico çekirdek mantığı (SRAM hariç) | 43 324 µm², 5472 hücre | 42 497 µm², 5285 hücre | −%1,9 |
| Pico rakam, son olaydan sonuca çevrim | 1 223 | 1 912 | +%56 |
| 1500 MNIST, son olaydan sonuca çevrim | 85 892 | 149 454 | +%74 |
| 1500 satır satır MNIST, toplam benzetim süresi (SPI dahil) | 1,56 s | 2,92 s | ×1,87 |

## Sonuç

Bu çipte kazanç yok. SpikingBrain'deki kazanç, büyük INT8 çarpma dizilerinin yerine olay tabanlı toplamalar
koymaktan gelir. AK130'da çarpıcı zaten küçük (4×8): yerine kaydırıcı koymak alanın yalnız %2'sini kazandırır.
Güç ise SRAM erişimlerinin elinde (%52–66) ve her 1 bit, ağırlık ve potansiyel belleğine bir tur daha erişim
demek. Erişim sayısı ×1,9, süre ×1,6–1,9 olur; çerçeve başına enerjinin de kabaca bu oranda artması beklenir
(kapı düzeyi güç koşusu yapılmadı). Sıfır bitlerin %29–60 olması bu kaybı kapatmaya yetmez; giriş katmanında
pikseller ortalama 2,85 bit taşır.

Fikrin işe yarayacağı yer: çarpıcıların alan ve gücü belirlediği, aktivasyonların 8 bit olduğu ve 1 bitlerinin
seyrek olduğu bir veri yolu. Ya da bit düzlemlerinin aynı tur içinde, belleğe yeniden gitmeden işlendiği bir yapı.
O da yeniden bir kaydır-topla çarpıcısı olur.
