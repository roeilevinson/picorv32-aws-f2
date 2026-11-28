#!/bin/bash
# Runs on the build instance (FPGA Developer AMI). Creates the cl_picorv32 CL inside
# aws-fpga from the cl_axil_reg_access example's build setup, then runs the full
# AWS flow (synthesis, place & route, tarball for create-fpga-image).
#
#   ~/cl_picorv32/build/run_build.sh        (expects this project copied to ~/cl_picorv32)
set -euo pipefail

SRC=~/cl_picorv32
AWS_FPGA=~/aws-fpga
AWS_FPGA_COMMIT=e1514ebc   # the commit tested on the F2 instance

[ -d $AWS_FPGA ] || git clone -q https://github.com/aws/aws-fpga $AWS_FPGA
git -C $AWS_FPGA checkout -q $AWS_FPGA_COMMIT

# Vendor setup scripts reference unset variables
set +u
source /opt/Xilinx/2025.2/Vivado/settings64.sh
cd $AWS_FPGA && source hdk_setup.sh
set -u

# Same directory depth as the example, so its relative script symlinks still resolve
EX=$AWS_FPGA/hdk/cl/examples/cl_demo/cl_axil_reg_access
CL=$AWS_FPGA/hdk/cl/examples/cl_demo/cl_picorv32
rm -rf $CL
mkdir -p $CL/design $CL/build
cp -a $EX/build/constraints $EX/build/scripts $CL/build/
cp $SRC/design/*.sv $SRC/design/*.vh $SRC/third_party/picorv32.v $CL/design/

cd $CL/build/scripts
mv synth_cl_axil_reg_access.tcl synth_cl_picorv32.tcl
sed -i '/ila_axil\.xci/d' synth_cl_picorv32.tcl   # no ILA in this design
# encrypt.tcl copies an explicit source list into the build
sed -i 's/cl_axil_reg_access/cl_picorv32/g' encrypt.tcl
sed -i '/design\/cl_picorv32\.sv/a file copy -force $CL_DIR/design/rv_soc.sv $src_post_enc_dir\nfile copy -force $CL_DIR/design/picorv32.v $src_post_enc_dir' encrypt.tcl
grep -n "file copy.*CL_DIR" encrypt.tcl

export CL_DIR=$CL
python3 aws_build_dcp_from_cl.py --cl cl_picorv32 --tag picorv32 --no-encrypt
echo "BUILD_DONE"
find $CL/build/checkpoints -name "*.tar" -newer $CL/design/rv_soc.sv
