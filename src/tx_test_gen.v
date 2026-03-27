//============================================================================
// tx_test_gen.v
// TX 경로 격리 테스트: 고정 ARP Reply를 1초마다 자동 전송
//
// RX/파서/리스폰더에 의존하지 않고 TX 경로만 독립 검증.
// 목적지 MAC = FF:FF:FF:FF:FF:FF (브로드캐스트)
// 소스 MAC = LOCAL_MAC (02:00:00:00:00:01)
// Gratuitous ARP: "나는 192.168.1.10이다"
//============================================================================

`timescale 1ns / 1ps

module tx_test_gen #(
    parameter [47:0] LOCAL_MAC = 48'h02_00_00_00_00_01,
    parameter [31:0] LOCAL_IP  = 32'hC0_A8_01_0A
)(
    input        clk,
    input        rst,
    input        enable,        // 테스트 활성화 (mdio_init_done 등)
    // AXI-Stream TX 출력
    output reg [7:0] tx_data,
    output reg       tx_valid,
    output reg       tx_sof,
    output reg       tx_eof,
    input            tx_ready
);

    // 0.5초 타이머 (125MHz) — 빠른 반복으로 디버깅 용이
    localparam INTERVAL = 27'd62_500_000;
    reg [26:0] timer;
    // enable 무시, 2초 후 자동 시작 (PHY 리셋+MDIO 완료 대기)
    localparam STARTUP_DELAY = 28'd250_000_000;  // 2초
    reg [27:0] startup_cnt;
    reg        started;

    // 프레임 상태
    localparam S_WAIT = 2'd0;
    localparam S_SEND = 2'd1;
    localparam S_DONE = 2'd2;

    reg [1:0] state;
    reg [5:0] byte_cnt;

    // 고정 프레임 버퍼 (60바이트: Ethernet + ARP + 패딩)
    reg [7:0] frame [0:59];

    // 프레임 초기화
    integer i;
    always @(posedge clk) begin
        if (rst) begin
            // Dst MAC: 브로드캐스트
            frame[0]  <= 8'hFF; frame[1]  <= 8'hFF; frame[2]  <= 8'hFF;
            frame[3]  <= 8'hFF; frame[4]  <= 8'hFF; frame[5]  <= 8'hFF;
            // Src MAC: LOCAL_MAC
            frame[6]  <= LOCAL_MAC[47:40]; frame[7]  <= LOCAL_MAC[39:32];
            frame[8]  <= LOCAL_MAC[31:24]; frame[9]  <= LOCAL_MAC[23:16];
            frame[10] <= LOCAL_MAC[15:8];  frame[11] <= LOCAL_MAC[7:0];
            // EtherType: ARP (0x0806)
            frame[12] <= 8'h08; frame[13] <= 8'h06;
            // HW Type: Ethernet (0x0001)
            frame[14] <= 8'h00; frame[15] <= 8'h01;
            // Proto Type: IPv4 (0x0800)
            frame[16] <= 8'h08; frame[17] <= 8'h00;
            // HW Len: 6, Proto Len: 4
            frame[18] <= 8'h06; frame[19] <= 8'h04;
            // Opcode: Reply (0x0002)
            frame[20] <= 8'h00; frame[21] <= 8'h02;
            // Sender MAC: LOCAL_MAC
            frame[22] <= LOCAL_MAC[47:40]; frame[23] <= LOCAL_MAC[39:32];
            frame[24] <= LOCAL_MAC[31:24]; frame[25] <= LOCAL_MAC[23:16];
            frame[26] <= LOCAL_MAC[15:8];  frame[27] <= LOCAL_MAC[7:0];
            // Sender IP: LOCAL_IP (192.168.1.10)
            frame[28] <= LOCAL_IP[31:24]; frame[29] <= LOCAL_IP[23:16];
            frame[30] <= LOCAL_IP[15:8];  frame[31] <= LOCAL_IP[7:0];
            // Target MAC: 브로드캐스트
            frame[32] <= 8'hFF; frame[33] <= 8'hFF; frame[34] <= 8'hFF;
            frame[35] <= 8'hFF; frame[36] <= 8'hFF; frame[37] <= 8'hFF;
            // Target IP: LOCAL_IP (Gratuitous)
            frame[38] <= LOCAL_IP[31:24]; frame[39] <= LOCAL_IP[23:16];
            frame[40] <= LOCAL_IP[15:8];  frame[41] <= LOCAL_IP[7:0];
            // 패딩 (42~59)
            for (i = 42; i < 60; i = i + 1)
                frame[i] <= 8'h00;
        end
    end

    // 메인 FSM
    always @(posedge clk) begin
        if (rst) begin
            state       <= S_WAIT;
            timer       <= 27'd0;
            byte_cnt    <= 6'd0;
            tx_data     <= 8'd0;
            tx_valid    <= 1'b0;
            tx_sof      <= 1'b0;
            tx_eof      <= 1'b0;
            startup_cnt <= 28'd0;
            started     <= 1'b0;
        end else begin
            // 2초 스타트업 대기 (enable 무시)
            if (!started) begin
                if (startup_cnt == STARTUP_DELAY - 28'd1)
                    started <= 1'b1;
                else
                    startup_cnt <= startup_cnt + 28'd1;
            end

            case (state)
                S_WAIT: begin
                    tx_valid <= 1'b0;
                    tx_sof   <= 1'b0;
                    tx_eof   <= 1'b0;

                    if (started) begin
                        if (timer == INTERVAL - 27'd1) begin
                            timer    <= 27'd0;
                            byte_cnt <= 6'd0;
                            state    <= S_SEND;
                        end else begin
                            timer <= timer + 27'd1;
                        end
                    end
                end

                S_SEND: begin
                    tx_data  <= frame[byte_cnt];
                    tx_valid <= 1'b1;
                    tx_sof   <= (byte_cnt == 6'd0);
                    tx_eof   <= (byte_cnt == 6'd59);

                    if (tx_ready) begin
                        if (byte_cnt == 6'd59) begin
                            state <= S_DONE;
                        end else begin
                            byte_cnt <= byte_cnt + 6'd1;
                        end
                    end
                end

                S_DONE: begin
                    tx_valid <= 1'b0;
                    tx_sof   <= 1'b0;
                    tx_eof   <= 1'b0;
                    state    <= S_WAIT;
                end

                default: state <= S_WAIT;
            endcase
        end
    end

endmodule
