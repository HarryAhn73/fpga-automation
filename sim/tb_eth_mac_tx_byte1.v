//============================================================================
// tb_eth_mac_tx_byte1.v
// eth_mac_tx byte 1 오류 추적 — GMII 출력에서 byte 1 검증
//============================================================================
`timescale 1ns / 1ps

module tb_eth_mac_tx_byte1;

    reg clk = 0;
    reg rst = 1;
    always #4 clk = ~clk;

    reg  [7:0] tx_data;
    reg        tx_valid;
    reg        tx_sof;
    reg        tx_eof;
    wire       tx_ready;

    wire [7:0] gmii_txd;
    wire       gmii_tx_en;
    wire       gmii_tx_er;

    eth_mac_tx uut (
        .clk_125m(clk), .rst(rst),
        .tx_data(tx_data), .tx_valid(tx_valid),
        .tx_sof(tx_sof), .tx_eof(tx_eof), .tx_ready(tx_ready),
        .gmii_txd(gmii_txd), .gmii_tx_en(gmii_tx_en), .gmii_tx_er(gmii_tx_er)
    );

    // GMII 출력 캡처 (Preamble+SFD 이후 = 페이로드)
    reg [7:0] gmii_capture [0:127];
    integer   gmii_cap_len;
    reg       in_frame;
    reg       sfd_seen;

    always @(posedge clk) begin
        if (rst) begin
            gmii_cap_len <= 0;
            in_frame <= 0;
            sfd_seen <= 0;
        end else if (gmii_tx_en) begin
            if (!sfd_seen && gmii_txd == 8'hD5) begin
                sfd_seen <= 1;
            end else if (sfd_seen) begin
                gmii_capture[gmii_cap_len] <= gmii_txd;
                gmii_cap_len <= gmii_cap_len + 1;
            end
        end else begin
            sfd_seen <= 0;
        end
    end

    // ARP Reply 데이터 (60바이트)
    reg [7:0] reply [0:59];
    integer i;

    task load_reply;
        begin
            // Dst MAC: 7C:10:C9:AE:36:25 (PC)
            reply[0]=8'h7C; reply[1]=8'h10; reply[2]=8'hC9;
            reply[3]=8'hAE; reply[4]=8'h36; reply[5]=8'h25;
            // Src MAC: 02:00:00:00:00:01 (FPGA)
            reply[6]=8'h02; reply[7]=8'h00; reply[8]=8'h00;
            reply[9]=8'h00; reply[10]=8'h00; reply[11]=8'h01;
            // EtherType: ARP
            reply[12]=8'h08; reply[13]=8'h06;
            // ARP payload (간략)
            for (i = 14; i < 42; i = i + 1) reply[i] = i[7:0];
            // Padding
            for (i = 42; i < 60; i = i + 1) reply[i] = 8'h00;
        end
    endtask

    // AXI-Stream 방식으로 전송 (arp_responder처럼 ready 체크)
    task send_reply;
        integer idx;
        begin
            idx = 0;
            while (idx < 60) begin
                @(posedge clk);
                tx_data  <= reply[idx];
                tx_valid <= 1'b1;
                tx_sof   <= (idx == 0);
                tx_eof   <= (idx == 59);
                if (tx_ready) begin
                    idx = idx + 1;
                end
            end
            @(posedge clk);
            tx_valid <= 1'b0;
            tx_sof   <= 1'b0;
            tx_eof   <= 1'b0;
        end
    endtask

    initial begin
        tx_data = 0; tx_valid = 0; tx_sof = 0; tx_eof = 0;

        #100; rst = 0; #100;

        $display("=== eth_mac_tx byte 1 검증 ===");
        load_reply;
        send_reply;

        // 프레임 전송 완료 대기
        #5000;

        $display("GMII 캡처: %0d 바이트", gmii_cap_len);
        $display("byte[0]=%02x (expect 7C)", gmii_capture[0]);
        $display("byte[1]=%02x (expect 10)", gmii_capture[1]);
        $display("byte[2]=%02x (expect C9)", gmii_capture[2]);
        $display("byte[3]=%02x (expect AE)", gmii_capture[3]);
        $display("byte[4]=%02x (expect 36)", gmii_capture[4]);
        $display("byte[5]=%02x (expect 25)", gmii_capture[5]);

        if (gmii_capture[0]==8'h7C && gmii_capture[1]==8'h10 &&
            gmii_capture[2]==8'hC9) begin
            $display("PASS: Dst MAC bytes 0-2 정상");
        end else begin
            $display("FAIL: Dst MAC 오류!");
            $display("  전체 Dst MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                     gmii_capture[0], gmii_capture[1], gmii_capture[2],
                     gmii_capture[3], gmii_capture[4], gmii_capture[5]);
        end

        $finish;
    end

    initial begin #100000; $display("TIMEOUT"); $finish; end

endmodule
