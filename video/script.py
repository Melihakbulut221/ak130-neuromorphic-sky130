"""Narration of the AK130 video. (scene key, section label, narration). FULL is the long cut, SHORT the short one."""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
M = {c: json.load(open(os.path.join(ROOT, "results", c, "metrics_all.json"))) for c in ("pico", "m1500", "m1000", "pico_chip")}
cells = lambda c: int(M[c]["design__instance__count__stdcell"])
area = lambda c: M[c]["design__die__area"] * 1e-6
N = dict(c_pico=cells("pico"), c_1500=cells("m1500"), c_1000=cells("m1000"), a_pico=area("pico"), a_1500=area("m1500"), a_1000=area("m1000"),
         a_chip=area("pico_chip"), hold_buf=int(M["m1000"]["design__instance__count__hold_buffer"]))
k = lambda n: f"{round(n / 1000):d},000" if n >= 20000 else f"{round(n, -2):,}"
# the 80-processor chip: 20 hardened tiles (results/tile) in the top level m1000xt; sign-off numbers in results/m1000xt/signoff.json
XK = "m1000xt"
MX = json.load(open(os.path.join(ROOT, "results", XK, "signoff.json")))
MN = json.load(open(os.path.join(ROOT, "results", "tile", "metrics_all.json")))
M["node"] = MN
M["x"] = MX
XW, XH = MX["die_mm"]
ANT = int(MX.get("antenna__violating__nets", 0))
WORDS = {0: "No", 1: "One", 2: "Two", 3: "Three", 4: "Four", 5: "Five", 6: "Six", 7: "Seven", 8: "Eight", 9: "Nine"}
ANT_TXT = ("There are no antenna violations either." if ANT == 0 else
           f"{WORDS.get(ANT, str(ANT))} nets still break the antenna rule by a small margin; that is the one item left.")

FULL = [
    ("title", "Intro",
     "BrainChip's Akida chips run neural networks on events instead of frames. Can that idea be built on an open 130 nm process? "
     "I designed three chips on SkyWater SKY130 to find out, from Verilog all the way to layout, and then scaled the largest one to 80 neural processors. "
     "They are not copies. Only public information went in, and everything that is not published, I designed from scratch."),
    ("akida", "The idea",
     "The Akida idea is simple. A pixel that is zero sends nothing. Only non-zero activations travel through the chip, as small event words. "
     "Each neural processor receives events, looks up a few low-precision weights, and adds them to neuron potentials. "
     "The family has three members. The AKD1000 is a full system with a processor core and 80 neural processors. "
     "The AKD1500 is a co-processor without a CPU. And Akida Pico is a single engine that runs under one milliwatt."),
    ("family", "Three chips",
     "My versions are much smaller, but each one keeps the character of its counterpart. "
     "AK130-Pico has one neural processor that runs every layer in turn. "
     "AK130-1500 has four processors on an event mesh, driven over SPI. "
     "AK130-1000 adds a RISC-V CPU that runs the application, and on-chip learning."),
    ("core", "The neural processor",
     "All three share one processor core. An event is a 23 bit word: position, channel, a 4 bit value, and an end of frame flag. "
     "For every event the core walks through the affected neurons, reads the weights from an SRAM, and updates the potentials in a second SRAM. "
     "Weights are 1, 2, 4 or 8 bits. Potentials saturate at 16 bits. "
     "At the end of the frame, neurons above their threshold fire, and their events go to the next layer."),
    ("mesh", "The event mesh",
     "On the bigger chips, the processors sit on a configurable event mesh. Every sink picks one source. "
     "Two merge units join the outputs of two processors, so one large layer can be split across them. "
     "Events can also leave the chip on a parallel port and enter the next one. Two chips in a chain run one network together."),
    ("learn", "On-chip learning",
     "The last layer can learn on the chip. Its weights are single bits. "
     "When a labelled frame arrives, the winning neuron moves a few weights from inputs that were silent to inputs that were active. "
     "The number of weights never changes. With 20 labelled examples, the chip classifies 76 of 100 test images. Modest, but it happens entirely in hardware."),
    ("verify", "Verification",
     "Every chip is checked against a bit-exact Python model. 300 random networks on the small chip. Handwritten digits. "
     "MNIST on four processors. Keyword spotting on audio features. A network with memory across frames. Two chips in a chain. "
     "In all of them, the hardware gives the same answer as the model, neuron for neuron."),
    ("flow", "RTL to layout",
     "Then, physical design. All of it ran in the cloud, with open tools only. "
     "The first attempt built the memories from flip-flops. That became 52,000 cells and crashed the optimizer. "
     "Real SRAM macros from OpenRAM fixed that. "
     f"The biggest chip had a second problem: hold violations at the fast corner. Closing them took {N['hold_buf']:,} delay buffers."),
    ("layouts", "RTL to layout",
     f"Here are the results. AK130-Pico: {k(N['c_pico'])} cells and 2 memories on {N['a_pico']:.2f} mm². "
     f"AK130-1500: {k(N['c_1500'])} cells and 8 memories on {N['a_1500']:.1f} mm². "
     f"AK130-1000: {k(N['c_1000'])} cells and 10 memories on {N['a_1000']:.1f} mm². "
     "All three are clean: no routing or design rule errors in KLayout, layout matches schematic, no antenna violations, and timing is met at 20 MHz in every corner."),
    ("chip", "A full chip",
     "A core is not a chip. So the smallest one also got a pad ring: 8 signal pads, 8 power pads, corners and a core power ring. "
     "The open flow did not place these pads out of the box, so a script puts every cell in position. "
     "The result is 1.9 by 1.2 mm, and the test bench passes on the final netlist, driven through the pads."),
    ("scale", "80 processors",
     "One step was left. The AKD1000 has 80 neural processors, arranged as 20 nodes of four. AK130-1000X uses the same arrangement. "
     f"A node, with four processors and their event mesh, is laid out once as a block of {k(int(MN['design__instance__count__stdcell']))} cells. "
     "Then it is placed 20 times, each copy with its eight memories inside. "
     f"That gives 80 processors and 162 memory macros on a die of {XW:.1f} by {XH:.1f} mm. "
     "Between the nodes, events travel on a grid: each node listens to the host or to a neighbour. "
     "My first version let every node listen to every other node. Those wires did not fit into the channels between the memories, and the router gave up. "
     "The wires between the nodes are up to 15 mm long, so this chip runs at 16 MHz instead of 20. "
     "At that clock, routing is clean, the layout matches the netlist cell by cell, and timing is met in all three corners. "
     f"{ANT_TXT} "
     "In simulation, on the final netlist too, all 80 processors run together, and every result matches the model."),
    ("power", "Time and energy",
     "How fast is it? On the small chip, a handwritten digit takes 62 microseconds after the last event, and about 0.18 microjoules. "
     "MNIST on four processors takes 4.4 milliseconds. "
     "But the power barely depends on activity. More than half of it goes to the SRAM macros, which are clocked every cycle. "
     "Without clock gating, the event-based saving that makes Akida special is not there yet."),
    ("caveats", "Caveats",
     "So what is this, and what is it not? Nothing was fabricated. Every number comes from simulation and layout tools. "
     "Only the smallest chip has a pad ring. The memory and pad models exist for the typical corner only. "
     f"And 80 processors at 130 nm need a die of {XW * XH:.0f} mm². These chips are a functional counterpart, not a competitor."),
    ("outro", "Wrap-up",
     "Still, the answer is yes. Event-based neural processors, an event mesh, on-chip learning and a RISC-V system all fit on an open 130 nm process, "
     "even 80 processors on one die, with open tools, from Verilog to layout."),
]

SHORT = [
    ("title", "Intro",
     "BrainChip's Akida chips run neural networks on events instead of frames. Can that idea be built on an open 130 nm process? "
     "I designed three chips on SkyWater SKY130 to find out, then scaled the largest to 80 processors. Only public information went in."),
    ("family", "Three chips",
     "AK130-Pico has one neural processor. AK130-1500 has four processors on an event mesh. "
     "AK130-1000 adds a RISC-V CPU and on-chip learning."),
    ("core", "The neural processor",
     "They share one core. A pixel that is zero sends nothing. For every event the core reads low-precision weights from an SRAM "
     "and updates neuron potentials in a second SRAM."),
    ("verify", "Verification",
     "Every chip is checked against a bit-exact Python model: random networks, MNIST, keyword spotting, two chips in a chain. "
     "The hardware gives the same answer, neuron for neuron."),
    ("layouts", "RTL to layout",
     f"The layouts: {k(N['c_pico'])} cells on {N['a_pico']:.2f} mm², {k(N['c_1500'])} cells on {N['a_1500']:.1f} mm², "
     f"and {k(N['c_1000'])} cells on {N['a_1000']:.1f} mm². "
     "All three are clean, and timing is met at 20 MHz in every corner."),
    ("chip", "A full chip",
     "The smallest one also got a pad ring: 16 pads on 1.9 by 1.2 mm. The test bench passes through the pads."),
    ("scale", "80 processors",
     "The AKD1000 has 80 neural processors in 20 nodes. AK130-1000X follows it: one node of four processors is laid out once and placed 20 times. "
     f"80 processors and 162 memories on {XW:.1f} by {XH:.1f} mm, at 16 MHz. "
     "Routing is clean, layout matches the netlist, and timing is met in every corner."
     + ("" if ANT == 0 else f" {WORDS.get(ANT, str(ANT))} nets are still just over the antenna limit.")),
    ("caveats", "Caveats",
     "Nothing was fabricated. Every number comes from simulation and layout tools. And without clock gating, power barely depends on activity."),
    ("outro", "Wrap-up",
     "Still: event-based neural processors fit on an open 130 nm process, with open tools, from Verilog to layout."),
]
