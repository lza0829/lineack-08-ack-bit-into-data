`timescale 1ns/1ps
// lineack testbench: open-drain bus + master bitbang + asserts + ROW dump
module tb_line_ack;
    reg clk;
    reg rst_n;
    reg m_scl_oe, m_scl_drv;
    reg m_sda_oe, m_sda_drv;
    wire s_sda_oe, s_sda_drv, s_scl_oe, s_scl_drv;
    wire busy, stretching;
    wire [7:0] reg_id, reg_status, reg_ctrl, reg_data, reg_count, reg_flags, reg_shadow, reg_ver;

    wire scl = (m_scl_oe ? m_scl_drv : 1'b1) & (s_scl_oe ? s_scl_drv : 1'b1);
    wire sda = (m_sda_oe ? m_sda_drv : 1'b1) & (s_sda_oe ? s_sda_drv : 1'b1);

    integer fail_count;
    integer row_i;
    integer b;
    integer k;
    reg [7:0] tmp0, tmp1, tmp2, before_cn;
    reg bit_v;

    line_ack_slave #(
        .MY_ADDR(7'h28),
        .REG_N(8),
        .STRETCH_CYCLES(0)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .scl_in(scl),
        .sda_in(sda),
        .sda_oe(s_sda_oe),
        .sda_drv(s_sda_drv),
        .scl_oe(s_scl_oe),
        .scl_drv(s_scl_drv),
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

    initial clk = 0;
    always #5 clk = ~clk;

    task dump_row;
        begin
            $display(
                "ROW %0d scl=%0d sda=%0d busy=%0d stretch=%0d id=%02h st=%02h ct=%02h da=%02h cn=%02h fl=%02h sh=%02h ve=%02h",
                row_i, scl, sda, busy, stretching,
                reg_id, reg_status, reg_ctrl, reg_data, reg_count, reg_flags, reg_shadow, reg_ver
            );
            row_i = row_i + 1;
        end
    endtask

    task wait_sys;
        input integer n;
        begin
            for (k = 0; k < n; k = k + 1) @(posedge clk);
        end
    endtask

    task bus_idle;
        begin
            m_scl_oe = 1'b1; m_scl_drv = 1'b1;
            m_sda_oe = 1'b1; m_sda_drv = 1'b1;
            wait_sys(4);
        end
    endtask

    task start_cond;
        begin
            m_sda_oe = 1'b1; m_sda_drv = 1'b1;
            m_scl_oe = 1'b1; m_scl_drv = 1'b1;
            wait_sys(4);
            m_sda_drv = 1'b0;
            wait_sys(4);
            m_scl_drv = 1'b0;
            wait_sys(4);
            dump_row;
        end
    endtask

    task stop_cond;
        begin
            m_scl_oe = 1'b1; m_scl_drv = 1'b0;
            m_sda_oe = 1'b1; m_sda_drv = 1'b0;
            wait_sys(4);
            m_scl_drv = 1'b1;
            wait_sys(4);
            m_sda_drv = 1'b1;
            wait_sys(8);
            dump_row;
        end
    endtask

    task write_bit;
        input wv;
        begin
            m_scl_drv = 1'b0;
            wait_sys(2);
            m_sda_oe = 1'b1;
            m_sda_drv = wv;
            wait_sys(2);
            m_scl_drv = 1'b1;
            wait_sys(4);
            m_scl_drv = 1'b0;
            wait_sys(2);
            dump_row;
        end
    endtask

    task read_bit;
        output rv;
        begin
            m_scl_drv = 1'b0;
            wait_sys(2);
            m_sda_oe = 1'b0;
            wait_sys(2);
            m_scl_drv = 1'b1;
            wait_sys(2);
            rv = sda;
            wait_sys(2);
            m_scl_drv = 1'b0;
            wait_sys(2);
            dump_row;
        end
    endtask

    task write_byte;
        input [7:0] val;
        begin
            for (b = 7; b >= 0; b = b - 1)
                write_bit(val[b]);
        end
    endtask

    task read_byte;
        output [7:0] val;
        begin
            val = 8'h00;
            for (b = 7; b >= 0; b = b - 1) begin
                read_bit(bit_v);
                val[b] = bit_v;
            end
        end
    endtask

    task expect_ack;
        begin
            read_bit(bit_v);
            if (bit_v !== 1'b0) begin
                $display("FAIL expect_ack got=%0d", bit_v);
                fail_count = fail_count + 1;
            end
        end
    endtask

    task expect_nack;
        begin
            read_bit(bit_v);
            if (bit_v !== 1'b1) begin
                $display("FAIL expect_nack got=%0d", bit_v);
                fail_count = fail_count + 1;
            end
        end
    endtask

    task master_nack;
        begin
            write_bit(1'b1);
        end
    endtask

    task check_eq;
        input [7:0] got;
        input [7:0] exp;
        input [127:0] tag;
        begin
            if (got !== exp) begin
                $display("FAIL %0s got=%02h exp=%02h", tag, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("OK %0s=%02h", tag, got);
            end
        end
    endtask

    task do_write;
        input [6:0] addr7;
        input [7:0] ptr;
        input [7:0] data;
        begin
            start_cond;
            write_byte({addr7, 1'b0});
            expect_ack;
            write_byte(ptr);
            expect_ack;
            write_byte(data);
            expect_ack;
            stop_cond;
            wait_sys(10);
        end
    endtask

    task do_read;
        input [6:0] addr7;
        input [7:0] ptr;
        output [7:0] data;
        begin
            start_cond;
            write_byte({addr7, 1'b0});
            expect_ack;
            write_byte(ptr);
            expect_ack;
            start_cond;
            write_byte({addr7, 1'b1});
            expect_ack;
            read_byte(data);
            master_nack;
            stop_cond;
            wait_sys(10);
        end
    endtask

    initial begin
        fail_count = 0;
        row_i = 0;
        m_scl_oe = 1; m_scl_drv = 1;
        m_sda_oe = 1; m_sda_drv = 1;
        rst_n = 0;
        wait_sys(20);
        rst_n = 1;
        wait_sys(20);
        bus_idle;

        do_read(7'h28, 8'h00, tmp0);
        check_eq(tmp0, 8'h5A, "id_read");

        do_write(7'h28, 8'h03, 8'hA7);
        do_read(7'h28, 8'h03, tmp0);
        check_eq(tmp0, 8'hA7, "data_rw");
        check_eq(reg_shadow, 8'hA7, "shadow");

        do_write(7'h28, 8'h02, 8'h3C);
        do_read(7'h28, 8'h02, tmp0);
        check_eq(tmp0, 8'h3C, "ctrl_rw");

        do_write(7'h28, 8'h00, 8'hFF);
        do_read(7'h28, 8'h00, tmp0);
        check_eq(tmp0, 8'h5A, "id_ro");
        if ((reg_flags & 8'h02) == 8'h00) begin
            $display("FAIL id_ro_flag");
            fail_count = fail_count + 1;
        end else $display("OK id_ro_flag");

        start_cond;
        write_byte({7'h11, 1'b0});
        expect_nack;
        stop_cond;
        if ((reg_flags & 8'h01) == 8'h00) begin
            $display("FAIL nack_flag");
            fail_count = fail_count + 1;
        end else $display("OK nack_flag");

        do_read(7'h28, 8'h07, tmp0);
        check_eq(tmp0, 8'h42, "ver_read");

        before_cn = reg_count;
        do_write(7'h28, 8'h02, 8'h01);
        if (reg_count <= before_cn) begin
            $display("FAIL count cn=%02h before=%02h", reg_count, before_cn);
            fail_count = fail_count + 1;
        end else $display("OK count=%02h", reg_count);

        if (busy !== 1'b0) begin
            $display("FAIL busy_after_stop");
            fail_count = fail_count + 1;
        end else $display("OK idle");

        do_write(7'h28, 8'h02, 8'h55);
        do_write(7'h28, 8'h03, 8'h66);
        do_read(7'h28, 8'h02, tmp1);
        do_read(7'h28, 8'h03, tmp2);
        check_eq(tmp1, 8'h55, "ctrl2");
        check_eq(tmp2, 8'h66, "data2");

        rst_n = 0; wait_sys(10); rst_n = 1; wait_sys(10);
        check_eq(reg_id, 8'h5A, "rst_id");
        check_eq(reg_ver, 8'h42, "rst_ver");
        check_eq(reg_data, 8'h00, "rst_data");
        check_eq(reg_ctrl, 8'h00, "rst_ctrl");

        $display("FAIL count=%0d", fail_count);
        if (fail_count == 0) $display("PASS all");
        else $display("FAIL some");
        $finish;
    end
endmodule
