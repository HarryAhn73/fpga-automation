//============================================================================
// tb_byte1_trace.v - byte 1 오류 사이클별 추적
//============================================================================
`timescale 1ns / 1ps

module tb_byte1_trace;

    reg tx_clk = 0;
    reg rst = 1;
    always #4 tx_clk = ~tx_clk;

    // arp_responder 직접 구동 (pkt_parser 우회)
    reg  [7:0] arp_rx_data;
    reg        arp_rx_valid, arp_rx_sof, arp_rx_eof;
    wire [7:0] arp_tx_data;
    wire       arp_tx_valid, arp_tx_sof, arp_tx_eof, arp_tx_ready;
    wire [7:0] gmii_txd;
    wire       gmii_tx_en;

    wire [47:0] local_mac = 48'h02_00_00_00_00_01;
    wire [31:0] local_ip  = 32'hC0_A8_01_0A;

    arp_responder u_arp (
        .clk(tx_clk), .rst(rst),
        .arp_rx_data(arp_rx_data), .arp_rx_valid(arp_rx_valid),
        .arp_rx_sof(arp_rx_sof), .arp_rx_eof(arp_rx_eof),
        .arp_tx_data(arp_tx_data), .arp_tx_valid(arp_tx_valid),
        .arp_tx_sof(arp_tx_sof), .arp_tx_eof(arp_tx_eof),
        .arp_tx_ready(arp_tx_ready),
        .local_mac(local_mac), .local_ip(local_ip)
    );

    eth_mac_tx u_tx (
        .clk_125m(tx_clk), .rst(rst),
        .tx_data(arp_tx_data), .tx_valid(arp_tx_valid),
        .tx_sof(arp_tx_sof), .tx_eof(arp_tx_eof),
        .tx_ready(arp_tx_ready),
        .gmii_txd(gmii_txd), .gmii_tx_en(gmii_tx_en), .gmii_tx_er()
    );

    // ARP Request 프레임 직접 입력 (42바이트)
    reg [7:0] frame [0:41];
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
        end
    endtask

    // arp_responder 입력 (모든 바이트 동시 valid)
    integer i;
    initial begin
        arp_rx_data=0; arp_rx_valid=0; arp_rx_sof=0; arp_rx_eof=0;
        #100; rst=0; #100;
        load_arp;

        for (i = 0; i < 42; i = i + 1) begin
            @(posedge tx_clk);
            arp_rx_data <= frame[i];
            arp_rx_valid <= 1;
            arp_rx_sof <= (i==0);
            arp_rx_eof <= (i==41);
        end
        @(posedge tx_clk);
        arp_rx_valid <= 0; arp_rx_sof <= 0; arp_rx_eof <= 0;
    end

    // 핸드셰이크 사이클별 추적
    reg tracing;
    initial tracing = 0;

    always @(posedge tx_clk) begin
        if (!rst && arp_tx_valid && !tracing) begin
            tracing <= 1;
            $display("=== arp_responder S_SEND 시작 ===");
        end
        if (tracing && u_arp.state == 3) begin  // S_SEND=3
            $display("  [tx_cnt=%02d] tx_data=%02x valid=%b sof=%b eof=%b | ready=%b | mac_state=%0d wr_ptr=%0d",
                     u_arp.tx_cnt, arp_tx_data, arp_tx_valid,
                     arp_tx_sof, arp_tx_eof, arp_tx_ready,
                     u_tx.state, u_tx.wr_ptr);
        end
    end

    // GMII 출력 캡처
    reg [7:0] gmii_cap [0:127];
    integer gmii_len;
    reg sfd_seen;

    always @(posedge tx_clk) begin
        if (rst) begin gmii_len<=0; sfd_seen<=0; end
        else if (gmii_tx_en) begin
            if (!sfd_seen && gmii_txd==8'hD5) sfd_seen<=1;
            else if (sfd_seen) begin
                gmii_cap[gmii_len] <= gmii_txd;
                gmii_len <= gmii_len + 1;
            end
        end else sfd_seen <= 0;
    end

    initial begin
        #50000;
        $display("");
        $display("=== GMII 결과 ===");
        $display("Dst MAC: %02x:%02x:%02x:%02x:%02x:%02x",
                 gmii_cap[0],gmii_cap[1],gmii_cap[2],
                 gmii_cap[3],gmii_cap[4],gmii_cap[5]);
        $display("frame_buf[0]=%02x [1]=%02x [2]=%02x",
                 u_tx.frame_buf[0], u_tx.frame_buf[1], u_tx.frame_buf[2]);
        $finish;
    end
endmodule
