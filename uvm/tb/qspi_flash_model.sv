/* verilator lint_off TIMESCALEMOD */
/* verilator lint_off EOFNEWLINE */
module qspi_flash_model #(
  parameter int MEM_SIZE_BYTES = 16 * 1024 * 1024, // 16 MB default
  parameter string MEM_INIT_FILE = ""
)(
  input  wire        sclk,
  input  wire        cs_n,
  inout  wire [3:0]  io
);

  // ── Memory Array ──────────────────────────────────────────────────
  logic [7:0] mem [0:MEM_SIZE_BYTES-1];

  // ── Supported Read Command Constants ──────────────────────────────
  localparam logic [7:0] CMD_READ_STD     = 8'h03; // Standard Read (0 dummy)
  localparam logic [7:0] CMD_FAST_READ    = 8'h0B; // Fast Read (8 dummy)
  localparam logic [7:0] CMD_READ_DUAL_O  = 8'h3B; // Dual Output Read (8 dummy)
  localparam logic [7:0] CMD_READ_QUAD_O  = 8'h6B; // Quad Output Read (8 dummy)
  localparam logic [7:0] CMD_READ_QUAD_IO = 8'hEB; // Quad I/O Read (mode + 4 dummy)
  localparam logic [7:0] MODE_CONT_READ   = 8'hA0; // Continuous Read Mode Byte

  // ── Protocol State Machine ────────────────────────────────────────
  typedef enum logic [2:0] {
    ST_IDLE,
    ST_CMD,
    ST_ADDR,
    ST_MODE,
    ST_DUMMY,
    ST_DATA
  } state_e;

  state_e      r_state;
  logic [7:0]  r_cmd;
  logic [23:0] r_addr;
  logic [3:0]  r_mode_hi;
  logic        r_cont_mode;
  int          r_bit_cnt;
  int          r_dummy_cnt;
  logic [7:0]  r_curr_byte;

  // ── Bidirectional I/O Control ─────────────────────────────────────
  logic [3:0]  r_io_oe;
  logic [3:0]  r_io_out;

  assign io[0] = r_io_oe[0] ? r_io_out[0] : 1'bz;
  assign io[1] = r_io_oe[1] ? r_io_out[1] : 1'bz;
  assign io[2] = r_io_oe[2] ? r_io_out[2] : 1'bz;
  assign io[3] = r_io_oe[3] ? r_io_out[3] : 1'bz;

  // ── Memory Initialization ─────────────────────────────────────────
  initial begin
    for (int i = 0; i < MEM_SIZE_BYTES; i++) begin
      mem[i] = i[7:0] ^ 8'hA5; // Deterministic default test pattern
    end
    if (MEM_INIT_FILE != "") begin
      $readmemh(MEM_INIT_FILE, mem);
    end
  end

  // ── Helper Verification Tasks ─────────────────────────────────────
  task automatic load_mem_file(input string file_path);
    $readmemh(file_path, mem);
  endtask

  task automatic write_byte(input logic [23:0] addr, input logic [7:0] data);
    if (32'(addr) < 32'(MEM_SIZE_BYTES)) begin
      mem[32'(addr)] = data;
    end
  endtask

  // ── Input Sampling (Posedge SCLK) ─────────────────────────────────
  always @(posedge sclk or posedge cs_n) begin
    if (cs_n) begin
      r_state     <= ST_IDLE;
      r_bit_cnt   <= 0;
      r_dummy_cnt <= 0;
    end else begin
      unique case (r_state)

        // ── Transaction Start ───────────────────────────────────────
        ST_IDLE: begin
          if (r_cont_mode) begin
            // Skip 8-bit CMD phase; start 24-bit address across 4 lines
            r_cmd       <= CMD_READ_QUAD_IO;
            r_addr      <= {20'd0, io[3:0]};
            r_bit_cnt   <= 4;
            r_state     <= ST_ADDR;
          end else begin
            r_cmd       <= {7'd0, io[0]};
            r_bit_cnt   <= 1;
            r_state     <= ST_CMD;
          end
        end

        // ── Command Decode Phase (1-bit on IO0) ─────────────────────
        ST_CMD: begin
          r_cmd <= {r_cmd[6:0], io[0]};
          if (r_bit_cnt == 7) begin
            r_bit_cnt <= 0;
            r_addr    <= 24'd0;
            r_state   <= ST_ADDR;
          end else begin
            r_bit_cnt <= r_bit_cnt + 1;
          end
        end

        // ── 24-Bit Address Phase ────────────────────────────────────
        ST_ADDR: begin
          if (r_cmd == CMD_READ_QUAD_IO) begin
            // 4 bits per clock cycle on IO[3:0]
            r_addr <= {r_addr[19:0], io[3:0]};
            if (r_bit_cnt == 20) begin
              r_bit_cnt <= 0;
              r_state   <= ST_MODE;
            end else begin
              r_bit_cnt <= r_bit_cnt + 4;
            end
          end else begin
            // 1 bit per clock cycle on IO0
            r_addr <= {r_addr[22:0], io[0]};
            if (r_bit_cnt == 23) begin
              r_bit_cnt <= 0;
              if (r_cmd == CMD_READ_STD) begin
                r_dummy_cnt <= 0;
                r_curr_byte <= mem[32'({r_addr[22:0], io[0]}) % 32'(MEM_SIZE_BYTES)];
                r_state     <= ST_DATA;
              end else begin
                r_dummy_cnt <= 8; // 8 dummy cycles for 0x0B, 0x3B, 0x6B
                r_state     <= ST_DUMMY;
              end
            end else begin
              r_bit_cnt <= r_bit_cnt + 1;
            end
          end
        end

        // ── Mode Byte Phase (Quad I/O 0xEB only) ────────────────────
        ST_MODE: begin
          if (r_bit_cnt == 0) begin
            r_mode_hi <= io[3:0];
            r_bit_cnt <= 4;
          end else begin
            // Latch continuous mode if mode byte is 0xA0
            r_cont_mode <= ({r_mode_hi, io[3:0]} == MODE_CONT_READ);
            r_dummy_cnt <= 4; // 4 dummy clock cycles for Quad I/O
            r_bit_cnt   <= 0;
            r_state     <= ST_DUMMY;
          end
        end

        // ── Dummy Clock Cycles ──────────────────────────────────────
        ST_DUMMY: begin
          if (r_dummy_cnt <= 1) begin
            r_curr_byte <= mem[32'(r_addr) % 32'(MEM_SIZE_BYTES)];
            r_bit_cnt   <= 0;
            r_state     <= ST_DATA;
          end else begin
            r_dummy_cnt <= r_dummy_cnt - 1;
          end
        end

        // ── Address Auto-Increment During Data Read ─────────────────
        ST_DATA: begin
          if ((r_cmd == CMD_READ_QUAD_IO || r_cmd == CMD_READ_QUAD_O) && (r_bit_cnt == 4)) begin
            r_addr      <= 24'((32'(r_addr) + 32'd1) % 32'(MEM_SIZE_BYTES));
            r_curr_byte <= mem[(32'(r_addr) + 32'd1) % 32'(MEM_SIZE_BYTES)];
            r_bit_cnt   <= 0;
          end else if (r_cmd == CMD_READ_DUAL_O && (r_bit_cnt == 6)) begin
            r_addr      <= 24'((32'(r_addr) + 32'd1) % 32'(MEM_SIZE_BYTES));
            r_curr_byte <= mem[(32'(r_addr) + 32'd1) % 32'(MEM_SIZE_BYTES)];
            r_bit_cnt   <= 0;
          end else if (r_bit_cnt == 7) begin
            r_addr      <= 24'((32'(r_addr) + 32'd1) % 32'(MEM_SIZE_BYTES));
            r_curr_byte <= mem[(32'(r_addr) + 32'd1) % 32'(MEM_SIZE_BYTES)];
            r_bit_cnt   <= 0;
          end else begin
            r_bit_cnt <= (r_cmd == CMD_READ_QUAD_IO || r_cmd == CMD_READ_QUAD_O) ? r_bit_cnt + 4 :
                         (r_cmd == CMD_READ_DUAL_O)                              ? r_bit_cnt + 2 :
                                                                                   r_bit_cnt + 1;
          end
        end

        default: r_state <= ST_IDLE;
      endcase
    end
  end

  // ── Output Driving (Negedge SCLK) ─────────────────────────────────
  always @(negedge sclk or posedge cs_n) begin
    if (cs_n) begin
      r_io_oe  <= 4'b0000;
      r_io_out <= 4'b0000;
    end else if (r_state == ST_DATA) begin
      unique case (r_cmd)
        CMD_READ_QUAD_IO, CMD_READ_QUAD_O: begin
          r_io_oe  <= 4'b1111;
          r_io_out <= (r_bit_cnt == 0) ? r_curr_byte[7:4] : r_curr_byte[3:0];
        end

        CMD_READ_DUAL_O: begin
          r_io_oe       <= 4'b0011;
          r_io_out[1:0] <= r_curr_byte[7 - r_bit_cnt -: 2];
          r_io_out[3:2] <= 2'b00;
        end

        CMD_READ_STD, CMD_FAST_READ: begin
          r_io_oe       <= 4'b0010;
          r_io_out[1]   <= r_curr_byte[7 - r_bit_cnt];
          r_io_out[0]   <= 1'b0;
          r_io_out[3:2] <= 2'b00;
        end

        default: begin
          r_io_oe       <= 4'b0010;
          r_io_out[1]   <= r_curr_byte[7 - r_bit_cnt];
          r_io_out[0]   <= 1'b0;
          r_io_out[3:2] <= 2'b00;
        end
      endcase
    end else begin
      r_io_oe <= 4'b0000; // High-Z during CMD, ADDR, MODE, DUMMY
    end
  end

endmodule
