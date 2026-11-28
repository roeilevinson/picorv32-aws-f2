// rv_soc: PicoRV32 (RV32IM) + 64 KiB RAM behind an AXI-Lite slave.
//
// Host (OCL) byte address map:
//   0x0000_0000  CTRL     RW  bit0 RUN: 1 releases the CPU from reset, 0 holds it in reset
//   0x0000_0004  STATUS   RO  bit0 RUN, bit1 DONE (CPU wrote DONE), bit2 TRAP (CPU halted on a fault)
//   0x0000_0008  RESULT   RO  last value the CPU wrote to its RESULT port
//   0x0000_000C  CYCLES   RO  clock cycles since RUN was set, frozen when DONE or TRAP
//   0x0000_0010  ID       RO  0x5256_3332 ("RV32")
//   0x0000_0014  SCRATCH  RW  free register for host-side read/write tests
//   0x0001_0000  RAM      RW  64 KiB, word access; host access only while RUN=0
//                              (reads while running return 0xBAAD_C0DE, writes are dropped)
//   other                 RO  0xDEAD_BEEF
//
// CPU address map:
//   0x0000_0000 - 0x0000_FFFF  RAM (code, data, stack; sp starts at 0x1_0000)
//   0x1000_0000  W  RESULT
//   0x1000_0004  W  DONE (any write sets STATUS.DONE)
//   0x1000_0008  R  CYCLES

module rv_soc #(
  parameter RAM_WORDS = 16384
) (
  input  logic        clk,
  input  logic        rst_n,

  input  logic [31:0] s_awaddr,
  input  logic        s_awvalid,
  output logic        s_awready,
  input  logic [31:0] s_wdata,
  input  logic        s_wvalid,
  output logic        s_wready,
  output logic [1:0]  s_bresp,
  output logic        s_bvalid,
  input  logic        s_bready,
  input  logic [31:0] s_araddr,
  input  logic        s_arvalid,
  output logic        s_arready,
  output logic [31:0] s_rdata,
  output logic [1:0]  s_rresp,
  output logic        s_rvalid,
  input  logic        s_rready
);

  localparam logic [31:0] ID_VALUE  = 32'h5256_3332;
  localparam logic [31:0] BAD_ADDR  = 32'hDEAD_BEEF;
  localparam logic [31:0] RAM_BUSY  = 32'hBAAD_C0DE;

  localparam logic [31:0] A_CTRL    = 32'h0000_0000;
  localparam logic [31:0] A_STATUS  = 32'h0000_0004;
  localparam logic [31:0] A_RESULT  = 32'h0000_0008;
  localparam logic [31:0] A_CYCLES  = 32'h0000_000C;
  localparam logic [31:0] A_ID      = 32'h0000_0010;
  localparam logic [31:0] A_SCRATCH = 32'h0000_0014;

  localparam logic [31:0] C_RESULT  = 32'h1000_0000;
  localparam logic [31:0] C_DONE    = 32'h1000_0004;
  localparam logic [31:0] C_CYCLES  = 32'h1000_0008;

  //--------------------------------------------------------------------------
  // Host registers
  //--------------------------------------------------------------------------
  logic        run = 1'b0;
  logic        done = 1'b0;
  logic [31:0] result = 32'h0;
  logic [31:0] cycles = 32'h0;
  logic [31:0] scratch = 32'h0;
  logic        trap;

  //--------------------------------------------------------------------------
  // AXI-Lite slave: accepts a write only when address and data are both
  // valid; reads take one extra cycle so the RAM output can be used.
  //--------------------------------------------------------------------------
  localparam logic [1:0] S_IDLE = 2'd0, S_WRESP = 2'd1, S_RWAIT = 2'd2, S_RRESP = 2'd3;
  logic [1:0]  state = S_IDLE;
  logic [31:0] rd_addr = 32'h0;

  wire do_write = (state == S_IDLE) && s_awvalid && s_wvalid;
  wire do_read  = (state == S_IDLE) && !do_write && s_arvalid;

  assign s_awready = do_write;
  assign s_wready  = do_write;
  assign s_arready = do_read;
  assign s_bvalid  = (state == S_WRESP);
  assign s_rvalid  = (state == S_RRESP);
  assign s_bresp   = 2'b00;
  assign s_rresp   = 2'b00;

  wire wr_is_ram = (s_awaddr[31:16] == 16'h0001);
  wire rd_is_ram = (rd_addr[31:16]  == 16'h0001);

  //--------------------------------------------------------------------------
  // RAM: one port, owned by the host while RUN=0 and by the CPU while RUN=1.
  // Written in the single-port byte-write template so Vivado maps it to BRAM.
  //--------------------------------------------------------------------------
  localparam AW = $clog2(RAM_WORDS);
  (* ram_style = "block" *) logic [31:0] ram [0:RAM_WORDS-1];

  logic [AW-1:0] ram_addr;
  logic [3:0]    ram_we;
  logic [31:0]   ram_wdata;
  logic [31:0]   ram_q;

  // CPU memory interface
  logic        mem_valid, mem_instr, mem_ready = 1'b0;
  logic [31:0] mem_addr, mem_wdata, mem_rdata;
  logic [3:0]  mem_wstrb;
  logic        mem_sel_ram = 1'b0;
  logic [31:0] mmio_q = 32'h0;

  wire cpu_req     = run && mem_valid && !mem_ready;
  wire cpu_ram_req = cpu_req && (mem_addr[31:16] == 16'h0000);

  always_comb begin
    if (run) begin
      ram_addr  = mem_addr[AW+1:2];
      ram_we    = cpu_ram_req ? mem_wstrb : 4'b0000;
      ram_wdata = mem_wdata;
    end else begin
      ram_addr  = do_write ? s_awaddr[AW+1:2] : s_araddr[AW+1:2];
      ram_we    = (do_write && wr_is_ram) ? 4'b1111 : 4'b0000;
      ram_wdata = s_wdata;
    end
  end

  always_ff @(posedge clk) begin
    for (int i = 0; i < 4; i++)
      if (ram_we[i]) ram[ram_addr][8*i +: 8] <= ram_wdata[8*i +: 8];
    ram_q <= ram[ram_addr];
  end

  //--------------------------------------------------------------------------
  // CPU memory responder: every request completes the cycle after it is seen
  //--------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    mem_ready <= cpu_req;
    if (cpu_req) begin
      mem_sel_ram <= (mem_addr[31:16] == 16'h0000);
      mmio_q      <= (mem_addr == C_CYCLES) ? cycles : 32'h0;
    end
  end
  assign mem_rdata = mem_sel_ram ? ram_q : mmio_q;

  //--------------------------------------------------------------------------
  // Registers and AXI state
  //--------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state   <= S_IDLE;
      run     <= 1'b0;
      done    <= 1'b0;
      result  <= 32'h0;
      cycles  <= 32'h0;
      scratch <= 32'h0;
    end else begin
      // CPU MMIO writes
      if (cpu_req && |mem_wstrb) begin
        if (mem_addr == C_RESULT) result <= mem_wdata;
        if (mem_addr == C_DONE)   done   <= 1'b1;
      end

      if (run && !done && !trap)
        cycles <= cycles + 32'd1;

      case (state)
        S_IDLE: begin
          if (do_write) begin
            case (s_awaddr)
              A_CTRL: begin
                // Rising edge of RUN starts a fresh run
                if (s_wdata[0] && !run) begin
                  done   <= 1'b0;
                  result <= 32'h0;
                  cycles <= 32'h0;
                end
                run <= s_wdata[0];
              end
              A_SCRATCH: scratch <= s_wdata;
              default: ;
            endcase
            state <= S_WRESP;
          end else if (do_read) begin
            rd_addr <= s_araddr;
            state   <= S_RWAIT;
          end
        end
        S_WRESP: if (s_bready) state <= S_IDLE;
        S_RWAIT: begin
          if (rd_is_ram)
            s_rdata <= run ? RAM_BUSY : ram_q;
          else case (rd_addr)
            A_CTRL:    s_rdata <= {31'h0, run};
            A_STATUS:  s_rdata <= {29'h0, trap, done, run};
            A_RESULT:  s_rdata <= result;
            A_CYCLES:  s_rdata <= cycles;
            A_ID:      s_rdata <= ID_VALUE;
            A_SCRATCH: s_rdata <= scratch;
            default:   s_rdata <= BAD_ADDR;
          endcase
          state <= S_RRESP;
        end
        S_RRESP: if (s_rready) state <= S_IDLE;
      endcase
    end
  end

  //--------------------------------------------------------------------------
  // CPU: RV32IM, stack at top of RAM
  //--------------------------------------------------------------------------
  picorv32 #(
    .ENABLE_COUNTERS   (1),
    .ENABLE_COUNTERS64 (0),
    .BARREL_SHIFTER    (1),
    .ENABLE_MUL        (1),
    .ENABLE_DIV        (1),
    .COMPRESSED_ISA    (0),
    .CATCH_MISALIGN    (1),
    .CATCH_ILLINSN     (1),
    .PROGADDR_RESET    (32'h0000_0000),
    .STACKADDR         (32'h0001_0000)
  ) cpu (
    .clk          (clk),
    .resetn       (rst_n && run),
    .trap         (trap),
    .mem_valid    (mem_valid),
    .mem_instr    (mem_instr),
    .mem_ready    (mem_ready),
    .mem_addr     (mem_addr),
    .mem_wdata    (mem_wdata),
    .mem_wstrb    (mem_wstrb),
    .mem_rdata    (mem_rdata),
    .mem_la_read  (),
    .mem_la_write (),
    .mem_la_addr  (),
    .mem_la_wdata (),
    .mem_la_wstrb (),
    .pcpi_valid   (),
    .pcpi_insn    (),
    .pcpi_rs1     (),
    .pcpi_rs2     (),
    .pcpi_wr      (1'b0),
    .pcpi_rd      (32'h0),
    .pcpi_wait    (1'b0),
    .pcpi_ready   (1'b0),
    .irq          (32'h0),
    .eoi          ()
  );

endmodule
