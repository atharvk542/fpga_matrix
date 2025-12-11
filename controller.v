// GPU Controller - orchestrates block-wise matrix multiplication
// Computes C[M×P] = A[M×N] × B[N×P] using TILE_WIDTH×TILE_WIDTH MAC array
// Outputs tiles immediately after computation (no result buffer)

module Controller #(
    parameter ADDR_W = 4,     // Reduced: max 15x15 matrices
    parameter WORD_WIDTH = 8,
    parameter ACC_W = 16,
    parameter TILE_WIDTH = 2,
    parameter M = 4,          // Rows of A and C
    parameter N = 4,          // Cols of A, Rows of B
    parameter P = 4,          // Cols of B and C
    parameter CLK_FREQ = 25000000,
    parameter BAUD = 115200,
    parameter FRAC_BITS = 0   // Fixed-point fractional bits
)(
    input clk,
    input reset,
    output reg reset_acc,
    output reg start_tile,
    output reg enabled,
    output reg latch_result,
    output reg done,
    output wire uart_tx,
    output wire uart_busy_out
);

    // Calculate number of tiles
    localparam TILES_M = (M + TILE_WIDTH - 1) / TILE_WIDTH;
    localparam TILES_P = (P + TILE_WIDTH - 1) / TILE_WIDTH;

    // FSM states
    localparam IDLE          = 4'd0,
               WAIT_START    = 4'd1,
               SETUP_TILE    = 4'd2,
               INIT_TILE     = 4'd3,
               WAIT_RESET    = 4'd4,
               WAIT_BRAM1    = 4'd5,
               LOAD_VALUES   = 4'd6,
               COMPUTE       = 4'd7,
               WAIT_BRAM2    = 4'd8,
               WAIT_BRAM3    = 4'd9,
               LATCH_TILE    = 4'd10,
               WAIT_LATCH    = 4'd11,
               SEND_UART     = 4'd12,
               WAIT_UART     = 4'd13,
               NEXT_COL_TILE = 4'd14,
               NEXT_ROW_IN_TILE = 4'd15,
               DONE_STATE    = 5'd16;

    reg [4:0] state;

    // Tile position counters
    reg [7:0] tile_row;       // Current tile row being output
    reg [7:0] tile_col;       // Current tile column being computed/output
    
    // Row within tile being output (0 to TILE_WIDTH-1)
    reg [3:0] local_row;
    
    // Inner loop counter for computation
    reg [7:0] k;
    
    // UART output column within tile
    reg [3:0] uart_col_idx;
    
    // Valid columns in current tile (for edge handling)
    reg [3:0] tile_cols_valid;

    // Loop variable
    integer loop_idx;

    // Bank addresses
    reg [ADDR_W-1:0] addrA[0:TILE_WIDTH-1];
    wire signed [WORD_WIDTH-1:0] doutA[0:TILE_WIDTH-1];
    reg [ADDR_W-1:0] addrB[0:TILE_WIDTH-1];
    wire signed [WORD_WIDTH-1:0] doutB[0:TILE_WIDTH-1];

    // Row/column select for banks
    reg [ADDR_W-1:0] rowA[0:TILE_WIDTH-1];
    reg [ADDR_W-1:0] colB[0:TILE_WIDTH-1];

    // Direct wires from BRAM to MACs
    wire signed [WORD_WIDTH-1:0] A_values[0:TILE_WIDTH-1];
    wire signed [WORD_WIDTH-1:0] B_values[0:TILE_WIDTH-1];
    
    // Instantiate A and B banks
    genvar i;
    generate
        for (i = 0; i < TILE_WIDTH; i = i + 1) begin : BANKS
            A_bank #(
                .ADDR_W(ADDR_W),
                .DATA_W(WORD_WIDTH),
                .M(M),
                .N(N)
            ) bank_A (
                .clk(clk),
                .row(rowA[i]),
                .col(addrA[i]),
                .dout(doutA[i])
            );

            B_bank #(
                .ADDR_W(ADDR_W),
                .DATA_W(WORD_WIDTH),
                .N(N),
                .P(P)
            ) bank_B (
                .clk(clk),
                .row(addrB[i]),
                .col(colB[i]),
                .dout(doutB[i])
            );
            
            assign A_values[i] = doutA[i];
            assign B_values[i] = doutB[i];
        end
    endgenerate

    // MAC array
    wire signed [ACC_W-1:0] mac_results[0:TILE_WIDTH-1][0:TILE_WIDTH-1];
    wire valid_flags[0:TILE_WIDTH-1][0:TILE_WIDTH-1];
    genvar j;
    generate
        for (i = 0; i < TILE_WIDTH; i = i + 1) begin : ROW
            for (j = 0; j < TILE_WIDTH; j = j + 1) begin : COL
                Mac #(
                    .ROW(i),
                    .COL(j),
                    .DATA_W(WORD_WIDTH),
                    .ACC_W(ACC_W),
                    .FRAC_BITS(FRAC_BITS)
                ) mac_inst (
                    .clk(clk),
                    .reset_acc(reset_acc),
                    .start_tile(start_tile),
                    .enabled(enabled),
                    .a_in(A_values[i]),
                    .b_in(B_values[j]),
                    .latch_result(latch_result),
                    .result_out(mac_results[i][j]),
                    .result_valid(valid_flags[i][j])
                );
            end
        end
    endgenerate

    // UART signals
    reg [ACC_W-1:0] uart_data_in;
    reg uart_send;
    reg uart_newline;
    wire uart_busy;

    UART_Formatter #(
        .DATA_W(ACC_W),
        .CLK_FREQ(CLK_FREQ),
        .BAUD(BAUD)
    ) uart_inst (
        .clk(clk),
        .reset(reset),
        .data_in(uart_data_in),
        .send(uart_send),
        .newline(uart_newline),
        .tx(uart_tx),
        .busy(uart_busy)
    );

    assign uart_busy_out = uart_busy;

    // Main FSM
    // Strategy: For each matrix row, compute and output all tiles in that row
    // tile_row: which tile row (also determines which matrix rows)
    // local_row: which row within the tile (0 to TILE_WIDTH-1)
    // tile_col: which tile column (iterate through all for each local_row)
    
    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            tile_row <= 0;
            tile_col <= 0;
            local_row <= 0;
            k <= 0;
            uart_col_idx <= 0;
            tile_cols_valid <= 0;
            done <= 0;
            reset_acc <= 0;
            start_tile <= 0;
            enabled <= 0;
            latch_result <= 0;
            uart_send <= 0;
            uart_newline <= 0;
            for (loop_idx = 0; loop_idx < TILE_WIDTH; loop_idx = loop_idx + 1) begin
                addrA[loop_idx] <= 0;
                addrB[loop_idx] <= 0;
                rowA[loop_idx] <= 0;
                colB[loop_idx] <= 0;
            end
        end else begin
            // Default outputs
            reset_acc <= 0;
            start_tile <= 0;
            enabled <= 0;
            latch_result <= 0;
            uart_send <= 0;

            case (state)
                IDLE: begin
                    tile_row <= 0;
                    tile_col <= 0;
                    local_row <= 0;
                    state <= WAIT_START;
                end

                WAIT_START: begin
                    // Extra wait to ensure all registers are stable after reset
                    state <= SETUP_TILE;
                end

                SETUP_TILE: begin
                    // tile_row, tile_col, local_row are now stable
                    // Calculate valid columns for edge handling
                    if (tile_col * TILE_WIDTH + TILE_WIDTH <= P)
                        tile_cols_valid <= TILE_WIDTH;
                    else
                        tile_cols_valid <= P - tile_col * TILE_WIDTH;
                    state <= INIT_TILE;
                end

                INIT_TILE: begin
                    reset_acc <= 1;
                    start_tile <= 1;
                    k <= 0;
                    
                    for (loop_idx = 0; loop_idx < TILE_WIDTH; loop_idx = loop_idx + 1) begin
                        rowA[loop_idx] <= tile_row * TILE_WIDTH + loop_idx;
                        colB[loop_idx] <= tile_col * TILE_WIDTH + loop_idx;
                        addrA[loop_idx] <= 0;
                        addrB[loop_idx] <= 0;
                    end
                    state <= WAIT_RESET;
                end

                WAIT_RESET: begin
                    // Wait for MAC reset to complete, addresses now stable
                    state <= WAIT_BRAM1;
                end

                WAIT_BRAM1: begin
                    state <= LOAD_VALUES;
                end

                LOAD_VALUES: begin
                    state <= COMPUTE;
                end

                COMPUTE: begin
                    enabled <= 1;
                    
                    if (k >= N - 1) begin
                        state <= LATCH_TILE;
                    end else begin
                        state <= WAIT_BRAM2;
                    end
                end

                WAIT_BRAM2: begin
                    k <= k + 1;
                    for (loop_idx = 0; loop_idx < TILE_WIDTH; loop_idx = loop_idx + 1) begin
                        addrA[loop_idx] <= k + 1;
                        addrB[loop_idx] <= k + 1;
                    end
                    state <= WAIT_BRAM3;
                end
                
                WAIT_BRAM3: begin
                    state <= LOAD_VALUES;
                end

                LATCH_TILE: begin
                    latch_result <= 1;
                    uart_col_idx <= 0;
                    state <= WAIT_LATCH;
                end

                WAIT_LATCH: begin
                    // Wait for mac_results to be valid after latch
                    state <= SEND_UART;
                end

                SEND_UART: begin
                    // Output only the current local_row from this tile
                    if (!uart_busy) begin
                        uart_data_in <= mac_results[local_row][uart_col_idx];
                        uart_send <= 1;
                        // Newline only at end of full matrix row
                        uart_newline <= (uart_col_idx == tile_cols_valid - 1) && 
                                       (tile_col == TILES_P - 1);
                        state <= WAIT_UART;
                    end
                end

                WAIT_UART: begin
                    if (!uart_busy) begin
                        if (uart_col_idx < tile_cols_valid - 1) begin
                            // More columns in this tile row
                            uart_col_idx <= uart_col_idx + 1;
                            state <= SEND_UART;
                        end else begin
                            // Done with this tile's row
                            state <= NEXT_COL_TILE;
                        end
                    end
                end

                NEXT_COL_TILE: begin
                    // Move to next tile column (same local_row)
                    if (tile_col < TILES_P - 1) begin
                        tile_col <= tile_col + 1;
                        state <= SETUP_TILE;  // Compute next tile
                    end else begin
                        // Finished all tiles for this matrix row
                        state <= NEXT_ROW_IN_TILE;
                    end
                end

                NEXT_ROW_IN_TILE: begin
                    // Move to next row
                    if (local_row < TILE_WIDTH - 1 && 
                        tile_row * TILE_WIDTH + local_row + 1 < M) begin
                        // Next row within same tile row
                        local_row <= local_row + 1;
                        tile_col <= 0;
                        state <= SETUP_TILE;
                    end else if (tile_row < TILES_M - 1) begin
                        // Next tile row
                        tile_row <= tile_row + 1;
                        tile_col <= 0;
                        local_row <= 0;
                        state <= SETUP_TILE;
                    end else begin
                        // All done
                        state <= DONE_STATE;
                    end
                end

                DONE_STATE: begin
                    done <= 1;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
