SRC := ../design/rv_soc.sv ../third_party/picorv32.v tb_rv_soc.sv

sim: fw.hex
	iverilog -g2012 -o tb.vvp -s tb_rv_soc $(SRC)
	vvp -n tb.vvp

lint:
	verilator --lint-only -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY \
	  --top-module rv_soc ../design/rv_soc.sv ../third_party/picorv32.v 2>&1 | grep -v picorv32.v || true

fw.hex:
	$(MAKE) -C ../firmware
	cp ../firmware/fw.hex .

clean:
	rm -f tb.vvp fw.hex

.PHONY: sim lint clean fw.hex
