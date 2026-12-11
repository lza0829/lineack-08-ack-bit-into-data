// 线答从机：系统时钟采样双线
// 起条件 → 七址+读写位 → 认答/拒答 → 可选拉钟 → 写字节(首字节=指针) / 读字节 → 停条件
module line_ack_slave #(
    parameter [6:0] MY_ADDR          = 7'h28,
    parameter       REG_N            = 8,
    parameter integer STRETCH_CYCLES = 0
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       scl_in,
    input  wire       sda_in,
    output reg        sda_oe,
    output reg        sda_drv,
    output reg        scl_oe,
    output reg        scl_drv,
    output reg        busy,
    output reg        stretching,
    output wire [7:0] reg_id,
    output wire [7:0] reg_status,
    output wire [7:0] reg_ctrl,
    output wire [7:0] reg_data,
    output wire [7:0] reg_count,
    output wire [7:0] reg_flags,
    output wire [7:0] reg_shadow,
    output wire [7:0] reg_ver
);
    localparam S_IDLE     = 4'd0;
    localparam S_ADDR     = 4'd1;
    localparam S_ACK_A    = 4'd2;
    localparam S_STRETCH  = 4'd3;
    localparam S_WR       = 4'd4;
    localparam S_ACK_W    = 4'd5;
    localparam S_RD       = 4'd6;
    localparam S_MACK     = 4'd7;

    reg [7:0] regs [0:REG_N-1];
    reg [3:0] state;
    reg [3:0] nbit; // 本字节已处理位数 0..8
    reg [7:0] sh;
    reg [7:0] sh_out;
    reg       is_read;
    reg       hit;
    reg [2:0] rptr;
    reg       have_ptr;
    reg       scl_q, sda_q;
    reg [15:0] stretch_left;

    wire scl_rise = scl_in & ~scl_q;
    wire scl_fall = ~scl_in & scl_q;
    wire start_c  = scl_in & ~sda_in & sda_q;
    wire stop_c   = scl_in & sda_in & ~sda_q;

    assign reg_id     = regs[0];
    assign reg_status = regs[1];
    assign reg_ctrl   = regs[2];
    assign reg_data   = regs[3];
    assign reg_count  = regs[4];
    assign reg_flags  = regs[5];
    assign reg_shadow = regs[6];
    assign reg_ver    = regs[7];

    task automatic rel_sda; begin sda_oe <= 1'b0; sda_drv <= 1'b1; end endtask
    task automatic low_sda; begin sda_oe <= 1'b1; sda_drv <= 1'b0; end endtask
    task automatic rel_scl; begin scl_oe <= 1'b0; scl_drv <= 1'b1; end endtask
    task automatic low_scl; begin scl_oe <= 1'b1; scl_drv <= 1'b0; end endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE; nbit <= 4'd0; sh <= 8'h00; sh_out <= 8'h00;
            is_read <= 1'b0; hit <= 1'b0; rptr <= 3'd0; have_ptr <= 1'b0;
            scl_q <= 1'b1; sda_q <= 1'b1; stretch_left <= 16'd0;
            busy <= 1'b0; stretching <= 1'b0;
            rel_sda; rel_scl;
            regs[0] <= 8'h5A; regs[1] <= 8'h00; regs[2] <= 8'h00; regs[3] <= 8'h00;
            regs[4] <= 8'h00; regs[5] <= 8'h00; regs[6] <= 8'h00; regs[7] <= 8'h42;
        end else begin
            scl_q <= scl_in;
            sda_q <= sda_in;

            if (stop_c) begin
                if (hit) regs[4] <= regs[4] + 8'd1;
                state <= S_IDLE; busy <= 1'b0; stretching <= 1'b0;
                rel_sda; rel_scl;
                regs[1] <= regs[1] & ~8'h01;
            end else if (start_c && (state != S_STRETCH)) begin
                state <= S_ADDR; nbit <= 4'd0; sh <= 8'h00;
                busy <= 1'b1; hit <= 1'b0; have_ptr <= 1'b0;
                stretching <= 1'b0; rel_sda; rel_scl;
                regs[1] <= regs[1] | 8'h01;
            end else begin
                case (state)
                    S_IDLE: begin
                        busy <= 1'b0; stretching <= 1'b0; rel_sda; rel_scl;
                    end

                    S_ADDR: begin
                        if (scl_rise) begin
                            sh   <= {sh[6:0], sda_in};
                            nbit <= nbit + 4'd1;
                            if (nbit == 4'd7) begin
                                // 第8沿：sh[6:0]为七址，sda_in为读写
                                hit     <= (sh[6:0] == MY_ADDR);
                                is_read <= sda_in;
                            end
                        end
                        if (scl_fall && (nbit == 4'd8)) begin
                            nbit <= 4'd0;
                            if (hit) begin
                                low_sda;
                                state <= S_ACK_A;
                            end else begin
                                rel_sda;
                                regs[5] <= regs[5] | 8'h01;
                                state <= S_ACK_A;
                            end
                        end
                    end

                    S_ACK_A: begin
                        if (scl_fall) begin
                            rel_sda;
                            if (!hit) begin
                                state <= S_IDLE; busy <= 1'b0;
                                regs[1] <= regs[1] & ~8'h01;
                            end else if (STRETCH_CYCLES > 0) begin
                                state <= S_STRETCH;
                                stretch_left <= STRETCH_CYCLES[15:0];
                                stretching <= 1'b1;
                                low_scl;
                            end else if (is_read) begin
                                state <= S_RD; nbit <= 4'd0;
                                sh_out <= regs[rptr];
                                sda_oe <= 1'b1; sda_drv <= regs[rptr][7];
                            end else begin
                                state <= S_WR; nbit <= 4'd0; sh <= 8'h00;
                            end
                        end
                    end

                    S_STRETCH: begin
                        if (stretch_left != 0)
                            stretch_left <= stretch_left - 16'd1;
                        else begin
                            stretching <= 1'b0; rel_scl;
                            if (is_read) begin
                                state <= S_RD; nbit <= 4'd0;
                                sh_out <= regs[rptr];
                                sda_oe <= 1'b1; sda_drv <= regs[rptr][7];
                            end else begin
                                state <= S_WR; nbit <= 4'd0; sh <= 8'h00; rel_sda;
                            end
                        end
                    end

                    S_WR: begin
                        if (scl_rise) begin
                            sh   <= {sh[6:0], sda_in};
                            nbit <= nbit + 4'd1;
                        end
                        if (scl_fall && (nbit == 4'd8)) begin
                            low_sda;
                            state <= S_ACK_W;
                            nbit  <= 4'd0;
                            if (!have_ptr) begin
                                rptr <= sh[2:0];
                                have_ptr <= 1'b1;
                            end else if ((rptr == 3'd0) || (rptr == 3'd7)) begin
                                regs[5] <= regs[5] | 8'h02;
                                rptr <= rptr + 3'd1;
                            end else begin
                                regs[rptr] <= sh;
                                if (rptr == 3'd3) regs[6] <= sh;
                                rptr <= rptr + 3'd1;
                            end
                        end
                    end

                    S_ACK_W: begin
                        if (scl_fall) begin
                            rel_sda;
                            state <= S_WR;
                            nbit <= 4'd0;
                            sh <= 8'h00;
                        end
                    end

                    S_RD: begin
                        if (scl_fall) begin
                            if (nbit == 4'd7) begin
                                // 8 位已全部驱动过，释放等主机认答
                                rel_sda;
                                state <= S_MACK;
                                nbit <= 4'd0;
                                rptr <= rptr + 3'd1;
                            end else begin
                                nbit <= nbit + 4'd1;
                                sh_out <= {sh_out[6:0], 1'b0};
                                sda_oe <= 1'b1;
                                sda_drv <= sh_out[6];
                            end
                        end
                    end

                    S_MACK: begin
                        if (scl_rise) begin
                            if (sda_in) begin
                                // 主机拒答 → 结束
                                state <= S_IDLE; busy <= 1'b0;
                                regs[1] <= regs[1] & ~8'h01;
                                rel_sda;
                            end
                        end
                        if (scl_fall) begin
                            // 若主机认答（上一拍上升沿 sda 为 0），继续
                            if (!sda_q) begin
                                state <= S_RD; nbit <= 4'd0;
                                sh_out <= regs[rptr];
                                sda_oe <= 1'b1; sda_drv <= regs[rptr][7];
                            end
                        end
                    end

                    default: state <= S_IDLE;
                endcase
            end
        end
    end
endmodule
