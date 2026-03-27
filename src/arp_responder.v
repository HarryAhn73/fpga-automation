//============================================================================
// arp_responder.v
// ARP Request → Reply 변환 모듈
//
// 수신 ARP 프레임(Ethernet 헤더 포함)을 파싱하여,
// 유효한 ARP Request이고 Target IP == local_ip 이면
// ARP Reply를 바이트 단위로 송신한다.
//
// Ethernet + ARP 프레임 구조 (42바이트):
//   [0:5]   Dst MAC
//   [6:11]  Src MAC
//   [12:13] EtherType (0x0806)
//   [14:15] HW Type   (0x0001)
//   [16:17] Proto Type (0x0800)
//   [18]    HW Len    (6)
//   [19]    Proto Len (4)
//   [20:21] Opcode    (0x0001=Req, 0x0002=Reply)
//   [22:27] Sender MAC
//   [28:31] Sender IP
//   [32:37] Target MAC
//   [38:41] Target IP
//============================================================================
`timescale 1ns / 1ps

module arp_responder (
    input        clk,
    input        rst,
    // ARP 수신 (파서에서 전달)
    input  [7:0] arp_rx_data,
    input        arp_rx_valid,
    input        arp_rx_sof,
    input        arp_rx_eof,
    // ARP 송신 (TX 아비터로 전달) — 조합논리 출력 (NBA 지연 제거)
    output [7:0] arp_tx_data,
    output       arp_tx_valid,
    output       arp_tx_sof,
    output       arp_tx_eof,
    input        arp_tx_ready,
    // 설정
    input [47:0] local_mac,
    input [31:0] local_ip
);

    // =========================================================================
    // FSM 상태 정의
    // =========================================================================
    localparam S_IDLE    = 3'd0;  // 대기
    localparam S_RECV    = 3'd1;  // 프레임 수신 중
    localparam S_CHECK   = 3'd2;  // 유효성 검사
    localparam S_SEND    = 3'd3;  // Reply 송신
    localparam S_DONE    = 3'd4;  // 송신 완료

    reg [2:0] state;

    // =========================================================================
    // 수신 프레임 저장 레지스터 (42바이트면 충분)
    // =========================================================================
    reg [7:0] frame_buf [0:63];
    reg [5:0] rx_cnt;         // 수신 바이트 카운터
    reg       rx_err_flag;    // 수신 오류 플래그

    // =========================================================================
    // 송신용 Reply 버퍼 (42바이트 = 최소 ARP 프레임)
    // 패딩 포함 60바이트까지 송신
    // =========================================================================
    localparam TX_LEN = 6'd42;  // ARP 프레임 길이 (패딩 제외)
    localparam TX_PAD_LEN = 6'd60; // 최소 Ethernet 프레임 (FCS 제외)

    reg [7:0] tx_buf [0:59];
    reg [5:0] tx_cnt;

    // =========================================================================
    // 파싱용 와이어
    // =========================================================================
    wire [15:0] hw_type    = {frame_buf[14], frame_buf[15]};
    wire [15:0] proto_type = {frame_buf[16], frame_buf[17]};
    wire [15:0] opcode     = {frame_buf[20], frame_buf[21]};
    wire [31:0] target_ip  = {frame_buf[38], frame_buf[39],
                              frame_buf[40], frame_buf[41]};

    // 목적지 MAC 검사 (브로드캐스트 또는 로컬)
    wire [47:0] dst_mac = {frame_buf[0], frame_buf[1], frame_buf[2],
                           frame_buf[3], frame_buf[4], frame_buf[5]};
    wire dst_is_broadcast = (dst_mac == 48'hFFFFFFFFFFFF);
    wire dst_is_local     = (dst_mac == local_mac);

    // =========================================================================
    // 유효성 검사 조건
    // =========================================================================
    wire valid_arp = (hw_type    == 16'h0001) &&
                     (proto_type == 16'h0800) &&
                     (opcode     == 16'h0001) &&
                     (target_ip  == local_ip) &&
                     (dst_is_broadcast || dst_is_local) &&
                     (!rx_err_flag) &&
                     (rx_cnt >= TX_LEN);

    integer i;

    // =========================================================================
    // ARP TX 출력: 조합논리 (NBA 1사이클 지연 제거)
    // S_SEND 상태에서만 유효. tx_cnt 변경 즉시 데이터 반영.
    // =========================================================================
    assign arp_tx_data  = (state == S_SEND) ? tx_buf[tx_cnt] : 8'd0;
    assign arp_tx_valid = (state == S_SEND);
    assign arp_tx_sof   = (state == S_SEND) && (tx_cnt == 6'd0);
    assign arp_tx_eof   = (state == S_SEND) && (tx_cnt == TX_PAD_LEN - 6'd1);

    // =========================================================================
    // 메인 FSM
    // =========================================================================
    always @(posedge clk) begin
        if (rst) begin
            state        <= S_IDLE;
            rx_cnt       <= 6'd0;
            tx_cnt       <= 6'd0;
            rx_err_flag  <= 1'b0;
        end else begin
            case (state)
                // ---------------------------------------------------------
                // 대기: SOF를 기다림
                // ---------------------------------------------------------
                S_IDLE: begin
                    rx_cnt       <= 6'd0;
                    rx_err_flag  <= 1'b0;

                    if (arp_rx_valid && arp_rx_sof) begin
                        frame_buf[0] <= arp_rx_data;
                        rx_cnt       <= 6'd1;
                        state        <= S_RECV;
                    end
                end

                // ---------------------------------------------------------
                // 수신: EOF까지 바이트 저장
                // ---------------------------------------------------------
                S_RECV: begin
                    if (arp_rx_valid) begin
                        if (rx_cnt < 6'd63)
                            frame_buf[rx_cnt] <= arp_rx_data;
                        rx_cnt <= rx_cnt + 6'd1;

                        if (arp_rx_eof) begin
                            state <= S_CHECK;
                        end
                    end
                end

                // ---------------------------------------------------------
                // 유효성 검사 및 Reply 버퍼 구성
                // ---------------------------------------------------------
                S_CHECK: begin
                    if (valid_arp) begin
                        // Ethernet 헤더: Dst MAC = 요청자 Src MAC
                        tx_buf[0]  <= frame_buf[6];
                        tx_buf[1]  <= frame_buf[7];
                        tx_buf[2]  <= frame_buf[8];
                        tx_buf[3]  <= frame_buf[9];
                        tx_buf[4]  <= frame_buf[10];
                        tx_buf[5]  <= frame_buf[11];
                        // Ethernet 헤더: Src MAC = local_mac
                        tx_buf[6]  <= local_mac[47:40];
                        tx_buf[7]  <= local_mac[39:32];
                        tx_buf[8]  <= local_mac[31:24];
                        tx_buf[9]  <= local_mac[23:16];
                        tx_buf[10] <= local_mac[15:8];
                        tx_buf[11] <= local_mac[7:0];
                        // EtherType
                        tx_buf[12] <= 8'h08;
                        tx_buf[13] <= 8'h06;
                        // HW Type
                        tx_buf[14] <= 8'h00;
                        tx_buf[15] <= 8'h01;
                        // Proto Type
                        tx_buf[16] <= 8'h08;
                        tx_buf[17] <= 8'h00;
                        // HW Len, Proto Len
                        tx_buf[18] <= 8'h06;
                        tx_buf[19] <= 8'h04;
                        // Opcode = Reply (0x0002)
                        tx_buf[20] <= 8'h00;
                        tx_buf[21] <= 8'h02;
                        // Sender MAC = local_mac
                        tx_buf[22] <= local_mac[47:40];
                        tx_buf[23] <= local_mac[39:32];
                        tx_buf[24] <= local_mac[31:24];
                        tx_buf[25] <= local_mac[23:16];
                        tx_buf[26] <= local_mac[15:8];
                        tx_buf[27] <= local_mac[7:0];
                        // Sender IP = local_ip
                        tx_buf[28] <= local_ip[31:24];
                        tx_buf[29] <= local_ip[23:16];
                        tx_buf[30] <= local_ip[15:8];
                        tx_buf[31] <= local_ip[7:0];
                        // Target MAC = 요청자의 Sender MAC
                        tx_buf[32] <= frame_buf[22];
                        tx_buf[33] <= frame_buf[23];
                        tx_buf[34] <= frame_buf[24];
                        tx_buf[35] <= frame_buf[25];
                        tx_buf[36] <= frame_buf[26];
                        tx_buf[37] <= frame_buf[27];
                        // Target IP = 요청자의 Sender IP
                        tx_buf[38] <= frame_buf[28];
                        tx_buf[39] <= frame_buf[29];
                        tx_buf[40] <= frame_buf[30];
                        tx_buf[41] <= frame_buf[31];
                        // 패딩 (42~59 바이트를 0으로)
                        for (i = 42; i < 60; i = i + 1)
                            tx_buf[i] <= 8'h00;

                        tx_cnt <= 6'd0;
                        state  <= S_SEND;
                    end else begin
                        // 유효하지 않은 프레임 → 드롭
                        state <= S_IDLE;
                    end
                end

                // ---------------------------------------------------------
                // Reply 송신: AXI-Stream 규약 준수
                // TVALID는 TREADY에 의존하지 않음 (데드락 방지)
                // TREADY=1일 때만 다음 바이트로 진행
                // ---------------------------------------------------------
                S_SEND: begin
                    // 출력은 조합논리 assign으로 처리됨
                    // tx_cnt advance만 담당
                    if (arp_tx_ready) begin
                        if (tx_cnt == TX_PAD_LEN - 6'd1) begin
                            tx_cnt <= 6'd0;
                            state  <= S_DONE;
                        end else begin
                            tx_cnt <= tx_cnt + 6'd1;
                        end
                    end
                end

                // ---------------------------------------------------------
                // 송신 완료 → IDLE 복귀
                // ---------------------------------------------------------
                S_DONE: begin
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
