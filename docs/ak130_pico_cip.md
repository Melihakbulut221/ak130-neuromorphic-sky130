# AK130-Pico çipi: kullanım sayfası

Pad halkalı tam çip sürümü (`ak130_pico_chip`). Sayılar `results/pico_chip/` altındaki raporlardan alınmıştır;
silikon ölçümü yoktur.

## Özet

| | |
|---|---|
| Süreç | SkyWater 130 nm (sky130A), 5 metal |
| Kalıp | 1,90 × 1,18 mm (2,24 mm²), çekirdek 0,94 mm² |
| Bellek | 256 × 32 bit ağırlık, 512 × 16 bit potansiyel (2 OpenRAM makrosu) |
| Saat | 20 MHz (50 ns) için kapatıldı |
| Besleme | çekirdek 1,8 V (vccd), G/Ç 3,3 V (vddio, vdda) |
| Pad | 8 işaret, 8 besleme |

## Pad listesi

Saat yönünün tersine, sol alt köşeden başlayarak.

| Kenar | Pad | Yön | İşlev |
|---|---|---|---|
| Güney | vccd | besleme | çekirdek 1,8 V |
| Güney | clk | giriş | sistem saati |
| Güney | rst_n | giriş | sıfırlama, etkin düşük (içeride eşzamanlanır) |
| Güney | miso | çıkış | SPI veri çıkışı |
| Güney | vssd | toprak | çekirdek toprağı |
| Doğu | vdda | besleme | 3,3 V analog (pad içi anahtarlar) |
| Doğu | busy | çıkış | bir çerçeve işlenirken 1 |
| Doğu | vssd | toprak | çekirdek toprağı |
| Kuzey | vssio | toprak | G/Ç toprağı |
| Kuzey | mosi | giriş | SPI veri girişi |
| Kuzey | csn | giriş | SPI seçme, etkin düşük |
| Kuzey | sck | giriş | SPI saati (clk en az 4 katı olmalı) |
| Kuzey | vddio | besleme | G/Ç 3,3 V |
| Batı | vccd | besleme | çekirdek 1,8 V |
| Batı | irq | çıkış | sonuç hazır (STATUS.done) |
| Batı | vssa | toprak | analog toprak |

## SPI komutları

Mod 0, önce en anlamlı bit. `csn` düşükken ilk bayt komuttur.

| Komut | Ardından | İş |
|---|---|---|
| `0x01` | adres (16 bit), veri (32 bit) ... | ağırlık/tanımlayıcı belleğine yaz; adres kendiliğinden artar |
| `0x02` | adres (8 bit), veri (32 bit) | yazmaç yaz |
| `0x03` | adres (8 bit) → veri (32 bit) | yazmaç oku |
| `0x04` | olay (24 bit) ... | giriş olayı gönder: `{0, eof, c[7:0], y[4:0], x[4:0], v[3:0]}` |

## Yazmaçlar

| Adres | Ad | Erişim | İçerik |
|---|---|---|---|
| `0x00` | CTRL | yaz | `[3:0]` katman sayısı, `[8]` potansiyelleri ve çerçeve sayacını sıfırla (kendiliğinden düşer) |
| `0x01` | STATUS | oku | `[0]` meşgul, `[1]` bitti (kalıcı), `[2]` olay taşması (kalıcı); herhangi bir yazma temizler |
| `0x02` | RESULT | oku | `[8:0]` kazanan nöron, `[31:15]` kazananın değeri |
| `0x03` | ID | oku | `0xA1300001` |
| `0x04` | FRAMES | oku | işlenen çerçeve sayısı |
| `0x05` | CYCLES | oku | son çerçevede, çerçeve sonu olayından sonuca kadar geçen saat çevrimi |

## Bir çerçeve nasıl işlenir

1. `0x01` ile ağ yüklenir (katman tanımlayıcıları, bias ve ağırlıklar; derleyici: `model/aknet.py`).
2. CTRL'ye katman sayısı ve `init` yazılır.
3. Her çerçeve için `0x04` ile sıfırdan farklı pikseller olay olarak gönderilir; son olayda `eof = 1`.
4. `irq` yükselince RESULT okunur, STATUS'a yazılarak temizlenir.

Örnek süreler (kapı düzeyi benzetim): 8×8 rakam ağında çerçeve sonundan sonuca ortalama 1234 çevrim,
anahtar sözcük ağında çerçeve başına ortalama 3605 çevrim.
