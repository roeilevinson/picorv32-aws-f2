# Build on the F2 instance after `source ~/aws-fpga/sdk_setup.sh`
SDK_DIR ?= $(HOME)/aws-fpga/sdk

rv_run: rv_run.c
	gcc -std=gnu11 -O2 -Wall -Werror -I$(SDK_DIR)/userspace/include -o $@ $< \
	  -L$(SDK_DIR)/userspace/lib/so -lfpga_mgmt

clean:
	rm -f rv_run

.PHONY: clean
