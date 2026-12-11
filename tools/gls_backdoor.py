"""Writes the backdoor loader of tb/tb_1000x.v for gate-level runs (build/gls/backdoor.vh): task bd_load(which, node, np)
copies the first NW<which> words of mem<which> into the weight SRAM model of processor np of tile `node`, the same words
the SPI load task writes. Verilog cannot index an instance path with a variable, hence one case per node and processor.
Usage: python3 tools/gls_backdoor.py [nodes] > build/gls/backdoor.vh"""
import sys

NODES = int(sys.argv[1]) if len(sys.argv) > 1 else 20
out = ["    task bd_load(input integer which, input integer node, input integer np);",
       "        integer k, nw;",
       "        begin",
       "            nw = which == 0 ? NW0 : which == 1 ? NW1 : which == 2 ? NW2 : NW3;",
       "            for (k = 0; k < nw; k = k + 1)",
       "                case (node * 4 + np)"]
for n in range(NODES):
    for p in range(4):
        out.append("                %d: dut.\\g_node[%d].u_tile .\\g_m[%d].u_wmem.g512.u_sram .mem[k] =" % (n * 4 + p, n, p))
        out.append("                       which == 0 ? mem0[k] : which == 1 ? mem1[k] : which == 2 ? mem2[k] : mem3[k];")
out += ["                endcase",
        "        end",
        "    endtask"]
print("\n".join(out))
