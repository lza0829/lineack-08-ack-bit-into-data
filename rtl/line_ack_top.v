// 线答顶层：默认七址与拉钟参数，便于综合入口单一
module line_ack_top (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       scl_in,
    input  wire       sda_in,
    output wire       sda_oe,
    output wire       sda_drv,
    output wire       scl_oe,
    output wire       scl_drv,
    output wire       busy,
    output wire       stretching,
    output wire [7:0] reg_id,
    output wire [7:0] reg_status,
    output wire [7:0] reg_ctrl,
    output wire [7:0] reg_data,
    output wire [7:0] reg_count,
    output wire [7:0] reg_flags,
    output wire [7:0] reg_shadow,
    output wire [7:0] reg_ver
);
    line_ack_slave #(
        .MY_ADDR(7'h28),
        .REG_N(8),
        .STRETCH_CYCLES(0)
    ) u_slave (
        .clk(clk),
        .rst_n(rst_n),
        .scl_in(scl_in),
        .sda_in(sda_in),
        .sda_oe(sda_oe),
        .sda_drv(sda_drv),
        .scl_oe(scl_oe),
        .scl_drv(scl_drv),
        .busy(busy),
        .stretching(stretching),
        .reg_id(reg_id),
        .reg_status(reg_status),
        .reg_ctrl(reg_ctrl),
        .reg_data(reg_data),
        .reg_count(reg_count),
        .reg_flags(reg_flags),
        .reg_shadow(reg_shadow),
        .reg_ver(reg_ver)
    );
endmodule
