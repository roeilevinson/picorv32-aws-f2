// Testbench for rv_soc: acts as the host over AXI-Lite, the same way the
// F2 host program does over PCIe.
`timescale 1ns/1ps

module tb_rv_soc;

  logic clk = 0, rst_n = 0;
  always #2 clk = ~clk;  // 250 MHz, like clk_main_a0

  logic [31:0] awaddr = 0, wdata = 0, araddr = 0, rdata;
  logic awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
  logic awready, wready, bvalid, arready, rvalid;
  logic [1:0] bresp, rresp;

  rv_soc dut (
    .clk(clk), .rst_n(rst_n),
    .s_awaddr(awaddr), .s_awvalid(awvalid), .s_awready(awready),
    .s_wdata(wdata), .s_wvalid(wvalid), .s_wready(wready),
    .s_bresp(bresp), .s_bvalid(bvalid), .s_bready(bready),
    .s_araddr(araddr), .s_arvalid(arvalid), .s_arready(arready),
    .s_rdata(rdata), .s_rresp(rresp), .s_rvalid(rvalid), .s_rready(rready)
  );

  // Register map
  localparam CTRL = 32'h00, STATUS = 32'h04, RESULT = 32'h08, CYCLES = 32'h0C;
  localparam ID = 32'h10, SCRATCH = 32'h14, RAM = 32'h1_0000, OUT = RAM + 32'hE000;

  integer errors = 0;

  task automatic axi_write(input [31:0] a, input [31:0] d);
    @(negedge clk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1; #1;
    while (!(awready && wready)) @(negedge clk);
    @(negedge clk); awvalid = 0; wvalid = 0; bready = 1;
    while (!bvalid) @(negedge clk);
    @(negedge clk); bready = 0;
  endtask

  task automatic axi_read(input [31:0] a, output [31:0] d);
    @(negedge clk); araddr = a; arvalid = 1; #1;
    while (!arready) @(negedge clk);
    @(negedge clk); arvalid = 0; rready = 1;
    while (!rvalid) @(negedge clk);
    d = rdata;
    @(negedge clk); rready = 0;
  endtask

  task automatic check_reg(input [255:0] name, input [31:0] a, input [31:0] want);
    logic [31:0] got;
    axi_read(a, got);
    if (got === want) $display("  PASS  %0s = %0d (0x%08h)", name, got, got);
    else begin $display("  FAIL  %0s = 0x%08h, expected 0x%08h", name, got, want); errors++; end
  endtask

  logic [31:0] fw [0:16383];
  logic [31:0] v, status;
  integer nwords, i, cyc;
  reg [8*64-1:0] msg;

  initial begin
    for (i = 0; i < 16384; i++) fw[i] = 32'hxxxxxxxx;
    $readmemh("fw.hex", fw);
    nwords = 0;
    while (nwords < 16384 && fw[nwords] !== 32'hxxxxxxxx) nwords++;
    $display("Firmware: %0d words", nwords);

    repeat (5) @(posedge clk);
    rst_n = 1;

    $display("Register checks:");
    check_reg("ID", ID, 32'h5256_3332);
    axi_write(SCRATCH, 32'hCAFE_F00D);
    check_reg("SCRATCH", SCRATCH, 32'hCAFE_F00D);
    check_reg("unmapped", 32'h40, 32'hDEAD_BEEF);

    $display("Loading program into RAM...");
    for (i = 0; i < nwords; i++) axi_write(RAM + 4*i, fw[i]);
    axi_read(RAM + 4, v);
    if (v !== fw[1]) begin $display("  FAIL  RAM readback 0x%08h", v); errors++; end
    else $display("  PASS  RAM readback");

    $display("Running CPU...");
    axi_write(CTRL, 1);
    check_reg("RAM while running", RAM, 32'hBAAD_C0DE);
    cyc = 0;
    status = 0;
    while (!(status & 6) && cyc < 2000) begin
      axi_read(STATUS, status);
      repeat (1000) @(posedge clk);
      cyc++;
    end
    $display("  STATUS = 0x%0h (run=%0d done=%0d trap=%0d)", status, status[0], status[1], status[2]);
    if (status[2] || !status[1]) begin $display("  FAIL  CPU did not finish cleanly"); errors++; end

    check_reg("RESULT", RESULT, 5050);
    axi_read(CYCLES, v);
    $display("  CYCLES = %0d", v);

    axi_write(CTRL, 0);
    $display("Results block:");
    check_reg("magic", OUT + 0, 32'h5256_4F4B);
    check_reg("sum 1..100", OUT + 4, 5050);
    check_reg("primes < 1000", OUT + 8, 168);
    check_reg("fib(20)", OUT + 12, 6765);
    check_reg("12345*6789", OUT + 16, 83810205);
    check_reg("1000000/7", OUT + 20, 142857);
    axi_read(OUT + 24, v);
    $display("  checks took %0d CPU cycles", v);
    msg = 0;
    for (i = 0; i < 16; i++) begin
      axi_read(OUT + 28 + 4*i, v);
      msg[8*64-1-32*i -: 32] = {v[7:0], v[15:8], v[23:16], v[31:24]};
    end
    $display("  msg: \"%0s\"", msg);

    if (errors == 0) $display("\nALL TESTS PASSED");
    else $display("\n%0d TEST(S) FAILED", errors);
    $finish;
  end

  initial begin
    #50_000_000;
    $display("TIMEOUT");
    $finish;
  end

endmodule
