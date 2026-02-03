# Brainfuck Soft-Core Processor (VHDL)

A hardware implementation of an interpreter for the esoteric programming language **Brainfuck**. Designed as an academic project for the **Design of Computer Systems (INP)** course at FIT VUT.

## 📝 Overview
This project implements a programmable logic circuit that executes Brainfuck code. Instead of software interpretation, the logic is handled directly by a custom **Finite State Machine (FSM)** describing the processor's control unit.

## ⚙️ Architecture
The design is described in **VHDL** at the Register Transfer Level (RTL).

* **Control Unit:** A Finite State Machine (FSM) that fetches instructions and controls the data path.
* **Data Path:** Contains the Instruction Pointer (PC), Data Pointer (PTR), and Arithmetic Logic Unit (ALU) for increment/decrement operations.
* **Memory Interface:** Logic to interact with the data tape (RAM) and program memory (ROM).

## 💻 Supported Instruction Set
The processor supports the standard Brainfuck commands mapped to hardware operations:

| Command | Action | Hardware Logic |
| :---: | :--- | :--- |
| `>` | Increment pointer | `ptr <= ptr + 1` |
| `<` | Decrement pointer | `ptr <= ptr - 1` |
| `+` | Increment value | `mem[ptr] <= mem[ptr] + 1` |
| `-` | Decrement value | `mem[ptr] <= mem[ptr] - 1` |
| `.` | Output byte | Write to Output Register |
| `,` | Input byte | Read from Input Register |
| `[` | Jump forward | `if (mem[ptr] == 0) PC <= jump_target` |
| `]` | Jump backward | `if (mem[ptr] != 0) PC <= loop_start` |

## 🛠 Tech Stack
* **Language:** VHDL
* **Simulation:** ModelSim / Vivado
* **Target:** FPGA (Generic / FitKit3)

## ⚠️ Academic Integrity Disclaimer
This repository contains the source code for a university project. It is published for **educational and portfolio purposes only**.
Current students of FIT VUT are strongly advised **not to copy** any part of this code for their own assignments, as it may violate academic integrity policies and result in disciplinary action.
