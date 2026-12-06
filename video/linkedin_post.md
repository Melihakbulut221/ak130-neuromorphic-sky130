Can an event-based neural chip be built on an open 130 nm process? I designed three to find out. 🧠⚡

BrainChip's Akida chips run neural networks on events instead of frames: a pixel that is zero sends nothing. I took that idea, from public information only, and built three chips in the same spirit on SkyWater SKY130, from Verilog to a routed layout, with open tools only (Yosys, OpenROAD, Magic, KLayout, Netgen via LibreLane, OpenRAM memories). They are not copies: everything that is not published, I designed from scratch.

🧩 Three chips, one processor core
• AK130-Pico: one neural processor that runs every layer in turn (counterpart of Akida Pico)
• AK130-1500: four processors on a configurable event mesh, SPI, no CPU (counterpart of AKD1500)
• AK130-1000: the same mesh plus a RISC-V CPU (PicoRV32) and on-chip learning (counterpart of AKD1000)

⚙️ How the core works
• An event is a 23-bit word: position, channel, a 4-bit value, end-of-frame flag
• For each event the core reads 1, 2, 4 or 8-bit weights from one SRAM and updates 16-bit neuron potentials in another
• Two merge units let one large layer be split across two processors; events can leave one chip and enter the next
• Learning: the last layer has 1-bit weights; the winning neuron moves a few weights from silent inputs to active ones

🧪 Verification
• Every chip is bit-exact against a Python model: 300 random networks, handwritten digits, MNIST on four processors, keyword spotting, a temporal network, two chips in a chain
• The same tests pass on the placed-and-routed gate-level netlists

📐 Layout
• AK130-Pico: 12,538 cells + 2 SRAM macros, 0.84 mm²
• AK130-1500: 66,504 cells + 8 SRAM macros, 4.80 mm²
• AK130-1000: 143,461 cells + 10 SRAM macros, 6.48 mm²
• AK130-Pico also as a full chip with a pad ring: 16 pads, 1.90 × 1.18 mm

Results and caveats
✅ All four layouts: routing and KLayout DRC 0, LVS match, no antenna violations, setup and hold met at 20 MHz in all nine corners
✅ A handwritten digit takes 62 µs and about 0.18 µJ on the small chip (estimate from gate-level activity)
✅ On-chip learning: 76 of 100 test images after 20 labelled examples
⚠️ Not fabricated: every number comes from simulation and layout tools
⚠️ Pad ring only on the smallest chip; SRAM and pad timing models exist for the typical corner only
⚠️ Magic DRC flags a well-tap rule inside the abstract SRAM macros; some nets exceed the slew limit at the slow corner
⚠️ No clock gating: more than half of the power goes to the SRAM macros, so power barely follows activity. The event-based saving that makes Akida special is not there yet
⚠️ Four processors, not 80: a scaled-down functional counterpart, not a competitor. No affiliation with BrainChip

Lesson: the event-based datapath is the easy part. The memories decide everything: flip-flop memories broke the flow, SRAM macros fixed it, and the same macros now set the power floor.

🖼️ Block-coloured layouts of all three chips are in the first comment 👇

#ASIC #ChipDesign #NeuromorphicComputing #SKY130 #OpenSourceSilicon #Verilog #RISCV
