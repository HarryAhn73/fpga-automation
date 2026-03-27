//============================================================================
// arp_req_gen.v
// pkt_parser 우회 테스트: 고정 ARP Request를 arp_responder에 직접 전달
// 2초 후 시작, 1초마다 ARP Request 전송
//============================================================================
`timescale 1ns / 1ps

module arp_req_gen #(
    parameter [47:0] LOCAL_MAC = 48'h02_00_00_00_00_01,
    parameter [31:0] LOCAL_IP  = 32'hC0_A8_01_0A
)(
    input        clk,
    input        rst,
    // ARP 출력 (arp_responder 입력과 동일 인터페이스)
    output reg [7:0] arp_data,
    output reg       arp_valid,
    output reg       arp_sof,
    output reg       arp_eof
);

    // PC 측 파라미터 (ARP Request 발신자)
    localparam [47:0] PC_MAC = 48'h00_11_22_33_44_55;
    localparam [31:0] PC_IP  = 32'hC0_A8_01_64;  // 192.168.1.100

    // 1초 타이머
    localparam INTERVAL = 27'd125_000_000;
    // 2초 스타트업
    localparam STARTUP = 28'd250_000_000;

    reg [27:0] startup_cnt;
    reg        started;
    reg [26:0] timer;

    // 프레임 버퍼 (42바이트 ARP Request + 18바이트 패딩 = 60바이트)
    reg [7:0] frame [0:59];
    reg [5:0] byte_cnt;

    localparam S_WAIT = 2'd0;
    localparam S_SEND = 2'd1;
    localparam S_DONE = 2'd2;
    reg [1:0] state;

    // 프레임 초기화
    integer i;
    always @(posedge clk) begin
        if (rst) begin
            // Dst MAC: 브로드캐스트
            frame[0]  <= 8'hFF; frame[1]  <= 8'hFF; frame[2]  <= 8'hFF;
            frame[3]  <= 8'hFF; frame[4]  <= 8'hFF; frame[5]  <= 8'hFF;
            // Src MAC: PC_MAC
            frame[6]  <= PC_MAC[47:40]; frame[7]  <= PC_MAC[39:32];
            frame[8]  <= PC_MAC[31:24]; frame[9]  <= PC_MAC[23:16];
            frame[10] <= PC_MAC[15:8];  frame[11] <= PC_MAC[7:0];
            // EtherType: ARP
            frame[12] <= 8'h08; frame[13] <= 8'h06;
            // HW Type, Proto Type, HW Len, Proto Len
            frame[14] <= 8'h00; frame[15] <= 8'h01;
            frame[16] <= 8'h08; frame[17] <= 8'h00;
            frame[18] <= 8'h06; frame[19] <= 8'h04;
            // Opcode: Request (0x0001)
            frame[20] <= 8'h00; frame[21] <= 8'h01;
            // Sender MAC: PC_MAC
            frame[22] <= PC_MAC[47:40]; frame[23] <= PC_MAC[39:32];
            frame[24] <= PC_MAC[31:24]; frame[25] <= PC_MAC[23:16];
            frame[26] <= PC_MAC[15:8];  frame[27] <= PC_MAC[7:0];
            // Sender IP: PC_IP
            frame[28] <= PC_IP[31:24]; frame[29] <= PC_IP[23:16];
            frame[30] <= PC_IP[15:8];  frame[31] <= PC_IP[7:0];
            // Target MAC: 00:00:00:00:00:00 (unknown)
            frame[32] <= 8'h00; frame[33] <= 8'h00; frame[34] <= 8'h00;
            frame[35] <= 8'h00; frame[36] <= 8'h00; frame[37] <= 8'h00;
            // Target IP: LOCAL_IP (FPGA)
            frame[38] <= LOCAL_IP[31:24]; frame[39] <= LOCAL_IP[23:16];
            frame[40] <= LOCAL_IP[15:8];  frame[41] <= LOCAL_IP[7:0];
            // 패딩
            for (i = 42; i < 60; i = i + 1)
                frame[i] <= 8'h00;
        end
    end

    // FSM
    always @(posedge clk) begin
        if (rst) begin
            state       <= S_WAIT;
            timer       <= 27'd0;
            byte_cnt    <= 6'd0;
            startup_cnt <= 28'd0;
            started     <= 1'b0;
            arp_data    <= 8'd0;
            arp_valid   <= 1'b0;
            arp_sof     <= 1'b0;
            arp_eof     <= 1'b0;
        end else begin
            if (!started) begin
                if (startup_cnt == STARTUP - 28'd1)
                    started <= 1'b1;
                else
                    startup_cnt <= startup_cnt + 28'd1;
            end

            case (state)
                S_WAIT: begin
                    arp_valid <= 1'b0;
                    arp_sof   <= 1'b0;
                    arp_eof   <= 1'b0;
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
                    arp_data  <= frame[byte_cnt];
                    arp_valid <= 1'b1;
                    arp_sof   <= (byte_cnt == 6'd0);
                    arp_eof   <= (byte_cnt == 6'd59);
                    // arp_responder에는 ready가 없으므로 매 사이클 전송
                    if (byte_cnt == 6'd59)
                        state <= S_DONE;
                    else
                        byte_cnt <= byte_cnt + 6'd1;
                end

                S_DONE: begin
                    arp_valid <= 1'b0;
                    arp_sof   <= 1'b0;
                    arp_eof   <= 1'b0;
                    state     <= S_WAIT;
                end

                default: state <= S_WAIT;
            endcase
        end
    end

endmodule
