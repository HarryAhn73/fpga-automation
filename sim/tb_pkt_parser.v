//============================================================================
// tb_pkt_parser.v
// pkt_parser 시뮬레이션 — 토글 핸드셰이크 CDC 검증
//============================================================================
`timescale 1ns / 1ps

module tb_pkt_parser;

    // 비동기 듀얼 클럭
    reg rx_clk = 0;
    reg tx_clk = 0;
    reg rst = 1;
    reg rx_rst = 1;

    always #4 rx_clk = ~rx_clk;
    initial #1.3 forever #4 tx_clk = ~tx_clk;

    reg [7:0] rx_data;
    reg       rx_valid;
    reg       rx_sof;
    reg       rx_eof;
    reg       rx_err;

    wire       arp_valid;
    wire [7:0] arp_data;
    wire       arp_sof;
    wire       arp_eof;

    wire       icmp_valid;
    wire [7:0] icmp_data;
    wire       icmp_sof;
    wire       icmp_eof;

    wire [47:0] local_mac = 48'h02_00_00_00_00_01;
    wire [31:0] local_ip  = 32'hC0_A8_01_0A;

    pkt_parser uut (
        .rx_clk    (rx_clk),
        .tx_clk    (tx_clk),
        .rst       (rst),
        .rx_rst    (rx_rst),
        .rx_data   (rx_data),
        .rx_valid  (rx_valid),
        .rx_sof    (rx_sof),
        .rx_eof    (rx_eof),
        .rx_err    (rx_err),
        .arp_valid (arp_valid),
        .arp_data  (arp_data),
        .arp_sof   (arp_sof),
        .arp_eof   (arp_eof),
        .icmp_valid(icmp_valid),
        .icmp_data (icmp_data),
        .icmp_sof  (icmp_sof),
        .icmp_eof  (icmp_eof),
        .local_mac (local_mac),
        .local_ip  (local_ip)
    );

    // =========================================================================
    // ARP 출력 캡처
    // =========================================================================
    reg [7:0] arp_capture [0:127];
    integer   arp_cap_len;
    reg       arp_sof_seen;
    reg       arp_eof_seen;

    always @(posedge tx_clk) begin
        if (arp_valid) begin
            arp_capture[arp_cap_len] <= arp_data;
            arp_cap_len <= arp_cap_len + 1;
            if (arp_sof) arp_sof_seen <= 1;
            if (arp_eof) arp_eof_seen <= 1;
        end
    end

    // =========================================================================
    // 공유 송신 버퍼 (모듈 레벨)
    // =========================================================================
    reg [7:0] tx_buf [0:63];
    integer   tx_len;

    task send_frame_from_buf;
        integer i;
        begin
            for (i = 0; i < tx_len; i = i + 1) begin
                @(posedge rx_clk);
                rx_data  <= tx_buf[i];
                rx_valid <= 1'b1;
                rx_sof   <= (i == 0);
                rx_eof   <= (i == tx_len - 1);
            end
            @(posedge rx_clk);
            rx_valid <= 1'b0;
            rx_sof   <= 1'b0;
            rx_eof   <= 1'b0;
        end
    endtask

    // =========================================================================
    // ARP Request 프레임 로드
    // =========================================================================
    task load_arp_broadcast;
        begin
            // Dst MAC: broadcast
            tx_buf[0]  = 8'hFF; tx_buf[1]  = 8'hFF; tx_buf[2]  = 8'hFF;
            tx_buf[3]  = 8'hFF; tx_buf[4]  = 8'hFF; tx_buf[5]  = 8'hFF;
            // Src MAC: PC
            tx_buf[6]  = 8'h7C; tx_buf[7]  = 8'h10; tx_buf[8]  = 8'hC9;
            tx_buf[9]  = 8'hAE; tx_buf[10] = 8'h36; tx_buf[11] = 8'h25;
            // EtherType: ARP
            tx_buf[12] = 8'h08; tx_buf[13] = 8'h06;
            // HW Type
            tx_buf[14] = 8'h00; tx_buf[15] = 8'h01;
            // Proto Type
            tx_buf[16] = 8'h08; tx_buf[17] = 8'h00;
            // HW/Proto Len
            tx_buf[18] = 8'h06; tx_buf[19] = 8'h04;
            // Opcode: Request
            tx_buf[20] = 8'h00; tx_buf[21] = 8'h01;
            // Sender MAC
            tx_buf[22] = 8'h7C; tx_buf[23] = 8'h10; tx_buf[24] = 8'hC9;
            tx_buf[25] = 8'hAE; tx_buf[26] = 8'h36; tx_buf[27] = 8'h25;
            // Sender IP: 192.168.1.100
            tx_buf[28] = 8'hC0; tx_buf[29] = 8'hA8; tx_buf[30] = 8'h01; tx_buf[31] = 8'h64;
            // Target MAC: 00:00:00:00:00:00
            tx_buf[32] = 8'h00; tx_buf[33] = 8'h00; tx_buf[34] = 8'h00;
            tx_buf[35] = 8'h00; tx_buf[36] = 8'h00; tx_buf[37] = 8'h00;
            // Target IP: 192.168.1.10
            tx_buf[38] = 8'hC0; tx_buf[39] = 8'hA8; tx_buf[40] = 8'h01; tx_buf[41] = 8'h0A;
            tx_len = 42;
        end
    endtask

    // =========================================================================
    // 테스트
    // =========================================================================
    integer pass_count;
    integer fail_count;

    initial begin
        pass_count   = 0;
        fail_count   = 0;
        arp_cap_len  = 0;
        arp_sof_seen = 0;
        arp_eof_seen = 0;

        rx_data  = 8'd0;
        rx_valid = 1'b0;
        rx_sof   = 1'b0;
        rx_eof   = 1'b0;
        rx_err   = 1'b0;

        // 리셋
        #100;
        rst    = 1'b0;
        rx_rst = 1'b0;
        #100;

        // =================================================================
        // TEST 1: ARP Request (broadcast) → arp 출력 기대
        // =================================================================
        $display("");
        $display("=== TEST 1: ARP Request (broadcast) ===");
        load_arp_broadcast;
        send_frame_from_buf;

        // CDC 전파 대기
        #1000;

        $display("  arp_cap_len=%0d, sof=%0d, eof=%0d",
                 arp_cap_len, arp_sof_seen, arp_eof_seen);

        if (arp_sof_seen && arp_eof_seen && arp_cap_len == 42) begin
            $display("  PASS: ARP 출력 42 바이트");
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: ARP 출력 이상 (len=%0d)", arp_cap_len);
            fail_count = fail_count + 1;
        end

        // =================================================================
        // TEST 2: 비대상 프레임 → DROP
        // =================================================================
        $display("");
        $display("=== TEST 2: Non-target frame (wrong MAC) ===");
        arp_cap_len  = 0;
        arp_sof_seen = 0;
        arp_eof_seen = 0;

        // Dst MAC을 비대상으로 변경
        tx_buf[0] = 8'hAA; tx_buf[1] = 8'hBB; tx_buf[2] = 8'hCC;
        tx_buf[3] = 8'hDD; tx_buf[4] = 8'hEE; tx_buf[5] = 8'h00;
        tx_len = 42;

        #200;
        send_frame_from_buf;
        #1000;

        if (arp_cap_len == 0) begin
            $display("  PASS: DROP 확인");
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: 비대상 프레임 출력됨 (len=%0d)", arp_cap_len);
            fail_count = fail_count + 1;
        end

        // =================================================================
        // TEST 3: ARP Request (unicast to local_mac)
        // =================================================================
        $display("");
        $display("=== TEST 3: ARP Request (unicast to local_mac) ===");
        arp_cap_len  = 0;
        arp_sof_seen = 0;
        arp_eof_seen = 0;

        // Dst MAC = local_mac
        tx_buf[0] = 8'h02; tx_buf[1] = 8'h00; tx_buf[2] = 8'h00;
        tx_buf[3] = 8'h00; tx_buf[4] = 8'h00; tx_buf[5] = 8'h01;
        tx_len = 42;

        #200;
        send_frame_from_buf;
        #1000;

        $display("  arp_cap_len=%0d, sof=%0d, eof=%0d",
                 arp_cap_len, arp_sof_seen, arp_eof_seen);

        if (arp_sof_seen && arp_eof_seen && arp_cap_len == 42) begin
            $display("  PASS: Unicast ARP 출력 42 바이트");
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: Unicast ARP 출력 실패 (len=%0d)", arp_cap_len);
            fail_count = fail_count + 1;
        end

        // =================================================================
        // 결과
        // =================================================================
        $display("");
        $display("============================================");
        $display(" PASS=%0d, FAIL=%0d", pass_count, fail_count);
        if (fail_count == 0)
            $display(" ALL TESTS PASSED");
        else
            $display(" SOME TESTS FAILED");
        $display("============================================");

        #100;
        $finish;
    end

    // 타임아웃
    initial begin
        #50000;
        $display("ERROR: 타임아웃");
        $finish;
    end

endmodule
