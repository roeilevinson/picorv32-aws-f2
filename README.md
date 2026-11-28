# PicoRV32 on AWS F2

A RISC-V (RV32IM) PicoRV32 SoC running as custom logic on an AWS F2 FPGA. The host loads firmware into a 64 KiB BRAM over AXI-Lite, starts the CPU, and reads back the results and a cycle count.

- `design/`: SoC (`rv_soc.sv`) and AWS CL wrapper (`cl_picorv32.sv`)
- `third_party/picorv32.v`: PicoRV32 core (ISC license, YosysHQ)
- `firmware/`: bare-metal test program (`start.S`, `link.ld`, `main.c`)
- `software/rv_run.c`: host loader and runner (`fpga_pci_peek/poke` over OCL)
- `verif/`: simulation testbench
- `build/run_build.sh`: Vivado build inside aws-fpga; `build/out/post_route_timing.rpt` meets 250 MHz with +0.711 ns slack
- `explainer.html`: a step-by-step guide to the project with diagrams and interactive simulations
