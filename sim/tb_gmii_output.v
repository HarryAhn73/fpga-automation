//============================================================================
// tb_gmii_output.v
// 전체 체인 GMII 출력 검증: pkt_parser → arp_responder → eth_mac_tx → GMII
// byte 1 오류 추적
//============================================================================
`timescale 1ns / 1ps

module tb_gmii_output;

    reg rx_clk = 0;
    reg tx_clk = 0;
    reg rst = 1;
    reg rx_rst = 1;

    always #4 rx_clk = ~rx_clk;
    initial #1.3 forever #4 tx_clk = ~tx_clk;

    // MAC RX 입력
    reg [7:0] rx_data;
    reg       rx_valid, rx_sof, rx_eof, rx_err;

    // pkt_parser → arp_responder
    wire       arp_rx_valid, arp_rx_sof, arp_rx_eof;
    wire [7:0] arp_rx_data;

    // arp_responder → eth_mac_tx
    wire [7:0] arp_tx_data;
    wire       arp_tx_valid, arp_tx_sof, arp_tx_eof;
    wire       arp_tx_ready;

    // eth_mac_tx → GMII
    wire [7:0] gmii_txd;
    wire       gmii_tx_en, gmii_tx_er;

    wire [47:0] local_mac = 48'h02_00_00_00_00_01;
    wire [31:0] local_ip  = 32'hC0_A8_01_0A;

    pkt_parser u_pkt_parser (
        .rx_clk(rx_clk), .tx_clk(tx_clk), .rst(rst), .rx_rst(rx_rst),
        .rx_data(rx_data), .rx_valid(rx_valid), .rx_sof(rx_sof),
        .rx_eof(rx_eof), .rx_err(rx_err),
        .arp_valid(arp_rx_valid), .arp_data(arp_rx_data),
        .arp_sof(arp_rx_sof), .arp_eof(arp_rx_eof),
        .icmp_valid(), .icmp_data(), .icmp_sof(), .icmp_eof(),
        .local_mac(local_mac), .local_ip(local_ip)
    );

    arp_responder u_arp_responder (
        .clk(tx_clk), .rst(rst),
        .arp_rx_data(arp_rx_data), .arp_rx_valid(arp_rx_valid),
        .arp_rx_sof(arp_rx_sof), .arp_rx_eof(arp_rx_eof),
        .arp_tx_data(arp_tx_data), .arp_tx_valid(arp_tx_valid),
        .arp_tx_sof(arp_tx_sof), .arp_tx_eof(arp_tx_eof),
        .arp_tx_ready(arp_tx_ready),
        .local_mac(local_mac), .local_ip(local_ip)
    );

    eth_mac_tx u_eth_mac_tx (
        .clk_125m(tx_clk), .rst(rst),
        .tx_data(arp_tx_data), .tx_valid(arp_tx_valid),
        .tx_sof(arp_tx_sof), .tx_eof(arp_tx_eof),
        .tx_ready(arp_tx_ready),
        .gmii_txd(gmii_txd), .gmii_tx_en(gmii_tx_en), .gmii_tx_er(gmii_tx_er)
    );

    // GMII 출력 캡처 (SFD 이후)
    reg [7:0] gmii_cap [0:127];
    integer   gmii_len;
    reg       sfd_seen;

    always @(posedge tx_clk) begin
        if (rst) begin
            gmii_len <= 0; sfd_seen <= 0;
        end else if (gmii_tx_en) begin
            if (!sfd_seen && gmii_txd == 8'hD5)
                sfd_seen <= 1;
            else if (sfd_seen) begin
                gmii_cap[gmii_len] <= gmii_txd;
                gmii_len <= gmii_len + 1;
            end
        end else begin
            sfd_seen <= 0;
        end
    end

    // ARP Request 프레임
    reg [7:0] frame [0:63];
    integer   frame_len;

    task load_arp;
        begin
            frame[0]=8'hFF; frame[1]=8'hFF; frame[2]=8'hFF;
            frame[3]=8'hFF; frame[4]=8'hFF; frame[5]=8'hFF;
            frame[6]=8'h7C; frame[7]=8'h10; frame[8]=8'hC9;
            frame[9]=8'hAE; frame[10]=8'h36; frame[11]=8'h25;
            frame[12]=8'h08; frame[13]=8'h06;
            frame[14]=8'h00; frame[15]=8'h01;
            frame[16]=8'h08; frame[17]=8'h00;
            frame[18]=8'h06; frame[19]=8'h04;
            frame[20]=8'h00; frame[21]=8'h01;
            frame[22]=8'h7C; frame[23]=8'h10; frame[24]=8'hC9;
            frame[25]=8'hAE; frame[26]=8'h36; frame[27]=8'h25;
            frame[28]=8'hC0; frame[29]=8'hA8; frame[30]=8'h01; frame[31]=8'h64;
            frame[32]=8'h00; frame[33]=8'h00; frame[34]=8'h00;
            frame[35]=8'h00; frame[36]=8'h00; frame[37]=8'h00;
            frame[38]=8'hC0; frame[39]=8'hA8; frame[40]=8'h01; frame[41]=8'h0A;
            frame_len = 42;
        end
    endtask

    task send_mac_rx_style;
        integer i;
        begin
            for (i = 0; i < frame_len; i = i + 1) begin
                @(posedge rx_clk);
                rx_data <= frame[i]; rx_valid <= 1;
                rx_sof <= (i==0); rx_eof <= 0;
            end
            @(posedge rx_clk); rx_valid <= 0; rx_sof <= 0;
            @(posedge rx_clk); rx_eof <= 1;
            @(posedge rx_clk); rx_eof <= 0;
        end
    endtask

    initial begin
        rx_data=0; rx_valid=0; rx_sof=0; rx_eof=0; rx_err=0;
        #100; rst=0; rx_rst=0; #100;

        $display("=== 전체 체인 GMII 출력 검증 ===");
        load_arp;
        send_mac_rx_style;

        #10000;  // Reply 생성 + 전송 대기

        $display("GMII 캡처: %0d 바이트", gmii_len);
        if (gmii_len >= 6) begin
            $display("Reply Dst MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                     gmii_cap[0], gmii_cap[1], gmii_cap[2],
                     gmii_cap[3], gmii_cap[4], gmii_cap[5]);
            $display("Reply Src MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                     gmii_cap[6], gmii_cap[7], gmii_cap[8],
                     gmii_cap[9], gmii_cap[10], gmii_cap[11]);
            $display("Opcode: %02x%02x", gmii_cap[20], gmii_cap[21]);

            if (gmii_cap[0]==8'h7C && gmii_cap[1]==8'h10 && gmii_cap[2]==8'hC9)
                $display("PASS: Dst MAC byte 0-2 정상");
            else begin
                $display("FAIL: Dst MAC byte 1 오류!");
                $display("  byte[0]=%02x (expect 7C)", gmii_cap[0]);
                $display("  byte[1]=%02x (expect 10)", gmii_cap[1]);
                $display("  byte[2]=%02x (expect C9)", gmii_cap[2]);
            end
        end else begin
            $display("FAIL: GMII 출력 없음");
        end

        $finish;
    end

    initial begin #200000; $display("TIMEOUT"); $finish; end
endmodule
