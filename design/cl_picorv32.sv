// cl_picorv32: AWS F2 custom logic wrapping rv_soc (PicoRV32 + 64 KiB RAM).
// The host reaches rv_soc through the OCL AXI-Lite BAR (AppPF0 BAR0).
// Structure follows the cl_axil_reg_access example; the ILA is left out.

`include "cl_picorv32_defines.vh"

module cl_picorv32
(
  `include "cl_ports.vh"
);

`include "cl_id_defines.vh"
`include "unused_flr_template.inc"
`include "unused_ddr_template.inc"
`include "unused_cl_sda_template.inc"
`include "unused_apppf_irq_template.inc"
`include "unused_dma_pcis_template.inc"
`include "unused_pcim_template.inc"

  assign cl_sh_id0 = `CL_SH_ID0;
  assign cl_sh_id1 = `CL_SH_ID1;

  logic [31:0] awaddr, wdata, araddr, rdata;
  logic        awvalid, awready, wvalid, wready, bvalid, bready;
  logic        arvalid, arready, rvalid, rready;
  logic [1:0]  bresp, rresp;

  // Pipeline stage between the shell and the CL for timing
  axi_register_slice_light AXIL_OCL_REG_SLC (
    .aclk          (clk_main_a0),
    .aresetn       (rst_main_n),
    .s_axi_awaddr  (ocl_cl_awaddr),
    .s_axi_awprot  (`AXI_PROT_DEFAULT),
    .s_axi_awvalid (ocl_cl_awvalid),
    .s_axi_awready (cl_ocl_awready),
    .s_axi_wdata   (ocl_cl_wdata),
    .s_axi_wstrb   (ocl_cl_wstrb),
    .s_axi_wvalid  (ocl_cl_wvalid),
    .s_axi_wready  (cl_ocl_wready),
    .s_axi_bresp   (cl_ocl_bresp),
    .s_axi_bvalid  (cl_ocl_bvalid),
    .s_axi_bready  (ocl_cl_bready),
    .s_axi_araddr  (ocl_cl_araddr),
    .s_axi_arprot  (`AXI_PROT_DEFAULT),
    .s_axi_arvalid (ocl_cl_arvalid),
    .s_axi_arready (cl_ocl_arready),
    .s_axi_rdata   (cl_ocl_rdata),
    .s_axi_rresp   (cl_ocl_rresp),
    .s_axi_rvalid  (cl_ocl_rvalid),
    .s_axi_rready  (ocl_cl_rready),
    .m_axi_awaddr  (awaddr),
    .m_axi_awprot  (),
    .m_axi_awvalid (awvalid),
    .m_axi_awready (awready),
    .m_axi_wdata   (wdata),
    .m_axi_wstrb   (),
    .m_axi_wvalid  (wvalid),
    .m_axi_wready  (wready),
    .m_axi_bresp   (bresp),
    .m_axi_bvalid  (bvalid),
    .m_axi_bready  (bready),
    .m_axi_araddr  (araddr),
    .m_axi_arvalid (arvalid),
    .m_axi_arready (arready),
    .m_axi_rdata   (rdata),
    .m_axi_rresp   (rresp),
    .m_axi_rvalid  (rvalid),
    .m_axi_rready  (rready)
  );

  rv_soc SOC (
    .clk       (clk_main_a0),
    .rst_n     (rst_main_n),
    .s_awaddr  (awaddr),
    .s_awvalid (awvalid),
    .s_awready (awready),
    .s_wdata   (wdata),
    .s_wvalid  (wvalid),
    .s_wready  (wready),
    .s_bresp   (bresp),
    .s_bvalid  (bvalid),
    .s_bready  (bready),
    .s_araddr  (araddr),
    .s_arvalid (arvalid),
    .s_arready (arready),
    .s_rdata   (rdata),
    .s_rresp   (rresp),
    .s_rvalid  (rvalid),
    .s_rready  (rready)
  );

`ifndef SIMULATION
  cl_debug_bridge CL_DEBUG_BRIDGE (
    .clk                (clk_main_a0),
    .S_BSCAN_drck       (drck),
    .S_BSCAN_shift      (shift),
    .S_BSCAN_tdi        (tdi),
    .S_BSCAN_update     (update),
    .S_BSCAN_sel        (sel),
    .S_BSCAN_tdo        (tdo),
    .S_BSCAN_tms        (tms),
    .S_BSCAN_tck        (tck),
    .S_BSCAN_runtest    (runtest),
    .S_BSCAN_reset      (reset),
    .S_BSCAN_capture    (capture),
    .S_BSCAN_bscanid_en (bscanid_en)
  );
`endif

endmodule
