//============================================================================
// tx_raw_test.v
// GMII 직접 구동 테스트 — eth_mac_tx 완전 우회
// Pre-computed Preamble + SFD + ARP Frame + FCS를 GMII에 직접 출력
// 0.5초마다 반복 전송
//============================================================================

`timescale 1ns / 1ps

module tx_raw_test (
    input        clk,       // 125MHz
    input        rst,
    // GMII TX 직접 구동
    output reg [7:0] gmii_txd,
    output reg       gmii_tx_en,
    output reg       gmii_tx_er
);

    // 0.5초 간격 (125MHz)
    localparam INTERVAL = 27'd62_500_000;
    // 2초 스타트업 대기
    localparam STARTUP = 28'd250_000_000;
    // 프레임: Preamble(8) + Data(60) + FCS(4) = 72바이트
    localparam WIRE_LEN = 7'd72;
    // IPG: 12바이트 (96비트)
    localparam IPG_LEN = 4'd12;

    reg [27:0] startup_cnt;
    reg        started;
    reg [26:0] timer;

    // 상태
    localparam S_WAIT = 2'd0;
    localparam S_SEND = 2'd1;
    localparam S_IPG  = 2'd2;
    reg [1:0]  state;
    reg [6:0]  byte_cnt;
    reg [3:0]  ipg_cnt;

    // Pre-computed 프레임 (72바이트)
    reg [7:0] wire_buf [0:71];

    // 프레임 초기화
    always @(posedge clk) begin
        if (rst) begin
            // Preamble (7 x 0x55)
            wire_buf[0]  <= 8'h55; wire_buf[1]  <= 8'h55;
            wire_buf[2]  <= 8'h55; wire_buf[3]  <= 8'h55;
            wire_buf[4]  <= 8'h55; wire_buf[5]  <= 8'h55;
            wire_buf[6]  <= 8'h55;
            // SFD
            wire_buf[7]  <= 8'hD5;
            // Dst MAC: FF:FF:FF:FF:FF:FF
            wire_buf[8]  <= 8'hFF; wire_buf[9]  <= 8'hFF;
            wire_buf[10] <= 8'hFF; wire_buf[11] <= 8'hFF;
            wire_buf[12] <= 8'hFF; wire_buf[13] <= 8'hFF;
            // Src MAC: 02:00:00:00:00:01
            wire_buf[14] <= 8'h02; wire_buf[15] <= 8'h00;
            wire_buf[16] <= 8'h00; wire_buf[17] <= 8'h00;
            wire_buf[18] <= 8'h00; wire_buf[19] <= 8'h01;
            // EtherType: ARP
            wire_buf[20] <= 8'h08; wire_buf[21] <= 8'h06;
            // ARP: HW=Ethernet, Proto=IPv4, HWlen=6, Protolen=4, Op=Reply
            wire_buf[22] <= 8'h00; wire_buf[23] <= 8'h01;
            wire_buf[24] <= 8'h08; wire_buf[25] <= 8'h00;
            wire_buf[26] <= 8'h06; wire_buf[27] <= 8'h04;
            wire_buf[28] <= 8'h00; wire_buf[29] <= 8'h02;
            // Sender MAC
            wire_buf[30] <= 8'h02; wire_buf[31] <= 8'h00;
            wire_buf[32] <= 8'h00; wire_buf[33] <= 8'h00;
            wire_buf[34] <= 8'h00; wire_buf[35] <= 8'h01;
            // Sender IP: 192.168.1.10
            wire_buf[36] <= 8'hC0; wire_buf[37] <= 8'hA8;
            wire_buf[38] <= 8'h01; wire_buf[39] <= 8'h0A;
            // Target MAC: broadcast
            wire_buf[40] <= 8'hFF; wire_buf[41] <= 8'hFF;
            wire_buf[42] <= 8'hFF; wire_buf[43] <= 8'hFF;
            wire_buf[44] <= 8'hFF; wire_buf[45] <= 8'hFF;
            // Target IP: 192.168.1.10
            wire_buf[46] <= 8'hC0; wire_buf[47] <= 8'hA8;
            wire_buf[48] <= 8'h01; wire_buf[49] <= 8'h0A;
            // Padding (18 bytes)
            wire_buf[50] <= 8'h00; wire_buf[51] <= 8'h00;
            wire_buf[52] <= 8'h00; wire_buf[53] <= 8'h00;
            wire_buf[54] <= 8'h00; wire_buf[55] <= 8'h00;
            wire_buf[56] <= 8'h00; wire_buf[57] <= 8'h00;
            wire_buf[58] <= 8'h00; wire_buf[59] <= 8'h00;
            wire_buf[60] <= 8'h00; wire_buf[61] <= 8'h00;
            wire_buf[62] <= 8'h00; wire_buf[63] <= 8'h00;
            wire_buf[64] <= 8'h00; wire_buf[65] <= 8'h00;
            wire_buf[66] <= 8'h00; wire_buf[67] <= 8'h00;
            // FCS (pre-computed CRC32, LSB first)
            wire_buf[68] <= 8'h18; wire_buf[69] <= 8'h8D;
            wire_buf[70] <= 8'hEA; wire_buf[71] <= 8'hC5;
        end
    end

    // 메인 FSM
    always @(posedge clk) begin
        if (rst) begin
            state       <= S_WAIT;
            byte_cnt    <= 7'd0;
            ipg_cnt     <= 4'd0;
            timer       <= 27'd0;
            startup_cnt <= 28'd0;
            started     <= 1'b0;
            gmii_txd    <= 8'd0;
            gmii_tx_en  <= 1'b0;
            gmii_tx_er  <= 1'b0;
        end else begin
            // 스타트업 대기
            if (!started) begin
                if (startup_cnt == STARTUP - 28'd1)
                    started <= 1'b1;
                else
                    startup_cnt <= startup_cnt + 28'd1;
            end

            case (state)
                S_WAIT: begin
                    gmii_txd   <= 8'd0;
                    gmii_tx_en <= 1'b0;
                    gmii_tx_er <= 1'b0;

                    if (started) begin
                        if (timer == INTERVAL - 27'd1) begin
                            timer    <= 27'd0;
                            byte_cnt <= 7'd0;
                            state    <= S_SEND;
                        end else begin
                            timer <= timer + 27'd1;
                        end
                    end
                end

                S_SEND: begin
                    gmii_txd   <= wire_buf[byte_cnt];
                    gmii_tx_en <= 1'b1;
                    gmii_tx_er <= 1'b0;

                    if (byte_cnt == WIRE_LEN - 7'd1) begin
                        byte_cnt <= 7'd0;
                        ipg_cnt  <= 4'd0;
                        state    <= S_IPG;
                    end else begin
                        byte_cnt <= byte_cnt + 7'd1;
                    end
                end

                S_IPG: begin
                    gmii_txd   <= 8'd0;
                    gmii_tx_en <= 1'b0;
                    gmii_tx_er <= 1'b0;

                    if (ipg_cnt == IPG_LEN - 4'd1)
                        state <= S_WAIT;
                    else
                        ipg_cnt <= ipg_cnt + 4'd1;
                end

                default: state <= S_WAIT;
            endcase
        end
    end

endmodule
