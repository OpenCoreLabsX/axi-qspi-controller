<div align="center">

<img src="https://raw.githubusercontent.com/OpenCoreLabsX/apb-usart-core/36a802fc11f9a65acace85c78b591b82f889031f/banner.png" alt="OpenCoreLabsX Banner" width="100%">

# GitHub Readme Stats

Get dynamically generated GitHub stats on your READMEs!

<p>
  <img src="https://img.shields.io/badge/Language-SystemVerilog-blue?style=flat" alt="Language">
  <img src="https://img.shields.io/badge/Verification-UVM_1.2-brightgreen?style=flat" alt="Verification">
  <img src="https://img.shields.io/badge/Coverage-100%25-brightgreen?style=flat&logo=codecov" alt="Coverage">
  <img src="https://img.shields.io/badge/Status-Tapeout_Ready-success?style=flat" alt="Status">
  <img src="https://img.shields.io/badge/License-MIT-yellow?style=flat" alt="License">
</p>

[![Powered by OpenCoreLabsX](https://img.shields.io/badge/Powered%20by-OpenCoreLabsX-black?style=for-the-badge&logo=github)](https://github.com/OpenCoreLabsX)

</div>

---

# AXI QSPI Controller IP Core

AXI QSPI controller RTL written in SystemVerilog for MCU, SoC, and RISC-V based systems.

## Features

| Item | Description |
| --- | --- |
| Control interface | AXI4-Full register interface |
| Memory interface | AXI4 memory-mapped read interface |
| XIP | Execute-in-place read window with base/mask decode |
| XIP fast path | Quad I/O read command and continuous-read mode byte support |
| Flash modes | Standard SPI, Dual SPI, Quad SPI |
| Clocking | Configurable SPI clock divider |
| Commands | Read, program, erase, write-enable, status/config, and JEDEC ID command constants |
| Data path | TX/RX FIFO for command data transfer |
| Interrupts | Transfer done and error events |
| Status flags | Busy, done, error, TX empty, RX valid |

## XIP Registers

| Address | Name | Description |
| --- | --- | --- |
| `0x34` | `XIP_CTRL` | Bit 0 enables memory-mapped XIP reads |
| `0x38` | `XIP_BASE` | AXI memory window base address |
| `0x3C` | `XIP_MASK` | AXI address mask used for XIP hit decode |
| `0x40` | `XIP_CMD` | Optional read command override, 0 selects mode default |
| `0x44` | `XIP_MODE` | Bit 8 enables continuous-read mode byte, bits 7:0 hold the mode byte, default `0xA0` |

When XIP is enabled in Quad mode and `XIP_CMD` is zero, the memory interface selects
Quad I/O read command `0xEB` when `XIP_MODE[8]` is set. Clearing `XIP_MODE[8]`
selects the simpler Quad Output read command `0x6B`.

## Verification & Flash Model

The verification suite contains a behavioral QSPI flash model (`uvm/tb/qspi_flash_model.sv`) wired to the DUT's external SPI pins to support full-system read transactions and XIP execution.

* **Supported Read Commands:** Standard Read (`0x03`), Fast Read (`0x0B`), Dual Output (`0x3B`), Quad Output (`0x6B`), and Quad I/O (`0xEB`).
* **Continuous-Read Mode:** Decodes mode byte `0xA0` to skip the 8-bit command opcode phase on subsequent accesses.
* **Preload Methods:**
  * **Default initialization:** Pattern `mem[i] = i[7:0] ^ 8'hA5`.
  * **Module parameter:** Pass a hex file via `MEM_INIT_FILE` (`qspi_flash_model #(.MEM_INIT_FILE("image.hex"))`).
  * **Dynamic task:** Call `u_flash.load_mem_file("image.hex")` or `u_flash.write_byte(addr, data)`.

## Repository Structure

```text
.
|-- inc/        Global defines
|-- rtl/        Synthesizable AXI QSPI RTL
|-- filelist.f  RTL compile filelist
`-- Makefile    Verilator lint target
```

## Build

```sh
make lint
```
