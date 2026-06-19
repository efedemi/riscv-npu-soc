# RISC-V NPU SoC — simulation shortcuts
SRC := rtl/rv32i_core.sv rtl/systolic_mm.sv rtl/npu_periph.sv rtl/soc_top.sv tb/soc_tb.sv

sim:          ## Compile + run the SoC testbench
	iverilog -g2012 -o sim.out $(SRC)
	vvp sim.out

firmware:     ## Re-assemble firmware.s -> hex
	python tools/assemble.py firmware/firmware.s

wave: sim     ## Run, then open waveforms in GTKWave
	gtkwave soc.vcd

clean:
	rm -f sim.out *.vcd *.log

.PHONY: sim firmware wave clean
