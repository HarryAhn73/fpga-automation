//============================================================================
// tb_full_chain.v
// 전체 체인 시뮬레이션: eth_mac_rx 출력 패턴 → pkt_parser → arp_responder
//
// eth_mac_rx 실제 동작을 모사:
//   - rx_valid=1로 페이로드 바이트 출력 (FCS 제외이지만 파이프라인 지연으로 FCS[0] 포함)
//   - rx_eof는 rx_valid=0인 별도 사이클에서 발생 (1사이클 갭 후)
//   - rx_sof는 첫 바이트에서만 1
//============================================================================
`timescale 1ns / 1ps

module tb_full_chain;

    reg rx_clk = 0;
    reg tx_clk = 0;
    reg rst = 1;
    reg rx_rst = 1;

    always #4 rx_clk = ~rx_clk;
    initial #1.3 forever #4 tx_clk = ~tx_clk;

    // MAC RX 출력 (eth_mac_rx 모사)
    reg [7:0] rx_data;
    reg       rx_valid;
    reg       rx_sof;
    reg       rx_eof;
    reg       rx_err;

    // pkt_parser → arp_responder
    wire       arp_rx_valid, arp_rx_sof, arp_rx_eof;
    wire [7:0] arp_rx_data;

    // arp_responder → eth_mac_tx
    wire [7:0] arp_tx_data;
    wire       arp_tx_valid, arp_tx_sof, arp_tx_eof;
    reg        arp_tx_ready;

    wire [47:0] local_mac = 48'h02_00_00_00_00_01;
    wire [31:0] local_ip  = 32'hC0_A8_01_0A;

    // DUT 1: pkt_parser
    pkt_parser u_pkt_parser (
        .rx_clk(rx_clk), .tx_clk(tx_clk), .rst(rst), .rx_rst(rx_rst),
        .rx_data(rx_data), .rx_valid(rx_valid), .rx_sof(rx_sof),
        .rx_eof(rx_eof), .rx_err(rx_err),
        .arp_valid(arp_rx_valid), .arp_data(arp_rx_data),
        .arp_sof(arp_rx_sof), .arp_eof(arp_rx_eof),
        .icmp_valid(), .icmp_data(), .icmp_sof(), .icmp_eof(),
        .local_mac(local_mac), .local_ip(local_ip)
    );

    // DUT 2: arp_responder
    arp_responder u_arp_responder (
        .clk(tx_clk), .rst(rst),
        .arp_rx_data(arp_rx_data), .arp_rx_valid(arp_rx_valid),
        .arp_rx_sof(arp_rx_sof), .arp_rx_eof(arp_rx_eof),
        .arp_tx_data(arp_tx_data), .arp_tx_valid(arp_tx_valid),
        .arp_tx_sof(arp_tx_sof), .arp_tx_eof(arp_tx_eof),
        .arp_tx_ready(arp_tx_ready),
        .local_mac(local_mac), .local_ip(local_ip)
    );

    // =========================================================================
    // ARP Reply 캡처
    // =========================================================================
    reg [7:0] reply_buf [0:63];
    integer   reply_len;
    reg       reply_sof_seen;
    reg       reply_eof_seen;

    always @(posedge tx_clk) begin
        if (arp_tx_valid && arp_tx_ready) begin
            reply_buf[reply_len] <= arp_tx_data;
            reply_len <= reply_len + 1;
            if (arp_tx_sof) reply_sof_seen <= 1;
            if (arp_tx_eof) reply_eof_seen <= 1;
        end
    end

    // =========================================================================
    // 프레임 데이터
    // =========================================================================
    reg [7:0] frame [0:63];
    integer   frame_len;

    task load_arp_request;
        begin
            // Dst MAC: broadcast
            frame[0]=8'hFF; frame[1]=8'hFF; frame[2]=8'hFF;
            frame[3]=8'hFF; frame[4]=8'hFF; frame[5]=8'hFF;
            // Src MAC: PC
            frame[6]=8'h7C; frame[7]=8'h10; frame[8]=8'hC9;
            frame[9]=8'hAE; frame[10]=8'h36; frame[11]=8'h25;
            // EtherType: ARP
            frame[12]=8'h08; frame[13]=8'h06;
            // HW Type
            frame[14]=8'h00; frame[15]=8'h01;
            // Proto Type
            frame[16]=8'h08; frame[17]=8'h00;
            // HW/Proto Len
            frame[18]=8'h06; frame[19]=8'h04;
            // Opcode: Request
            frame[20]=8'h00; frame[21]=8'h01;
            // Sender MAC
            frame[22]=8'h7C; frame[23]=8'h10; frame[24]=8'hC9;
            frame[25]=8'hAE; frame[26]=8'h36; frame[27]=8'h25;
            // Sender IP: 192.168.1.100
            frame[28]=8'hC0; frame[29]=8'hA8; frame[30]=8'h01; frame[31]=8'h64;
            // Target MAC: 00:00:00:00:00:00
            frame[32]=8'h00; frame[33]=8'h00; frame[34]=8'h00;
            frame[35]=8'h00; frame[36]=8'h00; frame[37]=8'h00;
            // Target IP: 192.168.1.10
            frame[38]=8'hC0; frame[39]=8'hA8; frame[40]=8'h01; frame[41]=8'h0A;
            // Padding (42-59)
            frame[42]=8'h00; frame[43]=8'h00; frame[44]=8'h00; frame[45]=8'h00;
            frame[46]=8'h00; frame[47]=8'h00; frame[48]=8'h00; frame[49]=8'h00;
            frame[50]=8'h00; frame[51]=8'h00; frame[52]=8'h00; frame[53]=8'h00;
            frame[54]=8'h00; frame[55]=8'h00; frame[56]=8'h00; frame[57]=8'h00;
            frame[58]=8'h00; frame[59]=8'h00;
            // Fake FCS[0] (eth_mac_rx pipeline 지연으로 1바이트 포함됨)
            frame[60]=8'hAA;
            frame_len = 61;  // 60 payload + 1 FCS[0]
        end
    endtask

    // =========================================================================
    // eth_mac_rx 출력 패턴 모사
    // - 바이트들을 rx_valid=1로 출력
    // - 마지막 바이트 후 1사이클 갭 (rx_valid=0, rx_eof=0)
    // - 그 다음 사이클에 rx_eof=1, rx_valid=0
    // =========================================================================
    task send_as_mac_rx;
        integer i;
        begin
            for (i = 0; i < frame_len; i = i + 1) begin
                @(posedge rx_clk);
                rx_data  <= frame[i];
                rx_valid <= 1'b1;
                rx_sof   <= (i == 0);
                rx_eof   <= 1'b0;
            end
            // 마지막 바이트 후: valid 해제
            @(posedge rx_clk);
            rx_valid <= 1'b0;
            rx_sof   <= 1'b0;
            rx_eof   <= 1'b0;
            // 1사이클 갭 후 EOF
            @(posedge rx_clk);
            rx_eof   <= 1'b1;
            rx_valid <= 1'b0;
            @(posedge rx_clk);
            rx_eof   <= 1'b0;
        end
    endtask

    // 비교용: 시뮬레이션 테스트벤치 방식 (rx_eof + rx_valid 동시)
    task send_as_tb_style;
        integer i;
        begin
            for (i = 0; i < 42; i = i + 1) begin
                @(posedge rx_clk);
                rx_data  <= frame[i];
                rx_valid <= 1'b1;
                rx_sof   <= (i == 0);
                rx_eof   <= (i == 41);
            end
            @(posedge rx_clk);
            rx_valid <= 1'b0;
            rx_sof   <= 1'b0;
            rx_eof   <= 1'b0;
        end
    endtask

    // =========================================================================
    // 테스트
    // =========================================================================
    integer pass_count;
    integer fail_count;

    initial begin
        pass_count    = 0;
        fail_count    = 0;
        reply_len     = 0;
        reply_sof_seen = 0;
        reply_eof_seen = 0;
        arp_tx_ready  = 1'b1;

        rx_data  = 8'd0;
        rx_valid = 1'b0;
        rx_sof   = 1'b0;
        rx_eof   = 1'b0;
        rx_err   = 1'b0;

        #100;
        rst    = 1'b0;
        rx_rst = 1'b0;
        #100;

        // =================================================================
        // TEST 1: TB 스타일 (rx_eof + rx_valid 동시, 42바이트)
        // =================================================================
        $display("");
        $display("=== TEST 1: TB style (eof+valid 동시, 42 bytes) ===");
        load_arp_request;
        send_as_tb_style;
        #3000;

        $display("  reply_len=%0d, sof=%0d, eof=%0d",
                 reply_len, reply_sof_seen, reply_eof_seen);
        if (reply_sof_seen && reply_eof_seen && reply_len == 60) begin
            $display("  PASS: ARP Reply 60 bytes");
            // Dst MAC 확인 (PC MAC이어야 함)
            $display("  Reply Dst MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                     reply_buf[0], reply_buf[1], reply_buf[2],
                     reply_buf[3], reply_buf[4], reply_buf[5]);
            $display("  Reply Src MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                     reply_buf[6], reply_buf[7], reply_buf[8],
                     reply_buf[9], reply_buf[10], reply_buf[11]);
            $display("  Opcode: %02x%02x", reply_buf[20], reply_buf[21]);
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: No ARP Reply (len=%0d)", reply_len);
            fail_count = fail_count + 1;
        end

        // =================================================================
        // TEST 2: MAC RX 스타일 (rx_eof 분리, 61바이트 + 갭)
        // =================================================================
        $display("");
        $display("=== TEST 2: MAC RX style (eof 분리, 61 bytes + gap) ===");
        reply_len     = 0;
        reply_sof_seen = 0;
        reply_eof_seen = 0;

        #500;
        load_arp_request;
        send_as_mac_rx;
        #3000;

        $display("  reply_len=%0d, sof=%0d, eof=%0d",
                 reply_len, reply_sof_seen, reply_eof_seen);
        if (reply_sof_seen && reply_eof_seen && reply_len == 60) begin
            $display("  PASS: ARP Reply 60 bytes");
            $display("  Reply Dst MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                     reply_buf[0], reply_buf[1], reply_buf[2],
                     reply_buf[3], reply_buf[4], reply_buf[5]);
            $display("  Opcode: %02x%02x", reply_buf[20], reply_buf[21]);
            pass_count = pass_count + 1;
        end else begin
            $display("  FAIL: No ARP Reply (len=%0d)", reply_len);
            // 디버깅: arp_responder 내부 상태
            $display("  DEBUG: arp_responder.state=%0d", u_arp_responder.state);
            $display("  DEBUG: arp_responder.rx_cnt=%0d", u_arp_responder.rx_cnt);
            $display("  DEBUG: arp_responder.valid_arp=%0d", u_arp_responder.valid_arp);
            $display("  DEBUG: arp_responder.hw_type=%04x", u_arp_responder.hw_type);
            $display("  DEBUG: arp_responder.proto_type=%04x", u_arp_responder.proto_type);
            $display("  DEBUG: arp_responder.opcode=%04x", u_arp_responder.opcode);
            $display("  DEBUG: arp_responder.target_ip=%08x", u_arp_responder.target_ip);
            $display("  DEBUG: arp_responder.dst_mac=%012x", u_arp_responder.dst_mac);
            $display("  DEBUG: arp_responder.dst_is_broadcast=%0d", u_arp_responder.dst_is_broadcast);
            $display("  DEBUG: arp_responder.rx_err_flag=%0d", u_arp_responder.rx_err_flag);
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

    initial begin
        #200000;
        $display("ERROR: TIMEOUT");
        $finish;
    end

endmodule
