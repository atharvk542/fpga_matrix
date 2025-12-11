// Convolution Controller - performs 2D convolution using 4 MACs
// Computes 4 output pixels in parallel (2x2 tile), outputs row-by-row
// Uses 3x3 kernel on 8x8 image = 6x6 output

module ConvController #(
    parameter WORD_WIDTH = 8,
    parameter ACC_W = 16,
    parameter IMG_W = 8,      // Input image width
    parameter IMG_H = 8,      // Input image height
    parameter CLK_FREQ = 25000000,
    parameter BAUD = 115200,
    parameter FRAC_BITS = 0,  // Fixed-point fractional bits (0 = integer mode)
    parameter USE_CUSTOM_IMAGE = 1  // 0=test pattern, 1=custom image from image_bram.v
)(
    input clk,
    input reset,
    output reg done,
    output wire uart_tx,
    output wire uart_busy_out
);

    // Output image size (valid convolution, no padding)
    localparam OUT_W = IMG_W - 2;  // 6 for 8x8 input
    localparam OUT_H = IMG_H - 2;  // 6 for 8x8 input
    localparam TILES_X = (OUT_W + 1) / 2;  // 3 tiles across
    localparam TILES_Y = (OUT_H + 1) / 2;  // 3 tiles down

    // FSM states
    localparam IDLE        = 4'd0,
               INIT_TILE   = 4'd1,
               WAIT_RESET  = 4'd2,
               LOAD_K      = 4'd3,
               WAIT_BRAM   = 4'd4,
               COMPUTE     = 4'd5,
               NEXT_K      = 4'd6,
               LATCH       = 4'd7,
               WAIT_LATCH  = 4'd8,
               SEND_UART   = 4'd9,
               WAIT_UART   = 4'd10,
               NEXT_COL    = 4'd11,
               NEXT_ROW    = 4'd12,
               DONE_STATE  = 4'd13;

    reg [3:0] state;

    // Tile position (which 2x2 output tile)
    // widened to support larger images (up to 64x64)
    reg [5:0] tile_x;
    reg [5:0] tile_y;
    
    // Which row of tile we're outputting (0 or 1)
    reg local_row;
    
    // Kernel index (0-8 for 3x3)
    reg [3:0] k_idx;
    
    // UART column within row (0 or 1)
    reg uart_col;
    
    // MAC control signals
    reg reset_acc;
    reg enabled;

    // Kernel position for banks
    reg [3:0] kernel_pos;
    
    // Pixel values from image banks (4 pixels for 2x2 tile)
    wire signed [WORD_WIDTH-1:0] img_pixel [0:3];
    
    // Kernel weight (same for all MACs)
    wire signed [WORD_WIDTH-1:0] kernel_val;

    // Current output position (widened to address full image)
    wire [6:0] base_out_row = tile_y * 2;
    wire [6:0] base_out_col = tile_x * 2;

    // Image bank instances - one per output pixel in 2x2 tile
    genvar p;
    generate
        for (p = 0; p < 4; p = p + 1) begin : IMG_BANKS
            ImageBank #(
                .DATA_W(WORD_WIDTH),
                .IMG_W(IMG_W),
                .IMG_H(IMG_H),
                .USE_CUSTOM_IMAGE(USE_CUSTOM_IMAGE)
            ) img_bank (
                .clk(clk),
                .out_row(base_out_row + p[1]),  // +0 or +1 for row
                .out_col(base_out_col + p[0]),  // +0 or +1 for col
                .k_idx(kernel_pos),
                .pixel(img_pixel[p])
            );
        end
    endgenerate

    // Single kernel bank
    KernelBank #(
        .DATA_W(WORD_WIDTH)
    ) kern_bank (
        .clk(clk),
        .k_idx(kernel_pos),
        .weight(kernel_val)
    );

    // MAC array - 4 MACs computing 2x2 output tile in parallel
    wire signed [ACC_W-1:0] mac_out [0:3];
    reg signed [ACC_W-1:0] results [0:3];
    
    generate
        for (p = 0; p < 4; p = p + 1) begin : MACS
            ConvMac #(
                .DATA_W(WORD_WIDTH),
                .ACC_W(ACC_W),
                .FRAC_BITS(FRAC_BITS)
            ) mac_inst (
                .clk(clk),
                .reset_acc(reset_acc),
                .enabled(enabled),
                .pixel(img_pixel[p]),
                .weight(kernel_val),
                .acc_out(mac_out[p])
            );
        end
    endgenerate

    // UART
    reg [ACC_W-1:0] uart_data;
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
        .data_in(uart_data),
        .send(uart_send),
        .newline(uart_newline),
        .tx(uart_tx),
        .busy(uart_busy)
    );

    assign uart_busy_out = uart_busy;

    // Output is row-by-row:
    // For each row of output image:
    //   For each tile column:
    //     Compute 2x2 tile, output just the current row (2 pixels)
    //   Then go back and output second row of all tiles

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            tile_x <= 0;
            tile_y <= 0;
            local_row <= 0;
            k_idx <= 0;
            uart_col <= 0;
            done <= 0;
            reset_acc <= 0;
            enabled <= 0;
            uart_send <= 0;
            uart_newline <= 0;
            kernel_pos <= 0;
            results[0] <= 0;
            results[1] <= 0;
            results[2] <= 0;
            results[3] <= 0;
        end else begin
            reset_acc <= 0;
            enabled <= 0;
            uart_send <= 0;

            case (state)
                IDLE: begin
                    tile_x <= 0;
                    tile_y <= 0;
                    local_row <= 0;
                    state <= INIT_TILE;
                end

                INIT_TILE: begin
                    reset_acc <= 1;
                    k_idx <= 0;
                    kernel_pos <= 0;
                    state <= WAIT_RESET;
                end

                WAIT_RESET: begin
                    state <= LOAD_K;
                end

                LOAD_K: begin
                    kernel_pos <= k_idx;
                    state <= WAIT_BRAM;
                end

                WAIT_BRAM: begin
                    state <= COMPUTE;
                end

                COMPUTE: begin
                    enabled <= 1;
                    state <= NEXT_K;
                end

                NEXT_K: begin
                    if (k_idx < 8) begin
                        k_idx <= k_idx + 1;
                        state <= LOAD_K;
                    end else begin
                        state <= LATCH;
                    end
                end

                LATCH: begin
                    results[0] <= mac_out[0];
                    results[1] <= mac_out[1];
                    results[2] <= mac_out[2];
                    results[3] <= mac_out[3];
                    uart_col <= 0;
                    state <= WAIT_LATCH;
                end

                WAIT_LATCH: begin
                    state <= SEND_UART;
                end

                SEND_UART: begin
                    if (!uart_busy) begin
                        // Output based on local_row and uart_col
                        // local_row=0: results[0], results[1]
                        // local_row=1: results[2], results[3]
                        if (local_row == 0)
                            uart_data <= (uart_col == 0) ? results[0] : results[1];
                        else
                            uart_data <= (uart_col == 0) ? results[2] : results[3];
                        
                        uart_send <= 1;
                        // Newline at end of output row
                        uart_newline <= (uart_col == 1) && (tile_x == TILES_X - 1);
                        state <= WAIT_UART;
                    end
                end

                WAIT_UART: begin
                    if (!uart_busy) begin
                        if (uart_col == 0) begin
                            uart_col <= 1;
                            state <= SEND_UART;
                        end else begin
                            // Done with this tile's current row
                            state <= NEXT_COL;
                        end
                    end
                end

                NEXT_COL: begin
                    if (tile_x < TILES_X - 1) begin
                        // Next tile column, same row
                        tile_x <= tile_x + 1;
                        state <= INIT_TILE;
                    end else begin
                        // End of row
                        state <= NEXT_ROW;
                    end
                end

                NEXT_ROW: begin
                    tile_x <= 0;
                    if (local_row == 0) begin
                        // Output second row of this tile row
                        local_row <= 1;
                        state <= INIT_TILE;
                    end else begin
                        // Move to next tile row
                        local_row <= 0;
                        if (tile_y < TILES_Y - 1) begin
                            tile_y <= tile_y + 1;
                            state <= INIT_TILE;
                        end else begin
                            state <= DONE_STATE;
                        end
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


// Simple MAC for convolution
module ConvMac #(
    parameter DATA_W = 8,
    parameter ACC_W = 16,
    parameter FRAC_BITS = 0   // Fixed-point fractional bits
)(
    input clk,
    input reset_acc,
    input enabled,
    input signed [DATA_W-1:0] pixel,
    input signed [DATA_W-1:0] weight,
    output reg signed [ACC_W-1:0] acc_out
);
    reg signed [ACC_W-1:0] acc_internal;
    
    always @(posedge clk) begin
        if (reset_acc) begin
            acc_internal <= 0;
            acc_out <= 0;
        end else if (enabled) begin
            acc_internal <= acc_internal + pixel * weight;
            // Apply fixed-point scaling continuously (for convolution, scale at end)
            // For now, output scaled version
            acc_out <= (FRAC_BITS > 0) ? (acc_internal >>> FRAC_BITS) : acc_internal;
        end
    end
endmodule
